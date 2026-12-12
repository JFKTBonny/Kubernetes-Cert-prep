# 09 · Cluster Lifecycle — Labs

These labs need the **kubeadm VM lab** (lab-setup Option B). Snapshot your VMs before
each lab so you can roll back in seconds.

---

## Lab 9.1 — Build a cluster from scratch ⏱ 30 min · ★★★

On fresh VMs `cp` and `worker1`:

1. Prepare both nodes **by hand** (read `scripts/prep-node.sh` once, then do it without it).
2. `kubeadm init` with pod CIDR `192.168.0.0/16`; set up kubectl for your user.
3. Install Calico (or any CNI) and confirm `cp` is `Ready`.
4. Join `worker1`. Run a test Deployment with 2 replicas and confirm one lands on `worker1`.

<details><summary>Solution outline</summary>

Follow `scripts/prep-node.sh` step by step, then:

```bash
sudo kubeadm init --pod-network-cidr=192.168.0.0/16
mkdir -p ~/.kube && sudo cp /etc/kubernetes/admin.conf ~/.kube/config && sudo chown $(id -u):$(id -g) ~/.kube/config
# install the CNI from its current quick-start manifest/operator
kubectl get no -w                                      # Ready after CNI pods run
kubeadm token create --print-join-command              # run output on worker1 with sudo
kubectl create deploy t --image=nginx:1.27 --replicas=2 && kubectl get po -o wide
```

Common failures: containerd not using `SystemdCgroup = true` (control-plane pods restart in a loop), swap still on (kubelet won't start), `ip_forward` not set (preflight error).
</details>

## Lab 9.2 — Upgrade one minor version ⏱ 25 min · ★★★

Cluster at v1.36.x. Upgrade the control plane and `worker1` to the latest v1.37 patch.
Workloads must keep running (drain before upgrading each kubelet).

<details><summary>Solution</summary>

Follow README §4 exactly. Checks:

```bash
kubeadm version              # on each node after upgrading kubeadm
sudo kubeadm upgrade plan    # shows the target
kubectl get no               # both nodes report v1.37.x at the end
kubectl -n kube-system get po -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image | grep kube-
```
</details>

## Lab 9.3 — etcd backup and restore ⏱ 15 min · ★★★

1. Create Deployment `before-backup`.
2. Back up etcd to `/opt/backup/snap.db`. Verify the snapshot.
3. Create Deployment `after-backup`.
4. Restore the snapshot to `/var/lib/etcd-from-backup` and make the cluster use it.
5. Confirm `before-backup` exists and `after-backup` doesn't.

<details><summary>Solution</summary>

```bash
kubectl create deploy before-backup --image=nginx:1.27
sudo grep -E 'cert-file|key-file|trusted-ca-file|listen-client' /etc/kubernetes/manifests/etcd.yaml
sudo mkdir -p /opt/backup
sudo ETCDCTL_API=3 etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /opt/backup/snap.db
sudo etcdutl snapshot status /opt/backup/snap.db -w table

kubectl create deploy after-backup --image=nginx:1.27

sudo etcdutl snapshot restore /opt/backup/snap.db --data-dir /var/lib/etcd-from-backup
sudo sed -i 's|path: /var/lib/etcd$|path: /var/lib/etcd-from-backup|' /etc/kubernetes/manifests/etcd.yaml
sudo grep -n -A2 'hostPath' /etc/kubernetes/manifests/etcd.yaml      # confirm only the etcd-data hostPath changed

# wait 1–2 minutes
sudo crictl ps | grep -E 'etcd|apiserver'
kubectl get deploy        # before-backup only
```

If `etcdutl` isn't installed, `etcdctl snapshot restore` (same flags, deprecated) works on etcd 3.5.
No etcd client on your VM? See lab-setup § "Install the etcd client tools".

**No VMs yet? Practise the backup half on kind.** The etcd image ships `etcdctl`, and
`/var/lib/etcd` is a hostPath, so the snapshot lands on the node:

```bash
k -n kube-system exec etcd-cert-prep-control-plane -- etcdctl \
  --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /var/lib/etcd/snap.db
k -n kube-system exec etcd-cert-prep-control-plane -- etcdctl snapshot status /var/lib/etcd/snap.db -w table
docker exec cert-prep-control-plane rm /var/lib/etcd/snap.db      # clean up
```

The restore half needs a real node: do it on the kubeadm lab.
</details>

## Lab 9.4 — Certificates ⏱ 8 min · ★★

1. Write the expiry date of the API server certificate to `/opt/cert-expiry.txt`.
2. List the DNS SANs of the API server certificate.
3. Renew only the API server certificate and make the API server use it.

<details><summary>Solution</summary>

```bash
sudo openssl x509 -in /etc/kubernetes/pki/apiserver.crt -noout -enddate | sudo tee /opt/cert-expiry.txt
sudo openssl x509 -in /etc/kubernetes/pki/apiserver.crt -noout -ext subjectAltName
sudo kubeadm certs check-expiration
sudo kubeadm certs renew apiserver
# restart the static pod so it loads the new cert:
sudo mv /etc/kubernetes/manifests/kube-apiserver.yaml /tmp/ && sleep 20 && \
sudo mv /tmp/kube-apiserver.yaml /etc/kubernetes/manifests/
```
</details>

## Lab 9.5 — Join with an expired token ⏱ 6 min · ★★

`kubeadm reset` worker1, delete its Node object, then rejoin it — assuming the original token has expired.

<details><summary>Solution</summary>

```bash
# on worker1
sudo kubeadm reset -f
# on cp
kubectl delete node worker1
kubeadm token create --print-join-command
# on worker1: run the printed command with sudo
kubectl get no -w
```
</details>

## Lab 9.6 — Change a control-plane flag ⏱ 8 min · ★★

Add the admission plugin `AlwaysPullImages` to the API server (keep the existing ones)
and verify it's active.

<details><summary>Solution</summary>

```bash
sudo cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak   # backup OUTSIDE manifests/
sudo vi /etc/kubernetes/manifests/kube-apiserver.yaml
#   - --enable-admission-plugins=NodeRestriction,AlwaysPullImages
watch sudo crictl ps | grep apiserver           # restarts within ~30 s
kubectl -n kube-system get po -l component=kube-apiserver -o yaml | grep admission
kubectl run t --image=nginx:1.27 && kubectl get po t -o jsonpath='{.spec.containers[0].imagePullPolicy}'   # Always
```

Never leave backup copies **inside** `/etc/kubernetes/manifests/` — the kubelet will try to run them too.
</details>

---

Restore your VM snapshot when done.
