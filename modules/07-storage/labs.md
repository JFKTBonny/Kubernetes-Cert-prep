# 07 · Storage — Labs

Setup: `k create ns lab07 && k config set-context --current --namespace=lab07`

---

## Lab 7.1 — Static PV, PVC, Pod ⏱ 8 min · ★★

1. PV `pv-log`: 1Gi, `ReadWriteOnce`, reclaim `Retain`, class `manual`, hostPath `/tmp/pv-log`.
2. PVC `pvc-log` requesting 500Mi from class `manual`. Confirm it binds to `pv-log`. What capacity does it show?
3. Pod `writer` (`busybox:1.36`) mounts it at `/log` and appends the date to `/log/out.txt` every 5 s.

<details><summary>Solution</summary>

```yaml
apiVersion: v1
kind: PersistentVolume
metadata:
  name: pv-log
spec:
  capacity: {storage: 1Gi}
  accessModes: [ReadWriteOnce]
  persistentVolumeReclaimPolicy: Retain
  storageClassName: manual
  hostPath: {path: /tmp/pv-log}
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: pvc-log
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: manual
  resources:
    requests: {storage: 500Mi}
---
apiVersion: v1
kind: Pod
metadata:
  name: writer
spec:
  containers:
  - name: w
    image: busybox:1.36
    command: ['sh', '-c', 'while true; do date >> /log/out.txt; sleep 5; done']
    volumeMounts:
    - {name: log, mountPath: /log}
  volumes:
  - name: log
    persistentVolumeClaim: {claimName: pvc-log}
```

```bash
k get pv,pvc            # Bound, CAPACITY 1Gi
k exec writer -- tail -2 /log/out.txt
```
</details>

## Lab 7.2 — Reclaim policy in action ⏱ 8 min · ★★

1. Delete `writer` and `pvc-log`. What's the PV's status?
2. Create PVC `pvc-log2` identical to `pvc-log`. Does it bind? Why not?
3. Make `pv-log` available again and confirm `pvc-log2` binds.
4. Change `pv-log`'s reclaim policy to `Delete`.

<details><summary>Solution</summary>

```bash
k delete po writer && k delete pvc pvc-log
k get pv pv-log                      # Released
# create pvc-log2 → Pending (Released PVs still carry the old claimRef)
k patch pv pv-log --type=json -p='[{"op":"remove","path":"/spec/claimRef"}]'
k get pv,pvc                         # Available → Bound to pvc-log2
k patch pv pv-log -p '{"spec":{"persistentVolumeReclaimPolicy":"Delete"}}'
```
</details>

## Lab 7.3 — Why is my PVC Pending? ⏱ 8 min · ★★

Apply each PVC (against `pv-debug` below) and explain why it does or doesn't bind:

```yaml
apiVersion: v1
kind: PersistentVolume
metadata:
  name: pv-debug
spec:
  capacity: {storage: 2Gi}
  accessModes: [ReadWriteOnce]
  storageClassName: slow
  hostPath: {path: /tmp/pv-debug}
```

| PVC | accessModes | size | storageClassName |
|---|---|---|---|
| a | RWX | 1Gi | slow |
| b | RWO | 5Gi | slow |
| c | RWO | 1Gi | *(omitted)* |
| d | RWO | 1Gi | slow |

<details><summary>Solution</summary>

- **a** — Pending: PV doesn't offer `ReadWriteMany`.
- **b** — Pending: PV is smaller than requested.
- **c** — Gets the cluster's **default** class (e.g. `standard`) → provisions a new volume (or waits for a consumer) instead of binding to `pv-debug`.
- **d** — Binds.

Apply them one at a time (or delete `d` first) — only one PVC can bind to `pv-debug`.
</details>

## Lab 7.4 — Dynamic provisioning ⏱ 8 min · ★★

1. Create StorageClass `local-wait` using the same provisioner as your default class, with `WaitForFirstConsumer`, reclaim `Delete`, and volume expansion allowed.
2. PVC `dyn` (1Gi, RWO) from `local-wait`. Observe its status.
3. Create a pod using it. Observe the PVC and the new PV.
4. Delete the pod and PVC. What happens to the PV?

