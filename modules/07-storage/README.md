# 07 · Storage

> **Exam relevance**
> CKA — *Storage* (10%): StorageClasses and dynamic provisioning; volume types, access modes, reclaim policies; PVs and PVCs.
> CKAD — *Application Design & Build* (20%): utilise persistent and ephemeral volumes.

## What you'll learn

1. Volumes: ephemeral and node-local
2. PersistentVolumes: access modes and reclaim policies
3. PersistentVolumeClaims and binding
4. StorageClasses and dynamic provisioning
5. StatefulSet storage and volume expansion

---

## Mental model: power sockets and appliances

- A **PersistentVolume (PV)** is a socket in the wall — a real piece of storage, provisioned by an admin or automatically. Cluster-scoped.
- A **PersistentVolumeClaim (PVC)** is an appliance's plug: "I need 5Gi, read-write by one node". Namespaced.
- **Binding** plugs one claim into one matching PV — a 1:1, exclusive relationship.
- A **StorageClass** is an electrician on call: when no socket fits, it installs a new one (**dynamic provisioning**) via a provisioner — usually a CSI driver.
- The **pod** only ever references the **PVC**, never the PV.

```
Pod ──volumes.persistentVolumeClaim──► PVC ──bound──► PV ──► actual disk (cloud, NFS, local…)
                                        │
                                        └─ storageClassName ─► StorageClass ─► CSI provisioner (creates PVs)
```

## 1. Volumes

A volume's lifetime is tied to the **pod** (ephemeral) or independent of it (persistent).

| Type | Lifetime | Use |
|---|---|---|
| `emptyDir` | Pod | Scratch space, sharing files between containers. `medium: Memory` = tmpfs |
| `configMap`, `secret`, `downwardAPI`, `projected` | Pod | Configuration as files (module 04) |
| `hostPath` | Node | Node files (logs, sockets). **Avoid for apps** — ties the pod to a node; a security risk |
| `persistentVolumeClaim` | Independent | Durable application data |
| Generic ephemeral volume (`ephemeral:`) | Pod | A PVC created and deleted with the pod — scratch space from a StorageClass |

```yaml
volumes:
- name: cache
  emptyDir:
    sizeLimit: 500Mi
- name: node-logs
  hostPath:
    path: /var/log
    type: Directory        # DirectoryOrCreate | File | FileOrCreate | Socket ...
- name: data
  persistentVolumeClaim:
    claimName: app-data
```

## 2. PersistentVolumes

```yaml
apiVersion: v1
kind: PersistentVolume
metadata:
  name: pv-data
spec:
  capacity:
    storage: 10Gi
  accessModes:
  - ReadWriteOnce
  persistentVolumeReclaimPolicy: Retain
  storageClassName: manual            # PVC must ask for the same class
  volumeMode: Filesystem              # or Block
  hostPath:                           # lab-only backend; real clusters use CSI, NFS, etc.
    path: /mnt/data
```

### Access modes

| Mode | Short | Meaning |
|---|---|---|
| ReadWriteOnce | RWO | Read-write by pods on **one node** |
| ReadOnlyMany | ROX | Read-only by many nodes |
| ReadWriteMany | RWX | Read-write by many nodes (NFS, CephFS, some cloud file stores) |
| ReadWriteOncePod | RWOP | Read-write by **one pod** in the whole cluster |

Access modes describe **capability and request** — the backend must support it.

### Reclaim policies — what happens when the PVC is deleted

| Policy | PV afterwards | Data |
|---|---|---|
| `Retain` | `Released` — **not** reusable until an admin cleans it up | Kept |
| `Delete` | PV and backing storage deleted | Gone |
| `Recycle` | Deprecated — don't use | — |

Dynamically provisioned PVs inherit the StorageClass's `reclaimPolicy` (default `Delete`).

To reuse a `Released` PV: delete its `spec.claimRef` (`k patch pv pv-data --type=json -p='[{"op":"remove","path":"/spec/claimRef"}]'`) → it becomes `Available`.

### PV phases

`Available` → `Bound` → `Released` (claim deleted, Retain) → (`Failed` if reclamation failed).

## 3. PersistentVolumeClaims and binding

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: app-data
spec:
  accessModes:
  - ReadWriteOnce
  resources:
    requests:
      storage: 5Gi
  storageClassName: manual       # "" = only static PVs with no class; omitted = default class
