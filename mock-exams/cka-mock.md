# CKA Mock Exam

**Time: 120 minutes · 16 tasks · 100 points · Pass: 66**

**Environment:** a kubeadm cluster with control-plane node `cp` and worker `worker1`
(rename in your head if yours differ), `kubectl` and `helm` on `cp`, sudo on both nodes.

Setup: on `cp`, run `WORKER=worker1 ./mock-exams/setup-cka.sh`. **Take a VM snapshot first** —
this mock breaks and upgrades things. Solutions: [cka-mock-solutions.md](cka-mock-solutions.md).

Output files go under `/opt/mock-cka/` on `cp` (the setup creates it, writable by you).

---

### Task 1 — 3%

Write the names of all contexts in your kubeconfig to `/opt/mock-cka/q1/contexts.txt`,
one per line, and the **current** context name to `/opt/mock-cka/q1/current.txt`.

### Task 2 — 7% · RBAC

1. In namespace `ops`, create ServiceAccount `log-collector`. It must be able to **get, list and watch pods and read pod logs in every namespace** — nothing more.
2. User `auditor` must have the permissions of the built-in `view` ClusterRole, **only** in namespace `ops`.

### Task 3 — 7% · etcd

Create a snapshot of the cluster's etcd at `/opt/mock-cka/etcd-backup.db` (use the
etcd running on `cp`). Verify it, and write the snapshot's **total key count** to
`/opt/mock-cka/q3/keys.txt`.

### Task 4 — 10% · Upgrade

Upgrade the **control-plane node only** (`kubeadm`, control-plane components, `kubelet`, `kubectl`)
to the next version shown as available by `kubeadm upgrade plan` after pointing the package
repository at the next minor release. Do **not** upgrade `worker1`. The node must be schedulable afterwards.

### Task 5 — 8% · Troubleshooting

Node `worker1` is `NotReady`. Fix it so it's `Ready`, and make sure the fix survives a reboot.
Write the root cause, in one line, to `/opt/mock-cka/q5/cause.txt`.

### Task 6 — 6% · Scheduling · namespace `sched`

Create Deployment `cp-agent` (`busybox:1.36`, `sleep 36000`, **2** replicas) whose pods run
**only on the control-plane node**. Do not remove any taints.

### Task 7 — 5% · Static pod

Create a static pod `static-probe` on `worker1` (`busybox:1.36`, `sleep 36000`), with
resource requests of `cpu: 10m`, `memory: 20Mi`. Confirm it appears in the API.

### Task 8 — 5% · Autoscaling · namespace `sched`

Create Deployment `scale-me` (`nginx:1.27`, CPU request `100m`) and an HPA (`autoscaling/v2`) named
`scale-me` that keeps it between **2** and **6** replicas targeting **60%** average CPU utilisation,
with a scale-down stabilisation window of **120 seconds**.

### Task 9 — 7% · Storage · namespace `storage`

1. Create StorageClass `mock-manual` with provisioner `kubernetes.io/no-provisioner`, binding mode `WaitForFirstConsumer`, reclaim policy `Retain`.
2. Create PV `pv-mock` (500Mi, `ReadWriteOnce`, class `mock-manual`, hostPath `/srv/pv-mock` on any node) with reclaim policy `Retain`.
3. Create PVC `pvc-mock` (200Mi) bound to it, and Pod `pv-user` (`busybox:1.36`) that mounts it at `/data` and writes `hello` to `/data/hello.txt`.

### Task 10 — 7% · NetworkPolicy · namespace `secure-net`

Pods in `secure-net` must accept incoming traffic **only** from pods in namespace
`monitoring` on **TCP 9090**, and from pods **inside `secure-net`** on any port. Outgoing traffic
is not restricted. Name the policy (or policies) as you like.

### Task 11 — 6% · Gateway API

A GatewayClass `mock-class` exists.

1. Create Gateway `mock-gw` in namespace `web-gw` with an HTTP listener named `http` on port 80 that accepts routes from **all** namespaces.
2. Create HTTPRoute `store` in namespace `store` attached to `mock-gw`, for host `store.mock.local`:
   - path prefix `/checkout` → Service `checkout` port 8080;
   - everything else → Service `store` port 80 (**90%**) and Service `store-v2` port 80 (**10%**).

(No controller implements `mock-class`; the objects only need to be correct.)

### Task 12 — 5% · CoreDNS

Configure cluster DNS so that names under `mock.internal` are forwarded to `10.0.0.53`.
All other resolution must keep working. Keep a backup of the original configuration at
`/opt/mock-cka/q12/coredns-backup.yaml`.

### Task 13 — 7% · Helm

Install **metrics-server** with Helm: repo `https://kubernetes-sigs.github.io/metrics-server/`, chart `metrics-server`,
release `metrics-server`, namespace `kube-system`. Because the lab kubelets use self-signed certificates,
the container must receive the argument `--kubelet-insecure-tls`. Afterwards, write the output of
`kubectl top nodes` to `/opt/mock-cka/q13/top.txt`.

### Task 14 — 7% · Troubleshooting · namespace `inventory`

Deployment `inventory` has no ready pods. Fix it so all replicas run. **Do not modify the ConfigMap.**

### Task 15 — 5% · CRDs

1. Find the CRD whose kind is `MockBackup` and write its **full name** to `/opt/mock-cka/q15/crd.txt`.
2. Create a `MockBackup` named `nightly` in namespace `ops` with schedule `0 1 * * *` and target `etcd`.

### Task 16 — 5% · Logs · namespace `monitor`

Pod `crashy` keeps restarting. Write the **logs of its previous container instance** to
`/opt/mock-cka/q16/previous.log` and its current **restart count** (number only) to `/opt/mock-cka/q16/restarts.txt`.

---

**Stop the timer.** → [Solutions](cka-mock-solutions.md)