<details><summary>Solution</summary>

```bash
k get sc        # note the PROVISIONER of the default class (kind: rancher.io/local-path)
```

```yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: local-wait
provisioner: rancher.io/local-path
reclaimPolicy: Delete
volumeBindingMode: WaitForFirstConsumer
allowVolumeExpansion: true
```

```bash
# PVC dyn → Pending ("waiting for first consumer to be created before binding")
# Pod → PVC Bound, a pvc-<uid> PV appears
k delete po <pod> && k delete pvc dyn
k get pv        # the dynamic PV is gone (Delete)
```

Note: whether expansion actually works depends on the driver; `local-path` doesn't resize. The StorageClass field is what's graded.
</details>

## Lab 7.5 — Change the default StorageClass ⏱ 4 min · ★★ (CKA)

Make `local-wait` the default class and ensure there's **exactly one** default.

<details><summary>Solution</summary>

```bash
k patch sc standard   -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
k patch sc local-wait -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
k get sc        # (default) only on local-wait
```
</details>

## Lab 7.6 — StatefulSet with per-pod storage ⏱ 10 min · ★★★

1. Headless Service `kv` and StatefulSet `kv` (3 replicas, `busybox:1.36`, sleeping) with a 100Mi `volumeClaimTemplate` named `data` at `/data`.
2. Write each pod's hostname into `/data/id`.
3. Delete pod `kv-1`. When it returns, is `/data/id` still there?
4. Scale to 1, then back to 3. What happened to the PVCs?

<details><summary>Solution</summary>

```yaml
apiVersion: v1
kind: Service
metadata: {name: kv}
spec:
  clusterIP: None
  selector: {app: kv}
  ports: [{port: 80}]
---
apiVersion: apps/v1
kind: StatefulSet
metadata: {name: kv}
spec:
  serviceName: kv
  replicas: 3
  selector:
    matchLabels: {app: kv}
  template:
    metadata:
      labels: {app: kv}
    spec:
      containers:
      - name: kv
        image: busybox:1.36
        command: [sleep, "3600"]
        volumeMounts: [{name: data, mountPath: /data}]
  volumeClaimTemplates:
  - metadata: {name: data}
    spec:
      accessModes: [ReadWriteOnce]
      resources:
        requests: {storage: 100Mi}
```

```bash
for i in 0 1 2; do k exec kv-$i -- sh -c 'hostname > /data/id'; done
k delete po kv-1
k wait --for=condition=Ready po/kv-1 --timeout=60s   # if "not found", the controller hasn't recreated it yet — rerun
k exec kv-1 -- cat /data/id           # kv-1 — same PVC re-attached
k scale sts kv --replicas=1; k get pvc  # data-kv-1, data-kv-2 still exist
k scale sts kv --replicas=3             # pods reattach to their old PVCs
```
</details>

## Lab 7.7 — Ephemeral volumes ⏱ 5 min · ★★

Pod `scratch` with two containers sharing a **memory-backed** `emptyDir` of max 64Mi at `/scratch`:
one writes a file, the other reads it.

<details><summary>Solution</summary>

```yaml
apiVersion: v1
kind: Pod
metadata: {name: scratch}
spec:
  containers:
  - name: writer
    image: busybox:1.36
    command: ['sh', '-c', 'echo hello > /scratch/msg; sleep 3600']
    volumeMounts: [{name: s, mountPath: /scratch}]
  - name: reader
    image: busybox:1.36
    command: ['sh', '-c', 'sleep 5; cat /scratch/msg; sleep 3600']
    volumeMounts: [{name: s, mountPath: /scratch}]
  volumes:
  - name: s
    emptyDir: {medium: Memory, sizeLimit: 64Mi}
```

`k logs scratch -c reader` → hello. `k exec scratch -c reader -- df -h /scratch` → tmpfs.
</details>

---

Cleanup: `k delete ns lab07; k delete pv pv-log pv-debug; k delete sc local-wait` (restore the original default class first).
