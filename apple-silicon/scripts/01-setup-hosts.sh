#!/usr/bin/env bash
# This can be run again on a VM that is already set up

set -e

# Set hostfile entries, replacing any that are already there.
# Multipass has cloud-init recreate /etc/hosts from the template each time the VM boots, so change both.
# The template's 127.0.1.1 entry is for this VM's own name, which must resolve to its real address.
for file in /etc/hosts /etc/cloud/templates/hosts.debian.tmpl
do
    sudo sed -i '/^127\.0\.1\.1[[:space:]]/d' "$file"
    for name in $(hostname) $(awk '{ print $2 }' /tmp/hostentries)
    do
        sudo sed -i "/\\b${name}\\b/d" "$file"
    done
    sudo tee -a "$file" < /tmp/hostentries > /dev/null
done

sudo sed -i -E '/^(PRIMARY_IP|ARCH)=/d' /etc/environment

# Export internal IP of primary NIC as an environment variable
echo "PRIMARY_IP=$(ip route | grep default | awk '{ print $9 }')" | sudo tee -a /etc/environment > /dev/null

# Export architecture as environment variable to download correct versions of software
echo "ARCH=arm64"  | sudo tee -a /etc/environment > /dev/null

# multipass transfer does not keep the execute bit
chmod +x /home/ubuntu/cert_verify.sh

# Enable password auth in sshd so we can use ssh-copy-id
sudo sed -i --regexp-extended 's/#?PasswordAuthentication (yes|no)/PasswordAuthentication yes/' /etc/ssh/sshd_config
sudo sed -i --regexp-extended 's/#?Include \/etc\/ssh\/sshd_config.d\/\*.conf/#Include \/etc\/ssh\/sshd_config.d\/\*.conf/' /etc/ssh/sshd_config
sudo sed -i 's/KbdInteractiveAuthentication no/KbdInteractiveAuthentication yes/' /etc/ssh/sshd_config
sudo systemctl restart ssh

if [ "$(hostname)" = "controlplane01" ]
then
    # Only used by the generated quick-steps scripts, so carry on without it
    { sudo apt-get update && sudo apt-get install -y sshpass; } &> /dev/null || echo "Warning: could not install sshpass"
fi

# Set password for ubuntu user (it's something random by default)
echo 'ubuntu:ubuntu' | sudo chpasswd
