# Testing the `getent` change on Apple Silicon

The labs now use `getent ahostsv4` instead of `dig +short` to look up the IP addresses of the VMs. This has been tested with a full VirtualBox build, but not on Apple Silicon. Follow these steps on a Mac to test it. Delete this file when the test has passed.

1. Check out the `use-getent-for-host-lookup` branch and create the VMs. Note that this asks to delete and rebuild any lab VMs you already have.

    ```bash
    cd apple-silicon
    ./deploy-virtual-machines.sh
    ```

1. From the Mac terminal, check the lookups on every VM.

    ```bash
    for vm in controlplane01 controlplane02 loadbalancer node01 node02
    do
        multipass exec $vm -- bash -c '
            for name in controlplane01 controlplane02 loadbalancer node01 node02
            do
                new=$(getent ahostsv4 $name | awk "NR==1{print \$1}")
                old=$(dig +short $name)
                hosts=$(awk -v n=$name "\$2==n{print \$1}" /etc/hosts)
                result=FAIL
                [ -n "$new" ] && [ "$new" = "$old" ] && [ "$new" = "$hosts" ] && result=OK
                echo "$(hostname) $name getent=[$new] dig=[$old] hosts=[$hosts] $result"
            done
            own=$(getent ahostsv4 $(hostname) | awk "NR==1{print \$1}")
            result=FAIL
            grep -qx "PRIMARY_IP=$own" /etc/environment && result=OK
            echo "$(hostname) own address=[$own] $result"
        '
    done
    ```

    All 30 lines should end with `OK`. In particular, a VM must not resolve its own name to a loopback address such as `127.0.1.1`.

1. Restart the VMs and repeat the previous step, in case `/etc/hosts` is rewritten when a VM boots.

    ```bash
    multipass restart controlplane01 controlplane02 loadbalancer node01 node02
    ```

    If only `getent` fails here, that is a problem with this change. If `dig` fails in the same way, the problem was there before.

1. Do the labs from [Client tools](../../docs/03-client-tools.md) to [Smoke Test](../../docs/16-smoke-test.md). Options 1 to 5 of `cert_verify.sh` should all pass where the labs ask you to run it, and both worker nodes should be `Ready`.
