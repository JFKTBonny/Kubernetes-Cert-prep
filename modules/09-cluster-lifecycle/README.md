# 09 · Cluster Lifecycle — kubeadm, Upgrades, etcd, HA

> **Exam relevance**
> CKA only — *Cluster Architecture, Installation & Configuration* (25%): prepare infrastructure, create and manage clusters with kubeadm, manage the cluster lifecycle, HA control plane. Feeds *Troubleshooting* (30%).

## What you'll learn

1. A kubeadm cluster on disk — where everything lives
2. Preparing nodes and running `kubeadm init`
3. Joining nodes, tokens, kubeconfigs, certificates
4. Upgrading a cluster
5. Backing up and restoring etcd
6. Highly available control planes

> The commands below follow the official kubeadm docs for Debian/Ubuntu nodes. Versions
> like `1.37.1` are examples — always use the exact version the task names.

---

## 1. A kubeadm cluster on disk

```
/etc/kubernetes/
├── admin.conf                 # cluster-admin kubeconfig (super-admin.conf also exists)
├── kubelet.conf               # kubelet's kubeconfig
├── controller-manager.conf
├── scheduler.conf
├── manifests/                 # static pods — the control plane
│   ├── etcd.yaml
│   ├── kube-apiserver.yaml
│   ├── kube-controller-manager.yaml
│   └── kube-scheduler.yaml
└── pki/                       # certificates
    ├── ca.crt / ca.key        # cluster CA
    ├── apiserver.crt / .key
    ├── apiserver-kubelet-client.crt
    ├── apiserver-etcd-client.crt
    ├── front-proxy-ca.crt ...
    ├── sa.key / sa.pub        # ServiceAccount token signing
    └── etcd/
        ├── ca.crt / ca.key    # separate etcd CA
        ├── server.crt / .key
        ├── peer.crt / .key
        └── healthcheck-client.crt
/var/lib/kubelet/config.yaml   # KubeletConfiguration (staticPodPath, cgroupDriver, clusterDNS…)
/var/lib/kubelet/kubeadm-flags.env
/usr/lib/systemd/system/kubelet.service.d/10-kubeadm.conf   # systemd drop-in (path varies by distro)
/var/lib/etcd/                 # etcd data dir (hostPath in etcd.yaml)
```

**Mental model:** the kubelet is the only thing systemd starts. The kubelet reads
`manifests/` and starts etcd and the control plane as static pods. Every control-plane
"configuration change" is therefore **an edit to a YAML file the kubelet watches**.

## 2. Preparing nodes and `kubeadm init`

Prerequisites on every node (automated in [`scripts/prep-node.sh`](../../scripts/prep-node.sh)):

| Requirement | Why |
|---|---|
| Swap off (`swapoff -a`, remove from `/etc/fstab`) — unless you configure kubelet swap support | kubelet fails by default with swap on |
| Kernel modules `overlay`, `br_netfilter` | Container filesystem layers; bridged traffic visible to iptables |
| `net.ipv4.ip_forward = 1` (sysctl) | Pods' traffic must be routable through the node |
| A CRI runtime (containerd) with **systemd cgroup driver** | Must match the kubelet's `cgroupDriver: systemd` |
| `kubeadm`, `kubelet`, `kubectl` from `pkgs.k8s.io`, held | Same minor version as the target cluster |
| Unique hostname, MAC, `product_uuid`; required ports open (6443, 2379-2380, 10250, 10257, 10259) | |

```bash
# --pod-network-cidr must match the CNI's configuration
# --control-plane-endpoint: set it now if you might add HA control-plane nodes later
sudo kubeadm init \
  --kubernetes-version=v1.37.1 \
  --pod-network-cidr=10.244.0.0/16 \
  --apiserver-advertise-address=192.168.56.10 \
  --control-plane-endpoint=cp.example.local:6443

mkdir -p $HOME/.kube && sudo cp /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config
# then install a CNI
```

Equivalent with a config file (`kubeadm config print init-defaults` gives a template):

```yaml
apiVersion: kubeadm.k8s.io/v1beta4
kind: ClusterConfiguration
kubernetesVersion: v1.37.1
controlPlaneEndpoint: cp.example.local:6443
networking:
  podSubnet: 10.244.0.0/16
  serviceSubnet: 10.96.0.0/12
```

`sudo kubeadm init --config kubeadm.yaml`. `kubeadm reset` undoes an init/join on a node.