```

A PVC binds to a PV when **all** of these match:

1. `storageClassName` is equal (including both empty)
2. The PV offers **all** requested access modes
3. PV capacity **≥** requested size (you get the whole PV — 5Gi claim on a 10Gi PV shows 10Gi)
4. Optional `selector` / `volumeName` match

Otherwise the PVC stays **`Pending`** — `k describe pvc` tells you why.

### The `storageClassName` subtlety

| In the PVC | Meaning |
|---|---|
| `storageClassName: fast` | Use class `fast` (bind to a `fast` PV or provision one) |
| `storageClassName: ""` | **No class** — bind only to PVs without a class; never provision |
| omitted | Use the cluster's **default** StorageClass (if one exists) |

Exam trap: a static PV with no `storageClassName` and a PVC that omits the field, in a
cluster with a default class → the PVC gets the default class and **doesn't bind** to
your PV. Set `storageClassName` explicitly on both.

## 4. StorageClasses and dynamic provisioning

```yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: fast
  annotations:
    storageclass.kubernetes.io/is-default-class: "true"   # make it the default
provisioner: rancher.io/local-path        # CSI driver name (`k get csidriver`) or an external provisioner
reclaimPolicy: Delete                     # or Retain
volumeBindingMode: WaitForFirstConsumer   # or Immediate
allowVolumeExpansion: true
parameters: {}                            # driver-specific (disk type, IOPS, fs type…)
```

**`volumeBindingMode`:**

- `Immediate` — provision as soon as the PVC is created (may pick a zone the pod can't run in).
- `WaitForFirstConsumer` — provision once a pod using the PVC is **scheduled**, so storage lands where the pod is. A PVC is `Pending` until then — **that's normal**, not a bug.

```bash
k get sc                                   # (default) marker
k patch sc standard -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
```

kind ships the `local-path` provisioner as class `standard` (default). It's an external
provisioner, **not** a CSI driver — so `k get csidriver` is empty on kind. On cloud
clusters the provisioner is usually a CSI driver such as `ebs.csi.aws.com`.

## 5. StatefulSet storage and expansion

```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: db
spec:
  serviceName: db                 # headless Service providing stable DNS
  replicas: 3
  selector:
    matchLabels: {app: db}
  template:
    metadata:
      labels: {app: db}
    spec:
      containers:
      - name: db
        image: busybox:1.36
        command: [sleep, "3600"]
        volumeMounts:
        - {name: data, mountPath: /data}
  volumeClaimTemplates:           # one PVC per pod: data-db-0, data-db-1, data-db-2
  - metadata:
      name: data
    spec:
      accessModes: [ReadWriteOnce]
      resources:
        requests:
          storage: 1Gi
```

PVCs from `volumeClaimTemplates` **survive** scaling down and StatefulSet deletion by
default — pod `db-1` gets `data-db-1` back when it returns.

**Expanding a PVC** (class must have `allowVolumeExpansion: true`):

```bash
k patch pvc app-data -p '{"spec":{"resources":{"requests":{"storage":"10Gi"}}}}'
```

Shrinking is never allowed.

---

## Commands you must know

```bash
k get pv,pvc,sc            # PV has no namespace; PVC does
k describe pvc <c>         # why Pending?
k get pv <p> -o jsonpath='{.spec.claimRef.name}'
k patch pv <p> -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
k exec <pod> -- df -h /data
```

## Exam tips

- There's no `kubectl create pv/pvc`. Copy from the docs page "Configure a Pod to Use a PersistentVolume for Storage" — it has PV, PVC and Pod in one place.
- After creating a PVC, **check it's `Bound`** (or `Pending` with WaitForFirstConsumer *until a pod uses it*).
- Changing a PV's reclaim policy is allowed on a live PV — a common quick task.
- Use the **exact** capacity units the task gives (`Gi` vs `G`).

## Common pitfalls

- Mismatched `storageClassName` between PV and PVC (or the default class sneaking in).
- PVC asks for `ReadWriteMany`, PV offers only `ReadWriteOnce` → never binds.
- Deleting a PVC in use: it enters `Terminating` and waits until no pod uses it (`kubernetes.io/pvc-protection` finalizer).
- `hostPath` PV data appears "lost" — the pod moved to another node.

## Check yourself

1. A 2Gi PVC binds to a 10Gi PV. What capacity does `k get pvc` show?
2. PVC `Pending` with event `waiting for first consumer`. Problem?
3. Reclaim `Retain`, PVC deleted. Can a new PVC bind to that PV?
4. PVC omits `storageClassName` in a cluster with a default class. What happens?
5. Which volume type shares files between two containers in a pod, and disappears with the pod?

<details><summary>Answers</summary>

1. 10Gi — binding is to the whole PV.
2. No — `WaitForFirstConsumer`; create a pod that uses it.
3. Not until its `claimRef` is removed (it's `Released`).
4. The admission controller sets the default class; the PVC binds/provisions through it.
5. `emptyDir`.
</details>

## Docs to bookmark

- Concepts → Storage → Volumes · Persistent Volumes · Storage Classes · Ephemeral Volumes
- Tasks → Configure Pods and Containers → Configure a Pod to Use a PersistentVolume for Storage
- Tasks → Administer a Cluster → Change the default StorageClass · Change the Reclaim Policy of a PersistentVolume

→ **Now do the [labs](labs.md).**
