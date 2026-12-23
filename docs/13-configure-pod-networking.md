# Provisioning Pod Network

Container Network Interface (CNI) is a standard interface for managing IP networks between containers across many nodes.

We chose to use CNI - [Calico](https://docs.tigera.io/calico/latest/about/) as our networking option. Calico is widely used, and unlike some simpler CNIs it supports [Network Policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/).

### Deploy Calico Network

Calico can be installed either by the Tigera operator or from a single manifest. We use the manifest, as the operator expects to also run the Calico API server, which is an [aggregated API server](https://kubernetes.io/docs/concepts/extend-kubernetes/api-extension/apiserver-aggregation/) running in a pod. Our controlplane nodes are not part of the pod network, so `kube-apiserver` would be unable to reach it.

Run these steps only once, on the `controlplane01` node.

[//]: # (host:controlplane01)

On `controlplane01`

1. Set the version of Calico to install, and the pod CIDR range which must match the one we gave to the controller manager and kube-proxy.

    ```bash
    CALICO_VERSION=v3.33.1
    POD_CIDR=10.244.0.0/16
    ```

1. Download the Calico manifest

    ```bash
    curl -LO https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests/calico.yaml
    ```

1. Edit the manifest. We need to change two settings in the environment of the `calico-node` container:

    * Set `CALICO_IPV4POOL_CIDR` to our `POD_CIDR`. If we do not, Calico will use its default of `192.168.0.0/16` which overlaps our VM network.
    * Tell Calico which network interface to use for traffic between nodes, with `IP_AUTODETECTION_METHOD`. Each VM has a NAT interface that has the same IP address (`10.0.2.15`) on every VM, which Calico might otherwise choose. We tell it to use the node's `InternalIP` as known to Kubernetes, which is the `PRIMARY_IP` that we gave to each kubelet with its `--node-ip` argument.

    You could make these edits with `vi`, but `sed` is faster. The first two expressions uncomment `CALICO_IPV4POOL_CIDR` and set its value. The third inserts `IP_AUTODETECTION_METHOD` before `CLUSTER_TYPE`.

    ```bash
    sed -i \
      -e "s|# - name: CALICO_IPV4POOL_CIDR|- name: CALICO_IPV4POOL_CIDR|" \
      -e "s|#   value: \"192.168.0.0/16\"|  value: \"${POD_CIDR}\"|" \
      -e "/- name: CLUSTER_TYPE/i\            - name: IP_AUTODETECTION_METHOD\n              value: \"kubernetes-internal-ip\"" \
      calico.yaml
    ```

    Check the edits

    ```bash
    grep -A1 -E "CALICO_IPV4POOL_CIDR|IP_AUTODETECTION_METHOD" calico.yaml
    ```

    Output should be

    ```
                - name: IP_AUTODETECTION_METHOD
                  value: "kubernetes-internal-ip"
    --
                - name: CALICO_IPV4POOL_CIDR
                  value: "10.244.0.0/16"
    ```

1. Install Calico. We use `kubectl create` and not `kubectl apply` here, as some of the custom resource definitions in the manifest are too large for `apply`.

    ```bash
    kubectl create -f calico.yaml
    ```

It may take a minute or two for the Calico pods to be ready.

## Verification

[//]: # (command:kubectl rollout status daemonset calico-node -n kube-system --timeout=300s)

List the Calico pods:

```bash
kubectl get pods -n kube-system -o wide
```

Output will be similar to the following. Note that the `calico-node` pods have the IP addresses of the nodes (as they are using the host's network), and the `calico-kube-controllers` pod has an address in our pod CIDR range.

```
NAME                                       READY   STATUS    RESTARTS   AGE   IP               NODE     NOMINATED NODE   READINESS GATES
calico-kube-controllers-5cc78f4f6f-h9z9c   1/1     Running   0          28s   10.244.196.129   node01   <none>           <none>
calico-node-52hrn                          1/1     Running   0          28s   192.168.56.22    node02   <none>           <none>
calico-node-7ps7j                          1/1     Running   0          28s   192.168.56.21    node01   <none>           <none>
```

Once the Calico pods are fully running, the nodes should be ready.

```bash
kubectl get nodes
```

Output will be similar to

```
NAME     STATUS   ROLES    AGE   VERSION
node01   Ready    <none>   14m   v1.38.0
node02   Ready    <none>   13m   v1.38.0
```

Reference: https://docs.tigera.io/calico/3.33/getting-started/kubernetes/self-managed-onprem/onpremises

Next: [Kube API Server to Kubelet Connectivity](./14-kube-apiserver-to-kubelet.md)</br>
Prev: [Configuring Kubectl](./12-configuring-kubectl.md)