## 3. Joining, tokens, kubeconfigs, certificates

```bash
# On the control plane
kubeadm token list
kubeadm token create --print-join-command        # tokens expire after 24 h by default
# On the worker (as root)
kubeadm join cp.example.local:6443 --token abcdef.0123456789abcdef \
  --discovery-token-ca-cert-hash sha256:<hash>
```

### Certificates

kubeadm-issued component certificates last **1 year**; the CA lasts 10 years.
`kubeadm upgrade` renews them automatically.

```bash
kubeadm certs check-expiration
kubeadm certs renew all              # then restart control-plane static pods (move manifests out and back)
openssl x509 -in /etc/kubernetes/pki/apiserver.crt -noout -text | grep -A1 -E 'Not After|Subject Alternative'
```

Kubelet client certs rotate automatically (`rotateCertificates: true` in the kubelet config).

## 4. Upgrading a cluster

### Rules

- One **minor** version at a time: 1.36 → 1.37, never 1.35 → 1.37.
- **Control plane first**, then workers.
- Components may lag the API server: kubelet up to three minor versions older; never newer.
- `pkgs.k8s.io` has **one repository per minor version** — change the repo before you can see the new packages.

### Control plane node

```bash
# 1. Point apt at the new minor repo
sudo sed -i 's|/v1.36/|/v1.37/|' /etc/apt/sources.list.d/kubernetes.list
sudo apt-get update
apt-cache madison kubeadm | head -3                 # find the exact version string

# 2. Upgrade kubeadm
sudo apt-mark unhold kubeadm
sudo apt-get install -y kubeadm='1.37.1-*'
sudo apt-mark hold kubeadm
kubeadm version

# 3. Plan and apply (first control-plane node only; other CP nodes use `kubeadm upgrade node`)
sudo kubeadm upgrade plan
sudo kubeadm upgrade apply v1.37.1

# 4. Drain, upgrade kubelet + kubectl, restart, uncordon
kubectl drain cp1 --ignore-daemonsets
sudo apt-mark unhold kubelet kubectl
sudo apt-get install -y kubelet='1.37.1-*' kubectl='1.37.1-*'
sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload && sudo systemctl restart kubelet
kubectl uncordon cp1
```

### Each worker node

```bash
# On the worker: repo + kubeadm as above, then
sudo kubeadm upgrade node                           # updates the local kubelet config
# From a kubectl machine
kubectl drain worker1 --ignore-daemonsets --delete-emptydir-data
# On the worker
sudo apt-mark unhold kubelet kubectl
sudo apt-get install -y kubelet='1.37.1-*' kubectl='1.37.1-*'
sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload && sudo systemctl restart kubelet
# From a kubectl machine
kubectl uncordon worker1
kubectl get nodes                                   # VERSION column shows the kubelet version
```

**Exam tips for upgrades:** read the task carefully — "upgrade the control plane only",
"upgrade to exactly 1.37.1", "do not upgrade etcd" (`kubeadm upgrade apply --etcd-upgrade=false`).
Exit `ssh` sessions back to the base host when done.

## 5. Backing up and restoring etcd

### Find the connection details — don't memorise them

```bash
sudo grep -E 'listen-client-urls|cert-file|key-file|trusted-ca-file|data-dir' /etc/kubernetes/manifests/etcd.yaml
```

### Backup

```bash
sudo ETCDCTL_API=3 etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /opt/backup/etcd-snapshot.db

sudo etcdutl snapshot status /opt/backup/etcd-snapshot.db -w table   # verify
```

(`ETCDCTL_API=3` is the default in etcd ≥ 3.4 — harmless to set.)

### Restore

Restoring writes a **new data directory** from the snapshot; then you point etcd at it.

```bash
# 1. Restore to a NEW directory (etcdutl; older setups: `etcdctl snapshot restore`)
sudo etcdutl snapshot restore /opt/backup/etcd-snapshot.db --data-dir /var/lib/etcd-restored

# 2. Point the etcd static pod at it — edit the hostPath of the etcd-data volume
sudo vi /etc/kubernetes/manifests/etcd.yaml
#   volumes:
#   - hostPath:
#       path: /var/lib/etcd-restored      # was /var/lib/etcd
#       type: DirectoryOrCreate
#     name: etcd-data

# 3. Wait — the kubelet recreates etcd; the API server reconnects (1–2 min)
watch sudo crictl ps            # etcd and kube-apiserver come back
kubectl get po -A               # state is now from the snapshot
```

