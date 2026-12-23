#!/usr/bin/env bash
# When VMs are deleted, IPs remain allocated in dhcpdb
# IP reclaim: https://discourse.ubuntu.com/t/is-it-possible-to-either-specify-an-ip-address-on-launch-or-reset-the-next-ip-address-to-be-used/30316
#
# Note: macOS provides bash 3.2, so don't use features from later versions.

set -euo pipefail

RED="\033[1;31m"
YELLOW="\033[1;33m"
GREEN="\033[1;32m"
BLUE="\033[1;34m"
NC="\033[0m"

BASE_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
SCRIPT_DIR=$BASE_DIR/scripts
TOOLS_DIR=$BASE_DIR/../tools

UBUNTU_IMAGE="24.04"

info()    { echo -e "${BLUE}$*${NC}"; }
success() { echo -e "${GREEN}$*${NC}"; }
warn()    { echo -e "${YELLOW}$*${NC}"; }
die()     { echo -e "${RED}$*${NC}" >&2; exit 1; }

usage() {
    cat <<EOF
Usage: $(basename "$0") [--no-recreate]

Deploys the virtual machines for the lab.

  --no-recreate  Keep any of the lab's VMs that already exist, and only launch those that are missing.
                 Without this, you are asked whether to delete and rebuild them all.
  -h, --help     Show this help
EOF
}

require_macos() {
    [ "$(uname -s)" = "Darwin" ] || die "This script only runs on macOS. For other systems, use the VirtualBox build."
}

require_command() {
    command -v "$1" > /dev/null || die "Cannot find $1. Did you install it as per the instructions?"
}

# Sets VM_SPECS, one entry per VM: name,cpus,memory,disk
set_vm_specs() {
    local mem_gb cp_mem="2048M" wn_mem="2048M"
    mem_gb=$(( $(sysctl -n hw.memsize) / 1073741824 ))

    if [ "$mem_gb" -lt 15 ]
    then
        cp_mem="768M"
        wn_mem="512M"
        warn "System RAM is ${mem_gb}GB. VM size is reduced."
        warn "It will not be possible for you to run E2E tests (final step)."
    fi

    VM_SPECS=(
        "controlplane01,2,${cp_mem},10G"
        "controlplane02,2,${cp_mem},5G"
        "loadbalancer,1,512M,5G"
        "node01,2,${wn_mem},10G"
        "node02,2,${wn_mem},10G"
    )
}

# Prints the state of a VM, e.g. Running, or nothing if it does not exist
vm_state() {
    multipass list --format json | jq -r --arg name "$1" '.list[] | select(.name == $name) | .state'
}

# Prints the names of the lab's VMs that already exist
existing_vms() {
    local spec name state
    for spec in "${VM_SPECS[@]}"
    do
        name=${spec%%,*}
        state=$(vm_state "$name") || return 1
        [ -z "$state" ] || echo "$name"
    done
}

confirm_rebuild() {
    local ans
    echo -e "${RED}These VMs already exist:" $1 "${NC}"
    read -r -p "Delete and rebuild them (y/n)? " ans || ans=n
    [ "$ans" = "y" ] || die "Nothing was changed. Use --no-recreate to keep existing VMs."
}

delete_vm() {
    warn "Deleting $1"
    multipass delete --purge "$1" || die "Could not delete $1"
}

# Keeps the existing VM $1, starting it if its state $2 is not Running
keep_vm() {
    info "Keeping $1"
    [ "$2" = "Running" ] || multipass start "$1" || die "Could not start $1, which is in state '$2'"
}

launch_vm() {
    local name cpus mem disk
    IFS=',' read -r name cpus mem disk <<< "$1"

    info "Launching ${name}. CPU: ${cpus}, MEM: ${mem}"
    if ! multipass launch --disk "$disk" --memory "$mem" --cpus "$cpus" --name "$name" "$UBUNTU_IMAGE" 2> "$WORK_DIR/launch.log"
    then
        # Multipass can report an error, such as a timeout, for a VM that did start
        sleep 1
        cat "$WORK_DIR/launch.log" >&2
        [ "$(vm_state "$name")" = "Running" ] || die "$name failed to start!"
        warn "$name is running, but multipass reported the above"
    fi
    success "$name booted!"
}

# Deploys the VM with spec $1. If it already exists, $2 is what to do with it: keep or recreate
deploy_vm() {
    local name=${1%%,*} state
    state=$(vm_state "$name") || die "Could not list VMs"

    if [ -n "$state" ] && [ "$2" = "keep" ]
    then
        keep_vm "$name" "$state"
        return
    fi

    [ -z "$state" ] || delete_vm "$name"
    launch_vm "$1"
}

vm_ip() {
    multipass info "$1" --format json | jq -er 'first( .info[] | .ipv4[0] )'
}

# Writes the hosts file entries for all the VMs to the file $1
create_host_entries() {
    local spec name ip
    for spec in "${VM_SPECS[@]}"
    do
        name=${spec%%,*}
        ip=$(vm_ip "$name") || die "Could not get the IP address of $name"
        echo "$ip $name" >> "$1"
    done
}

# Copies the file $1 to $2, which is vm:path
transfer() {
    multipass transfer "$1" "$2" || die "Could not copy $1 to $2"
}

# Sets up the VM $1, using the hosts file entries in the file $2
provision_vm() {
    transfer "$2" "$1:/tmp/"
    transfer "$SCRIPT_DIR/01-setup-hosts.sh" "$1:/tmp/"
    transfer "$SCRIPT_DIR/cert_verify.sh" "$1:/home/ubuntu/"
    multipass exec "$1" -- bash /tmp/01-setup-hosts.sh || die "Could not provision $1"
}

main() {
    local mode="recreate" existing spec

    while [ $# -gt 0 ]
    do
        case "$1" in
            --no-recreate) mode="keep" ;;
            -h|--help)     usage; exit 0 ;;
            *)             usage >&2; die "Unknown option: $1" ;;
        esac
        shift
    done

    info "Checking system compatibility"
    require_macos
    require_command multipass
    require_command jq
    set_vm_specs
    existing=$(existing_vms) || die "Could not list VMs. Is multipass working properly?"
    success "System OK!"

    if [ -n "$existing" ] && [ "$mode" = "recreate" ]
    then
        confirm_rebuild "$existing"
    fi

    WORK_DIR=$(mktemp -d)
    trap 'rm -rf "$WORK_DIR"' EXIT

    for spec in "${VM_SPECS[@]}"
    do
        deploy_vm "$spec" "$mode"
    done

    info "Provisioning..."
    create_host_entries "$WORK_DIR/hostentries"
    for spec in "${VM_SPECS[@]}"
    do
        provision_vm "${spec%%,*}" "$WORK_DIR/hostentries"
    done
    transfer "$TOOLS_DIR/approve-csr.sh" "controlplane01:/home/ubuntu/"

    success "Done!"
}

# Don't run if sourced, so that the functions can be used by other scripts
if [ "${BASH_SOURCE[0]}" = "$0" ]
then
    main "$@"
fi
