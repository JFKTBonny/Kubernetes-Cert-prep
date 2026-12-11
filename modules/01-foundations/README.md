# 01 · Foundations — How Kubernetes Thinks

> **Exam relevance**
> CKA — underpins everything; directly tested via *Cluster Architecture* (25%) and *Troubleshooting cluster components* (30%).
> CKAD — underpins everything; not a standalone domain.

## What you'll learn

1. The declarative model and the reconciliation loop
2. Every cluster component, what it does, and where it runs
3. The anatomy of a Kubernetes object; labels, selectors, annotations
4. Namespaces and scope
5. kubectl and kubeconfig

---

## 1. The declarative model

### Mental model: a thermostat

You don't tell a thermostat "turn on the heater for 12 minutes". You set **20 °C**
and it continuously compares *desired* with *actual* and acts on the difference.

Kubernetes works the same way:

```
You write desired state ──► API server stores it in etcd
                                      │
           ┌──────────────────────────┘
           ▼
   Controller watches ──► compares desired vs actual ──► acts ──► repeat forever
```

- `spec` = what you want. `status` = what the system observed. Controllers try to
  make `status` match `spec`.
- **Nothing happens "once".** Delete a pod owned by a Deployment and it comes back,
  because the ReplicaSet controller sees 2 pods where 3 are desired.
- This is why troubleshooting is about finding **which controller can't do its job,
  and why** (module 11).

### Imperative vs declarative — which to use in the exam?

| Style | Example | When |
|---|---|---|
| Imperative command | `k create deploy web --image=nginx` | Fastest for simple objects |
| Imperative + file | `k create -f web.yaml` | Fails if it exists — good for "create" tasks |
| Declarative | `k apply -f web.yaml` | Create *or update*; idempotent |

**Exam pattern:** imperative to generate (`$do`), edit the file, then `apply`.

## 2. Cluster architecture

```
                 ┌──────────────── CONTROL PLANE ────────────────┐
  kubectl ─────► │ kube-apiserver ◄──► etcd                      │
                 │      ▲    ▲                                    │
                 │      │    └─ kube-scheduler                    │
                 │      └────── kube-controller-manager           │
                 │             (cloud-controller-manager, optional)│
                 └──────▲─────────────────────────────────────────┘
                        │ (everything talks only to the API server)
       ┌────────────────┴──────────┐        ┌───────────────────────────┐
       │ WORKER NODE               │        │ WORKER NODE               │
       │ kubelet ─► CRI runtime    │        │ kubelet ─► containerd     │
       │ kube-proxy                │        │ kube-proxy                │
       │ CNI plugin                │        │ CNI plugin                │
       └───────────────────────────┘        └───────────────────────────┘
```

| Component | Job | Runs as (kubeadm) | Config lives in |
|---|---|---|---|
| **kube-apiserver** | The only component that talks to etcd. AuthN, AuthZ, admission, validation, REST API. | Static pod | `/etc/kubernetes/manifests/kube-apiserver.yaml` |
| **etcd** | Consistent key-value store — the cluster's entire state | Static pod | `/etc/kubernetes/manifests/etcd.yaml` |
| **kube-scheduler** | Picks a node for each unscheduled pod (filter → score → bind) | Static pod | `/etc/kubernetes/manifests/kube-scheduler.yaml` |
| **kube-controller-manager** | Runs the built-in controllers (Deployment, ReplicaSet, Node, Job, EndpointSlice, ServiceAccount…) | Static pod | `/etc/kubernetes/manifests/kube-controller-manager.yaml` |
| **kubelet** | Node agent: makes the pods assigned to its node actually run, reports status | **systemd service** (not a pod!) | `/var/lib/kubelet/config.yaml`, `/etc/kubernetes/kubelet.conf` |
| **kube-proxy** | Programs node networking rules so Service IPs work | DaemonSet | ConfigMap `kube-proxy` in `kube-system` |
| **Container runtime** | Pulls images, runs containers (containerd, CRI-O) via CRI | systemd service | `/etc/containerd/config.toml` |
| **CoreDNS** | Cluster DNS | Deployment | ConfigMap `coredns` in `kube-system` |

**Static pods**: the kubelet runs any manifest it finds in `staticPodPath`
(default `/etc/kubernetes/manifests`) directly — no API server needed. That's how the
control plane can start before the API server exists. Edit the file → the kubelet
restarts the pod. (More in module 03 §5 and module 11 §3.)

### What happens when you run `kubectl create deploy web --image=nginx`

1. kubectl sends a POST to the API server.
2. API server: authenticates you → authorizes (RBAC) → runs admission → validates → stores the Deployment in etcd.
3. Deployment controller sees a new Deployment → creates a ReplicaSet.
4. ReplicaSet controller sees 0/1 pods → creates a Pod (no `nodeName` yet).
5. Scheduler sees an unscheduled Pod → picks a node → writes `spec.nodeName`.
6. The kubelet on that node sees a pod bound to it → asks the runtime to pull and start the container → CNI gives it an IP.
7. kubelet reports status → you see `Running`.

**Use this chain for troubleshooting:** a pod stuck at `Pending` with no node →
step 5 failed (scheduler or constraints). Stuck at `ContainerCreating` → step 6
(image, volume, CNI). No pod at all → step 3–4 (controller-manager, quota, admission).