If the API server pods get stuck after a restore, restarting kubelet
(`sudo systemctl restart kubelet`) or briefly moving the other control-plane manifests
out of `manifests/` and back helps them restart cleanly.

## 6. Highly available control planes

Two topologies:

| | Stacked etcd | External etcd |
|---|---|---|
| Layout | etcd runs on each control-plane node | etcd on its own hosts |
| Nodes | ≥ 3 control-plane | ≥ 3 control-plane + ≥ 3 etcd |
| Trade-off | Simpler, fewer machines; losing a node loses an etcd member too | More resilient, more to manage |

Building blocks:

- A **load balancer** in front of all API servers (port 6443). Use its address as `--control-plane-endpoint` from day one.
- etcd needs a **quorum**: `(n/2)+1` members. 3 members tolerate 1 failure; 5 tolerate 2. Use odd numbers.
- Scheduler and controller-manager run on every CP node but use **leader election** — only one is active.

```bash
# First CP node
sudo kubeadm init --control-plane-endpoint "lb.example.local:6443" --upload-certs
# Additional CP nodes — the join command printed by init includes:
sudo kubeadm join lb.example.local:6443 --token ... --discovery-token-ca-cert-hash sha256:... \
  --control-plane --certificate-key <key>
# Certificate key expires after 2 h; regenerate with:
sudo kubeadm init phase upload-certs --upload-certs
```

```bash
# etcd cluster health
sudo ETCDCTL_API=3 etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key member list -w table
```

---

## Commands you must know

```bash
kubeadm init|join|reset|upgrade plan|upgrade apply|upgrade node
kubeadm token create --print-join-command
kubeadm certs check-expiration|renew
etcdctl snapshot save ; etcdutl snapshot restore|status ; etcdctl member list
apt-mark unhold|hold ; apt-cache madison kubeadm
systemctl daemon-reload ; systemctl restart kubelet ; journalctl -u kubelet
kubectl drain|uncordon
```

## Exam tips

- Copy the etcd cert paths from `etcd.yaml` with `grep` — never type them from memory.
- Before restoring etcd, write down the original `etcd.yaml` data path, so you can revert.
- The upgrade docs page ("Upgrading kubeadm clusters") has every command in order — find it in the docs search during practice until you can reach it in 15 seconds.
- `ssh` into the node the task names. `sudo -i` if you need root. **Exit back** before the next task.

## Common pitfalls

- Forgetting to change the apt repo to the new minor version — `apt-get install kubeadm=1.37...` says "version not found".
- Upgrading kubelet without `systemctl daemon-reload && systemctl restart kubelet` — `k get nodes` still shows the old version.
- Restoring etcd into the **existing** data directory → error (dir not empty) or corruption. Always a new directory.
- Editing `etcd.yaml`'s `--data-dir` flag but not the `hostPath` (or vice versa). The container path and host path must line up: simplest is to change **only** the `hostPath`.
- Running `etcdctl` without TLS flags → connection hangs / `context deadline exceeded`.

## Check yourself

1. In which order do you upgrade: kubeadm, kubelet, control plane components, workers?
2. Which command upgrades a worker node's configuration?
3. What three TLS flags does `etcdctl` need, and where do you find their values?
4. How many etcd members do you need to tolerate two failures?
5. Your token expired. How do you join a new worker?

<details><summary>Answers</summary>

1. On the first CP node: kubeadm → `kubeadm upgrade apply` (control-plane components) → kubelet/kubectl. Then other CP nodes (`upgrade node`), then workers one by one.
2. `kubeadm upgrade node`.
3. `--cacert`, `--cert`, `--key` — from `/etc/kubernetes/manifests/etcd.yaml`.
4. Five.
5. `kubeadm token create --print-join-command` on the control plane, run its output on the worker.
</details>

## Docs to bookmark

- Setup → Production environment → Installing Kubernetes with deployment tools → Bootstrapping clusters with kubeadm (Installing kubeadm · Creating a cluster · HA topology · Creating HA clusters)
- Tasks → Administer a Cluster → Upgrading kubeadm clusters · Operating etcd clusters for Kubernetes · Certificate Management with kubeadm
- Reference → Setup tools → kubeadm

→ **Now do the [labs](labs.md).**
