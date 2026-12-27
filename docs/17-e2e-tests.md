# Run End-to-End Tests

Optional Lab. Your computer should have at least 16GB RAM. On Macs with less than this, the virtual machines are made much smaller, and are too small to run these tests.

Results depend on your computer. The tests put a heavy load on the cluster, and etcd in particular is sensitive to delays from a busy CPU or slow disk. If tests fail with timeouts and they are not in the [table below](#tests-that-cannot-pass-on-this-cluster), close other applications, keep a laptop plugged in, and run the failed tests again. To see whether etcd is struggling, run this on a controlplane node:

```bash
sudo journalctl -u etcd | grep -E "took too long|elected leader"
```

A few lines are normal, especially from when etcd started. Many lines from while the tests were running are not.

Test suite should be installed to and run from `controlplane01`

## Download the test binaries

Kubernetes publishes its end-to-end tests ready-built with each release. The version of the tests must match the version of the cluster, so we ask the API server which version it is running.

```bash
cd ~
KUBE_VERSION=$(kubectl version -o json | jq -r .serverVersion.gitVersion)
TEST_PACKAGE=kubernetes-test-linux-${ARCH}.tar.gz

curl -LO "https://dl.k8s.io/release/${KUBE_VERSION}/${TEST_PACKAGE}"
echo "$(curl -sL "https://dl.k8s.io/release/${KUBE_VERSION}/${TEST_PACKAGE}.sha256")  ${TEST_PACKAGE}" | sha256sum --check
```

> Output

```
kubernetes-test-linux-amd64.tar.gz: OK
```

Extract the two programs that we need: `e2e.test`, which contains the tests, and `ginkgo`, which runs them.

```bash
mkdir -p ~/e2e
tar -xzf ${TEST_PACKAGE} -C ~/e2e --strip-components=3 kubernetes/test/bin/e2e.test kubernetes/test/bin/ginkgo
rm ${TEST_PACKAGE}
```

## Tests that cannot pass on this cluster

We run the [conformance tests](https://github.com/cncf/k8s-conformance), which check that a cluster behaves as Kubernetes should. Some of them cannot pass here, however well you have built your cluster.

In this course the controlplane nodes run only the control plane. They have no kubelet, Calico or kube-proxy, so they are not part of the pod network, and `kube-apiserver` cannot connect to pods or to service addresses. The worker nodes can, so your applications are not affected. This applies to both the VirtualBox and Apple Silicon builds, as the labs are the same for both.

These tests need `kube-apiserver` to connect to a pod:

| Tests | Why `kube-apiserver` connects to a pod |
|-------|-----------------------------------------|
| Most of `AdmissionWebhook` | To call an admission webhook running in a pod |
| `CustomResourceConversionWebhook`, and `CustomResourceFieldSelectors` with multiple versions | To call a conversion webhook running in a pod |
| `Aggregator` | To forward requests to an additional API server running in a pod. This also needs `--requestheader-*` and `--proxy-client-*` arguments, which we do not set. |
| `Proxy version v1` | To proxy HTTP requests to pods and services, which is what this tests |
| `DNS should provide...` and `DNS should resolve...` | The test reads its results from a pod through the API server proxy. DNS itself works. |
| `Update Demo`, `Guestbook application`, `PreStop`, and `should serve a basic image on each replica` | The test checks its pods through the API server proxy |

Many of these wait for several minutes before they fail, so they also make the run take much longer. We skip them by giving `ginkgo` a regular expression that matches their names:

```bash
SKIP='AdmissionWebhook.*(listing|patching|should be able to deny|should (deny|honor|mutate|not be able|unconditionally))'
SKIP+='|CustomResourceConversionWebhook'
SKIP+='|MUST list and watch custom resources matching the field selector'
SKIP+='|Sample API Server using the current Aggregator'
SKIP+='|Proxy version v1|DNS should (provide|resolve)'
SKIP+='|Update Demo|Guestbook application|should call prestop when killing a pod'
SKIP+='|should serve a basic image on each replica'
```

As some tests are skipped, this shows that your cluster is working correctly, but it is not a full conformance test. To run them all, use `SKIP=''`, and expect the tests in the table to fail.

If you do run them all, the failed tests leave webhooks behind. These can stop other resources from being created or deleted, so remove them when the run has finished:

```
kubectl get validatingwebhookconfigurations,mutatingwebhookconfigurations -o name | grep '/webhook-' | xargs -r kubectl delete
```

## Run the tests

The number of CPUs on `controlplane01` sets how many tests to run in parallel.

```bash
cd ~/e2e
./ginkgo --nodes=$(nproc) --no-color --timeout=6h \
  --focus='\[Conformance\]' --skip="${SKIP}" \
  ./e2e.test -- --kubeconfig=${HOME}/.kube/config --provider=skeleton 2>&1 | tee e2e.log
```

While this is running, you can open an additional session on `controlplane01` from your workstation and watch the activity in the cluster -

```
watch kubectl get all -A
```

Few tests finish in the first few minutes, and the last 29 are slower as they run one at a time. See [below](#test-results) for how long it took us.

The number of tests run and passed will be displayed at the end. With the skips above, all of them should pass.

> Output

```
Ran 430 of 3303 Specs in 3980.158 seconds
SUCCESS! -- 430 Passed | 0 Failed | 0 Pending | 2873 Skipped
```

To list any that failed:

```bash
grep -a -A1 -E '^• \[(FAILED|PANICKED|TIMEDOUT)\]' e2e.log
```

## Test results

These are our results from December 2026, for you to compare with yours. Both runs used the skips above, on newly built clusters.

| Build | Tests run | Passed | Failed | Time |
|-------|-----------|--------|--------|------|
| Apple Silicon | 430 | 430 | 0 | 1 hour 6 minutes |
| VirtualBox | 430 | 430 | 0 | 1 hour 13 minutes |

These are the computers we used:

| Build | CPU | RAM | Software |
|-------|-----|-----|----------|
| Apple Silicon | M3 Pro (6 performance and 6 efficiency cores) | 36GB | macOS 26.4.1, Multipass 1.17.2 |
| VirtualBox | Intel Core i7-7800X desktop processor (6 cores, 12 threads) | 32GB | Windows 10, VirtualBox 7.2.22, Vagrant 2.4.9 |

These are the virtual machines, as created by the deploy script on Apple Silicon, and by the `Vagrantfile` with its default settings on VirtualBox:

| VM | Apple Silicon | VirtualBox |
|----|---------------|------------|
| `controlplane01` | 2 CPUs, 2GB RAM, 10GB disk | 2 CPUs, 2GB RAM, 31GB disk |
| `controlplane02` | 2 CPUs, 2GB RAM, 5GB disk | 1 CPU, 2GB RAM, 31GB disk |
| `loadbalancer` | 1 CPU, 512MB RAM, 5GB disk | 1 CPU, 512MB RAM, 31GB disk |
| `node01`, `node02` | 2 CPUs, 2GB RAM, 10GB disk | 1 CPU, 2GB RAM, 31GB disk |

As `controlplane01` has 2 CPUs, 2 tests ran in parallel on both builds. Each time we checked during the runs, at least 900MB of its RAM was available on Apple Silicon, and at least 775MB on VirtualBox.

| Software | Version |
|----------|---------|
| Ubuntu | Apple Silicon: 24.04.5 LTS (kernel 6.8.0-155)<br>VirtualBox: 24.04.3 LTS (kernel 6.8.0-86) |
| Kubernetes and test package | v1.38.0 |
| etcd | 3.7.3 |
| containerd | 2.3.9 |
| runc | 1.3.4 |
| CNI plugins | 1.9.1 |
| Calico | v3.33.1 |
| CoreDNS | 1.15.0 |

Prev: [Smoke Test](./16-smoke-test.md)