## 3. Anatomy of an object

```yaml
apiVersion: apps/v1          # API group/version — `k api-resources` shows it
kind: Deployment             # the type
metadata:
  name: web                  # unique per kind per namespace
  namespace: shop
  labels:                    # identifying, selectable key/values
    app: web
    tier: frontend
  annotations:               # non-identifying metadata (tools, notes); not selectable
    team: payments
spec:                        # desired state — you write this
  replicas: 3
  selector:
    matchLabels:
      app: web               # which pods this Deployment owns...
  template:
    metadata:
      labels:
        app: web             # ...so the template MUST carry matching labels
    spec:
      containers:
      - name: web
        image: nginx:1.27
status: {}                   # observed state — the system writes this
```

### Labels and selectors — the glue of Kubernetes

Nothing in Kubernetes references pods by name. Services, Deployments, NetworkPolicies,
PDBs and affinity rules all find pods **by label selector**. Most "it's not
working" bugs in the exam are selector mismatches.

```bash
k get po -l app=web,tier!=backend         # equality-based
k get po -l 'env in (prod,staging)'        # set-based
k label po web-abc env=prod                # add
k label po web-abc env=staging --overwrite # change
k label po web-abc env-                    # remove (trailing dash)
```

### Owner references and garbage collection

A ReplicaSet's pods carry `metadata.ownerReferences` pointing to it. Delete the owner
and the garbage collector deletes the dependents (`--cascade=orphan` to keep them).

## 4. Namespaces and scope

- Namespaces partition **names, RBAC, quotas, and policies** — not the network (pods
  in different namespaces can talk unless a NetworkPolicy stops them).
- Some kinds are **cluster-scoped**: Nodes, PersistentVolumes, StorageClasses,
  ClusterRoles, ClusterRoleBindings, Namespaces, CRDs, PriorityClasses,
  IngressClasses. `k api-resources --namespaced=false` lists them.
- Built-in namespaces: `default`, `kube-system` (control plane, DNS, proxy),
  `kube-public` (readable by all), `kube-node-lease` (node heartbeats).

## 5. kubectl and kubeconfig

A kubeconfig has three lists and a pointer:

```yaml
clusters:   # where: API server URL + CA certificate
users:      # who: client cert/key, token, or exec plugin
contexts:   # a named (cluster, user, namespace) triple
current-context: dev-admin@prod
```

kubectl reads `$KUBECONFIG` (colon-separated list, merged) or `~/.kube/config`.

```bash
k config get-contexts
k config use-context <name>
k config set-context --current --namespace=shop
k config view --minify --raw          # only the current context, with secrets
k --kubeconfig=/path/other.conf get no
```

---

## Commands you must know

```bash
k api-resources                      # all kinds, short names, groups, scope
k api-versions                       # all group/versions served
k explain <kind>.<field> [--recursive]
k get <kind> -o yaml | -o wide | --show-labels | -l <selector> | -A
k describe <kind> <name>             # human summary + events
k get events --sort-by=.lastTimestamp
k cluster-info
k get --raw='/readyz?verbose'        # API server health checks
```

## Exam tips

- `k get all` does **not** show everything (no ConfigMaps, Secrets, PVCs, Ingresses…). Name the kinds: `k get deploy,svc,cm,secret,pvc,ing`.
- Short names save time: `po deploy rs ds sts svc ep cm secret sa ns no pv pvc sc ing netpol cj job hpa pdb crd`.
- `k explain` respects the server's API version — it's always accurate for the cluster in front of you.

## Common pitfalls

- Deployment `selector` doesn't match the template labels → API rejects it. It's immutable afterwards.
- Thinking kubelet is a pod. It's a systemd service; a broken kubelet means `systemctl`/`journalctl`, not `kubectl logs`.
- Editing `/etc/kubernetes/manifests/*.yaml` and expecting `kubectl apply` — the kubelet picks up static pod changes on its own; just save the file and wait.

## Check yourself

1. Which component writes `spec.nodeName`? Which component acts on it?
2. Why does a deleted pod from a Deployment come back, but a deleted bare pod doesn't?
3. A Service selects `app=web`; your pods have `app: Web`. What happens?
4. Name four cluster-scoped kinds.
5. Where would you look if the scheduler isn't running on a kubeadm cluster?

<details><summary>Answers</summary>

1. The scheduler writes it (via a binding); the kubelet on that node acts on it.
2. The ReplicaSet controller reconciles replica count; a bare pod has no controller.
3. No endpoints — labels are case-sensitive. The Service routes nowhere.
4. Any of: Node, PersistentVolume, StorageClass, ClusterRole, ClusterRoleBinding, Namespace, CRD, PriorityClass, IngressClass.
5. `k -n kube-system get po`, then `/etc/kubernetes/manifests/kube-scheduler.yaml`, then `crictl ps -a` / `crictl logs` on the control-plane node, and kubelet logs.
</details>

## Docs to bookmark

- Concepts → Overview → Components · Cluster Architecture
- Reference → kubectl → Quick Reference (the "kubectl cheat sheet" page)
- Concepts → Overview → Working with Objects → Labels and Selectors

→ **Now do the [labs](labs.md).**
