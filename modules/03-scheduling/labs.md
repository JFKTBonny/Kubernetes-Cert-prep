# 03 · Scheduling & Resources — Labs

Setup: `k create ns lab03 && k config set-context --current --namespace=lab03`
Use a cluster with ≥ 2 worker nodes (the kind config in `scripts/` has two).

---

## Lab 3.1 — QoS classes ⏱ 6 min · ★

Create three pods (`nginx:1.27`) named `gold`, `silver`, `bronze` that end up in the
Guaranteed, Burstable and BestEffort classes respectively. Print each name with its QoS class.

<details><summary>Solution</summary>

```bash
k run bronze --image=nginx:1.27
k run silver --image=nginx:1.27 $do > silver.yaml   # add requests: cpu 100m
k run gold   --image=nginx:1.27 $do > gold.yaml     # add requests = limits for cpu and memory
```

gold container resources:

```yaml
    resources:
      requests: {cpu: 200m, memory: 128Mi}
      limits:   {cpu: 200m, memory: 128Mi}
```

```bash
k apply -f silver.yaml -f gold.yaml
k get po -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass
```
</details>

## Lab 3.2 — Quota blocks a Deployment ⏱ 8 min · ★★

1. In namespace `lab03`, create ResourceQuota `q` limiting `pods=3`, `requests.cpu=500m`, `requests.memory=512Mi`.
2. Create Deployment `big` (`nginx:1.27`, 2 replicas) **without** resources. Why aren't pods created? Find the message.
3. Fix it by adding a LimitRange `lr` that defaults requests to `cpu=100m,memory=64Mi` — then restart the rollout.
4. Scale `big` to 5. How many pods run? Where's the error?

<details><summary>Solution</summary>

```bash
k create quota q --hard=pods=3,requests.cpu=500m,requests.memory=512Mi
k create deploy big --image=nginx:1.27 --replicas=2
k describe rs -l app=big | grep -i -A2 warn     # "must specify requests.cpu, requests.memory"
```

```yaml
apiVersion: v1
kind: LimitRange
metadata:
  name: lr
spec:
  limits:
  - type: Container
    defaultRequest: {cpu: 100m, memory: 64Mi}
```

```bash
k apply -f lr.yaml
k rollout restart deploy big          # or delete the RS; the controller retries anyway
k scale deploy big --replicas=5
k get po                              # 3 pods (pods=3 hard cap)
k describe rs -l app=big | tail -5    # "exceeded quota: q, requested: pods=1, used: pods=3, limited: pods=3"
k describe quota q
```
</details>

## Lab 3.3 — Node affinity ⏱ 6 min · ★★

1. Label one worker `disktype=ssd`.
2. Deployment `fast` (3 replicas, `nginx:1.27`) **must** run only on `disktype=ssd` nodes.
3. Deployment `prefer` (3 replicas) **prefers** `disktype=ssd` but can run anywhere.
4. Confirm placement with `-o wide`.

<details><summary>Solution</summary>

```bash
k label node <worker1> disktype=ssd
k create deploy fast --image=nginx:1.27 --replicas=3 $do > fast.yaml
```

Add to `fast`'s pod spec:

```yaml
      affinity:
        nodeAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            nodeSelectorTerms:
            - matchExpressions:
              - {key: disktype, operator: In, values: [ssd]}
```

`prefer`:

```yaml
      affinity:
        nodeAffinity:
          preferredDuringSchedulingIgnoredDuringExecution:
          - weight: 100
            preference:
              matchExpressions:
              - {key: disktype, operator: In, values: [ssd]}
```

```bash
k get po -o wide -l app=fast     # all on worker1
```
</details>

## Lab 3.4 — One per node with anti-affinity ⏱ 6 min · ★★

Deployment `spread` with **3** replicas such that no two pods share a node. With two
workers, what happens to the third pod? Read the scheduler's message.

<details><summary>Solution</summary>

```yaml
      affinity:
        podAntiAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
          - labelSelector:
              matchLabels: {app: spread}
            topologyKey: kubernetes.io/hostname
```

The third pod stays `Pending`:
`0/3 nodes are available: 1 node(s) had untolerated taint {node-role.kubernetes.io/control-plane: }, 2 node(s) didn't match pod anti-affinity rules.`
</details>

## Lab 3.5 — Taints and tolerations ⏱ 8 min · ★★

1. Taint worker2 with `team=ml:NoSchedule`.
2. Create Deployment `normal` (4 replicas). Where do the pods go?
3. Create pod `ml-job` that tolerates the taint **and** is forced onto worker2.
4. Change the taint effect to `NoExecute`. What happens to pods on worker2?
5. Remove the taint.

<details><summary>Solution</summary>

```bash
k taint node <worker2> team=ml:NoSchedule
k create deploy normal --image=nginx:1.27 --replicas=4
k get po -o wide           # none on worker2
```

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: ml-job
spec:
  nodeSelector:
    kubernetes.io/hostname: <worker2>
  tolerations:
  - {key: team, operator: Equal, value: ml, effect: NoSchedule}
  containers:
  - name: c
    image: busybox:1.36
    command: [sleep, "3600"]
```

```bash
k taint node <worker2> team=ml:NoSchedule-
k taint node <worker2> team=ml:NoExecute
k get po -o wide           # ml-job is evicted: it tolerates NoSchedule, not NoExecute
k taint node <worker2> team=ml:NoExecute-
```
</details>

## Lab 3.6 — Static pod ⏱ 6 min · ★★ (CKA — kubeadm lab, or `docker exec` into a kind node)

On a worker node, create static pod `static-web` (`nginx:1.27`). Confirm the mirror pod,
try deleting it with kubectl, then remove it properly.

<details><summary>Solution</summary>

```bash
k run static-web --image=nginx:1.27 $do > static-web.yaml
# copy to the node (scp, or paste via cat <<EOF) then on the node:
grep staticPodPath /var/lib/kubelet/config.yaml          # usually /etc/kubernetes/manifests
sudo cp static-web.yaml /etc/kubernetes/manifests/

# back on a kubectl machine
k get po -A | grep static-web       # static-web-<nodename>
k delete po static-web-<nodename>   # it comes straight back

# on the node
sudo rm /etc/kubernetes/manifests/static-web.yaml
```

kind: `docker exec -it <cluster>-worker bash` gets you a shell on a node.
</details>

## Lab 3.7 — Drain with a PDB ⏱ 8 min · ★★

1. Deployment `critical` (3 replicas) + PDB requiring `minAvailable: 3`.
2. Drain the node running one of its pods. What happens?
3. Change the PDB to `minAvailable: 2`, drain again, then uncordon.

<details><summary>Solution</summary>

```bash
k create deploy critical --image=nginx:1.27 --replicas=3
k create pdb critical --selector=app=critical --min-available=3
NODE=$(k get po -l app=critical -o jsonpath='{.items[0].spec.nodeName}')
k drain $NODE --ignore-daemonsets --delete-emptydir-data --timeout=30s
# "Cannot evict pod as it would violate the pod's disruption budget" — retries, then times out

k patch pdb critical -p '{"spec":{"minAvailable":2}}'
k drain $NODE --ignore-daemonsets --delete-emptydir-data
k get po -o wide -l app=critical
k uncordon $NODE
```
</details>

---

Cleanup: `k delete ns lab03`, remove labels/taints you added to nodes.
