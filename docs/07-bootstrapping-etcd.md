# Bootstrapping the etcd Cluster

Kubernetes components are stateless and store cluster state in [etcd](https://etcd.io/). In this lab you will bootstrap a two node etcd cluster and configure it for high availability and secure remote access.

If you examine the command line arguments passed to etcd in its unit file, you should recognise some of the certificates and keys created in earlier sections of this course.

## Prerequisites

The commands in this lab must be run on each controller instance: `controlplane01`, and `controlplane02`. Login to each of these using an SSH terminal.

### Running commands in parallel with tmux

[tmux](https://github.com/tmux/tmux/wiki) can be used to run commands on multiple compute instances at the same time.

## Bootstrapping an etcd Cluster Member

### Download and Install the etcd Binaries

Each Kubernetes release is tested against a specific version of etcd, which is recorded in the Kubernetes source code in [build/dependencies.yaml](https://github.com/kubernetes/kubernetes/blob/master/build/dependencies.yaml). It is also the version that `kubeadm` would deploy. We will use that version rather than simply the latest etcd.

[//]: # (host:controlplane01-controlplane02)

First, determine the latest version of Kubernetes, which is what we will be installing in the next lab:

```bash
KUBE_VERSION=$(curl -L -s https://dl.k8s.io/release/stable.txt)
```

Now look up the etcd version that this Kubernetes release recommends:

```bash
ETCD_VERSION=v$(curl -L -s https://raw.githubusercontent.com/kubernetes/kubernetes/${KUBE_VERSION}/build/dependencies.yaml \
  | grep -A1 'name: "etcd"' | awk '/version:/ { print $2 }')

echo "Kubernetes ${KUBE_VERSION} recommends etcd ${ETCD_VERSION}"
```

Download the official etcd release binaries from the [etcd](https://github.com/etcd-io/etcd) GitHub project:

```bash
wget -q --show-progress --https-only --timestamping \
  "https://github.com/etcd-io/etcd/releases/download/${ETCD_VERSION}/etcd-${ETCD_VERSION}-linux-${ARCH}.tar.gz"
```

Extract and install the `etcd` server and the `etcdctl` command line utility:

```bash
{
  tar -xvf etcd-${ETCD_VERSION}-linux-${ARCH}.tar.gz
  sudo mv etcd-${ETCD_VERSION}-linux-${ARCH}/etcd* /usr/local/bin/
}
```

### Configure the etcd Server

Copy and secure certificates. Note that we place `ca.crt` in our main PKI directory and link it from etcd to not have multiple copies of the cert lying around.

```bash
{
  sudo mkdir -p /etc/etcd /var/lib/etcd /var/lib/kubernetes/pki
  sudo cp etcd-server.key etcd-server.crt /etc/etcd/
  sudo cp ca.crt /var/lib/kubernetes/pki/
  sudo chown root:root /etc/etcd/*
  sudo chmod 600 /etc/etcd/*
  sudo chown root:root /var/lib/kubernetes/pki/*
  sudo chmod 600 /var/lib/kubernetes/pki/*
  sudo ln -s /var/lib/kubernetes/pki/ca.crt /etc/etcd/ca.crt
}
```

The instance internal IP address will be used to serve client requests and communicate with etcd cluster peers.<br>
Retrieve the internal IP address of the controlplane(etcd) nodes, and also that of controlplane01 and controlplane02 for the etcd cluster member list

```bash
CONTROL01=$(getent ahostsv4 controlplane01 | awk 'NR==1{print $1}')
CONTROL02=$(getent ahostsv4 controlplane02 | awk 'NR==1{print $1}')
```

Each etcd member must have a unique name within an etcd cluster. Set the etcd name to match the hostname of the current compute instance:

```bash
ETCD_NAME=$(hostname -s)
```

The IP address of the current compute instance is in the environment variable `PRIMARY_IP`, which was set for you when the VMs were created. Check that it is correct:

```bash
echo $PRIMARY_IP
```

This should be the IP address of the controlplane node you are on. If it is empty, log out of the VM and log in again.

Create the `etcd.service` systemd unit file:

```bash
cat <<EOF | sudo tee /etc/systemd/system/etcd.service
[Unit]
Description=etcd
Documentation=https://github.com/coreos

[Service]
ExecStart=/usr/local/bin/etcd \\
  --name ${ETCD_NAME} \\
  --cert-file=/etc/etcd/etcd-server.crt \\
  --key-file=/etc/etcd/etcd-server.key \\
  --peer-cert-file=/etc/etcd/etcd-server.crt \\
  --peer-key-file=/etc/etcd/etcd-server.key \\
  --trusted-ca-file=/etc/etcd/ca.crt \\
  --peer-trusted-ca-file=/etc/etcd/ca.crt \\
  --peer-client-cert-auth \\
  --client-cert-auth \\
  --initial-advertise-peer-urls https://${PRIMARY_IP}:2380 \\
  --listen-peer-urls https://${PRIMARY_IP}:2380 \\
  --listen-client-urls https://${PRIMARY_IP}:2379,https://127.0.0.1:2379 \\
  --advertise-client-urls https://${PRIMARY_IP}:2379 \\
  --initial-cluster-token etcd-cluster-0 \\
  --initial-cluster controlplane01=https://${CONTROL01}:2380,controlplane02=https://${CONTROL02}:2380 \\
  --initial-cluster-state new \\
  --data-dir=/var/lib/etcd
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
```

### Start the etcd Server

```bash
{
  sudo systemctl daemon-reload
  sudo systemctl enable etcd
  sudo systemctl start etcd
}
```

> Remember to run the above commands on each controller node: `controlplane01`, and `controlplane02`.

## Verification

[//]: # (sleep:5)

List the etcd cluster members.

After running the above commands on both controlplane nodes, run the following on either or both of `controlplane01` and `controlplane02`

```bash
sudo etcdctl member list \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/etcd/ca.crt \
  --cert=/etc/etcd/etcd-server.crt \
  --key=/etc/etcd/etcd-server.key
```

Output will be similar to this

```
1761bef04e125165, started, controlplane01, https://192.168.56.11:2380, https://192.168.56.11:2379, false
d60f170a453bcaf4, started, controlplane02, https://192.168.56.12:2380, https://192.168.56.12:2379, false
```

Reference: https://kubernetes.io/docs/tasks/administer-cluster/configure-upgrade-etcd/#starting-etcd-clusters

Next: [Bootstrapping the Kubernetes Control Plane](./08-bootstrapping-kubernetes-controllers.md)<br>
Prev: [Generating the Data Encryption Config and Key](./06-data-encryption-keys.md)
