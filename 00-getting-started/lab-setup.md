# Lab Setup — Build Somewhere to Break Things

You need **two kinds of lab**:

| Lab | Good for | Not good for |
|---|---|---|
| **kind** (Kubernetes in Docker) | 90% of practice: workloads, config, RBAC, services, NetworkPolicy*, Helm, Kustomize. Starts in ~60 s, disposable. | kubeadm install/upgrade, kubelet/systemd troubleshooting, etcd restore on a real node |
| **kubeadm on VMs** | CKA cluster lifecycle: install, join, upgrade, etcd backup/restore, broken kubelet, certificates | Quick iteration (slower to rebuild) |

\* kind's default CNI (kindnet) supports NetworkPolicy in recent kind releases. If
your policies seem to be ignored, check your kind version or install Calico/Cilium.

Free browser-based playgrounds (e.g. Killercoda's CKA/CKAD scenarios) are a good
third option when you're away from your machine.

---

## Option A — kind (start here)

**Requires:** Docker (or Podman), `kubectl`, `kind`.

```bash
# Install kind (Linux amd64 — see https://kind.sigs.k8s.io for other platforms)
# Pick the latest release from https://github.com/kubernetes-sigs/kind/releases
curl -Lo ./kind https://kind.sigs.k8s.io/dl/latest/kind-linux-amd64
chmod +x ./kind && sudo mv ./kind /usr/local/bin/kind

# Create a 1 control-plane + 2 worker cluster from this repo's config
./scripts/lab-up.sh            # wraps: kind create cluster --config scripts/kind-cluster.yaml

kubectl get nodes -o wide
```

The config ([`scripts/kind-cluster.yaml`](../scripts/kind-cluster.yaml)) gives you
three nodes, so scheduling exercises (taints, affinity, DaemonSets, drain) actually
mean something, and maps NodePort 30080 to your host for Service labs.

**Add-ons you'll want** (the script offers to install them):

```bash
# metrics-server — needed for `kubectl top` and HPA
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
# kind's kubelets use self-signed certs, so metrics-server needs this flag in a lab:
kubectl -n kube-system patch deployment metrics-server --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'

# Gateway API CRDs (standard channel) — for module 06
# Check https://gateway-api.sigs.k8s.io for the current release tag
kubectl apply -f https://github.com/kubernetes-sigs/gateway-api/releases/latest/download/standard-install.yaml
```

**Reset when things get messy:**

```bash
./scripts/lab-down.sh && ./scripts/lab-up.sh
```

Tip: To pin the node Kubernetes version to the exam version, set the `image:` field
for each node in `kind-cluster.yaml` to the `kindest/node:v1.37.x` tag listed in the
kind release notes.

---

## Option B — kubeadm on VMs (essential for CKA)

**Requires:** 2–3 Ubuntu 24.04 VMs, each ≥ 2 vCPU / 2 GB RAM (control plane ≥ 2 GB).
Multipass, Vagrant, or any cloud provider works.

```bash
# Multipass example
multipass launch 24.04 --name cp     --cpus 2 --memory 4G --disk 20G
multipass launch 24.04 --name worker1 --cpus 2 --memory 2G --disk 20G
multipass transfer scripts/prep-node.sh cp:     && multipass transfer scripts/prep-node.sh worker1:
```

### 1. Prepare every node (control plane and workers)

[`scripts/prep-node.sh`](../scripts/prep-node.sh) does exactly what the official
kubeadm install guide asks, with comments explaining each step:

```bash
sudo K8S_MINOR=v1.37 bash prep-node.sh
```

It: disables swap, loads `overlay` + `br_netfilter`, enables IP forwarding, installs
containerd with the **systemd cgroup driver**, adds the `pkgs.k8s.io` repo for your
chosen minor version, installs `kubeadm kubelet kubectl`, and holds them.

**Read the script before running it.** Doing these steps by hand once is good CKA
practice — the exam can ask you to install or join a node.

### 2. Initialise the control plane

```bash
sudo kubeadm init --pod-network-cidr=192.168.0.0/16   # CIDR must match your CNI's config

mkdir -p $HOME/.kube
sudo cp /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config
```

### 3. Install a CNI (nodes stay `NotReady` until you do)

Pick one and follow its current quick-start (Calico, Cilium, Flannel). Make sure its
pod CIDR matches `--pod-network-cidr`.

### 4. Join workers

```bash
# On the control plane — prints a ready-to-run join command
kubeadm token create --print-join-command
# On each worker
sudo kubeadm join <cp-ip>:6443 --token ... --discovery-token-ca-cert-hash sha256:...
```

### 5. Install the etcd client tools (control plane)

The exam gives you `etcdctl` and `etcdutl`; a kubeadm cluster doesn't (etcd runs only
inside its static pod). Install the client binaries matching your etcd version, so the
backup/restore labs in module 09 work exactly like the exam:

```bash
ETCD_VER=$(kubectl -n kube-system get po -l component=etcd \
  -o jsonpath='{.items[0].spec.containers[0].image}' | sed 's/.*://; s/-.*//')   # e.g. 3.6.5
curl -fsSL "https://github.com/etcd-io/etcd/releases/download/v${ETCD_VER}/etcd-v${ETCD_VER}-linux-amd64.tar.gz" \
  | sudo tar xz -C /usr/local/bin --strip-components=1 \
      "etcd-v${ETCD_VER}-linux-amd64/etcdctl" "etcd-v${ETCD_VER}-linux-amd64/etcdutl"
etcdctl version && etcdutl version
```

### 6. Snapshot your VMs

Take a VM snapshot of the fresh cluster. You'll break it often (module 11) — restoring
a snapshot is faster than reinstalling.

**Version tip for upgrade practice:** install one minor version *below* the exam
version (e.g. `K8S_MINOR=v1.36`), so you can practise `kubeadm upgrade` to v1.37.

---

## Configure your shell like the exam

```bash
source scripts/exam-shell.sh     # aliases, completion, $do / $now helpers, vim settings
```

See [kubectl-speed.md](kubectl-speed.md) for what's in it and why.

## Lab hygiene habits (these become exam habits)

- One **namespace per exercise**: `k create ns lab-04 && k config set-context --current --namespace lab-04`
- When done: `k delete ns lab-04` — a clean slate for the next one.
- Keep a `~/practice/` folder of the manifests you write. Re-typing them from memory a
  week later is excellent revision.
