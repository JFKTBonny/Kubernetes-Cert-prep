# 03 · Scheduling & Resources

> **Exam relevance**
> CKA — *Workloads & Scheduling* (15%): Pod admission and scheduling (limits, node affinity…); also static pods and drain for *Cluster Architecture* and *Troubleshooting*.
> CKAD — *Application Environment, Configuration & Security* (25%): requests, limits, quotas, resource requirements.

## What you'll learn

1. Requests, limits, and QoS classes
2. LimitRange and ResourceQuota
3. nodeSelector and node/pod affinity
4. Taints and tolerations
5. Topology spread, priority, `nodeName`, static pods
6. Cordon, drain, and PodDisruptionBudgets

---

## 1. Requests, limits, and QoS

### Mental model: a restaurant booking

- **Request** = the table you **reserve**. The scheduler only seats you at a node with that much *unreserved* capacity. It's a guarantee.
- **Limit** = the most you're **allowed to consume**. Exceed CPU → you're **throttled**. Exceed memory → you're **OOM-killed** (`OOMKilled`, exit code 137).

```yaml
resources:
  requests:
    cpu: 250m          # 0.25 core (1000m = 1 CPU)
    memory: 128Mi      # Mi = mebibytes (2^20); M = megabytes (10^6)
  limits:
    cpu: 500m
    memory: 256Mi
```

```bash
k set resources deploy web --requests=cpu=250m,memory=128Mi --limits=cpu=500m,memory=256Mi
k run x --image=nginx $do > x.yaml   # then add resources manually
```

### QoS classes — who gets evicted first under node pressure

| Class | Rule | Eviction order |
|---|---|---|
| **Guaranteed** | *Every* container has CPU **and** memory requests **=** limits | Last |
| **Burstable** | At least one request or limit set, but not Guaranteed | Middle |
| **BestEffort** | No requests or limits anywhere | First |

`k get po x -o jsonpath='{.status.qosClass}'`

If you set only a **limit**, Kubernetes sets the request equal to it.

## 2. LimitRange and ResourceQuota — namespace guardrails

| | LimitRange | ResourceQuota |
|---|---|---|
| Scope | **Per pod/container** in a namespace | **Total** across the namespace |
| Does | Sets defaults; enforces min/max per container | Caps sums (CPU, memory, object counts) |
| Enforced | At admission | At admission |

```yaml
apiVersion: v1
kind: LimitRange
metadata:
  name: defaults
  namespace: team-a
spec:
  limits:
  - type: Container
    default:            # default *limit* if none given
      cpu: 500m
      memory: 256Mi
    defaultRequest:     # default *request* if none given
      cpu: 100m
      memory: 64Mi
    max:
      memory: 1Gi
---
apiVersion: v1
kind: ResourceQuota
metadata:
  name: team-a-quota
  namespace: team-a
spec:
  hard:
    pods: "10"
    requests.cpu: "4"
    requests.memory: 8Gi
    limits.cpu: "8"
    limits.memory: 16Gi
    persistentvolumeclaims: "5"
    count/deployments.apps: "5"
```

```bash
k create quota team-a-quota --hard=pods=10,requests.cpu=4,requests.memory=8Gi -n team-a
k describe quota -n team-a          # Used vs Hard
```

**Key behaviour:** once a quota covers `requests.cpu` (or memory), **every new pod must
specify that request** (or get it from a LimitRange default) — otherwise it's rejected.
For a Deployment, the rejection shows on the **ReplicaSet's events**, not the Deployment:
`k describe rs <name>` → `exceeded quota` / `must specify requests.cpu`.

## 3. nodeSelector and affinity

### nodeSelector — the simple version

```bash
k label node worker1 disktype=ssd
```
```yaml
spec:
  nodeSelector:
    disktype: ssd
```

### Node affinity — the expressive version

```yaml
spec:
  affinity:
    nodeAffinity:
      requiredDuringSchedulingIgnoredDuringExecution:     # hard rule
        nodeSelectorTerms:
        - matchExpressions:
          - key: disktype
            operator: In                  # In, NotIn, Exists, DoesNotExist, Gt, Lt
            values: [ssd, nvme]
      preferredDuringSchedulingIgnoredDuringExecution:    # soft rule
      - weight: 80
        preference:
          matchExpressions:
          - key: zone
            operator: In
            values: [eu-south-1a]
```

Logic: multiple `nodeSelectorTerms` are **OR**ed; multiple `matchExpressions` inside
one term are **AND**ed. "IgnoredDuringExecution" means already-running pods aren't
evicted if labels change later.

### Pod affinity and anti-affinity — place relative to other pods

```yaml
spec:
  affinity:
    podAntiAffinity:
      requiredDuringSchedulingIgnoredDuringExecution:
      - labelSelector:
          matchLabels: {app: web}
        topologyKey: kubernetes.io/hostname   # "no two app=web pods on the same node"
    podAffinity:
      preferredDuringSchedulingIgnoredDuringExecution:
      - weight: 100
        podAffinityTerm:
          labelSelector:
            matchLabels: {app: cache}
          topologyKey: kubernetes.io/hostname # "try to sit next to the cache"
```

`topologyKey` defines "same place": `kubernetes.io/hostname` = same node;
`topology.kubernetes.io/zone` = same zone.

## 4. Taints and tolerations

### Mental model

- **Taint** (on a node) = "keep out, unless you have a pass".
- **Toleration** (on a pod) = the pass. It **allows** scheduling there; it does **not
  attract** the pod. To *force* pods onto a node, combine a toleration with node affinity.

```bash
k taint node worker2 dedicated=gpu:NoSchedule
k taint node worker2 dedicated=gpu:NoSchedule-     # remove (trailing dash)
k describe node worker2 | grep -i taint
```

| Effect | New pods without toleration | Running pods without toleration |
|---|---|---|
| `NoSchedule` | Not scheduled | Stay |
| `PreferNoSchedule` | Avoided if possible | Stay |
| `NoExecute` | Not scheduled | **Evicted** (after `tolerationSeconds` if set) |

```yaml
spec:
  tolerations:
  - key: dedicated
    operator: Equal        # or Exists (then omit value)
    value: gpu
    effect: NoSchedule
```

Control-plane nodes in kubeadm clusters carry `node-role.kubernetes.io/control-plane:NoSchedule`.

## 5. Other placement tools

### Topology spread constraints — even distribution

```yaml
spec:
  topologySpreadConstraints:
  - maxSkew: 1
    topologyKey: kubernetes.io/hostname
    whenUnsatisfiable: DoNotSchedule     # or ScheduleAnyway
    labelSelector:
      matchLabels: {app: web}
```

### PriorityClass — who wins when the cluster is full

```bash
k create priorityclass critical --value=100000 --description="business critical"
```
```yaml
spec:
  priorityClassName: critical
```

Higher-priority pending pods can **preempt** (evict) lower-priority pods.

### `nodeName` — bypass the scheduler

Setting `spec.nodeName` directly binds the pod; the scheduler never sees it. Useful
when the scheduler is broken (CKA troubleshooting) — but taints `NoSchedule` are not
checked, and resource fit is checked only by the kubelet.

### Static pods

- The kubelet runs every manifest in its `staticPodPath` (kubeadm default:
  `/etc/kubernetes/manifests`). Find the path: `grep staticPodPath /var/lib/kubelet/config.yaml`.
- The API server shows a read-only **mirror pod** named `<name>-<nodename>`.
  `k delete` on it does nothing lasting — delete or move the **file**.
- Exam task pattern: "create a static pod on node X" →
  `ssh X`, `k run ... $do > /etc/kubernetes/manifests/x.yaml` (generate it on a machine
  with kubectl and copy it over if the node has no kubectl).

### Which scheduler?

`spec.schedulerName` selects a custom scheduler. If it doesn't exist, the pod stays
`Pending` forever with no events from the default scheduler.

## 6. Cordon, drain, PDBs

```bash
k cordon node1         # mark unschedulable (existing pods stay)
k drain node1 --ignore-daemonsets --delete-emptydir-data   # cordon + evict pods
k uncordon node1       # schedulable again
```

- `drain` refuses to evict **bare pods** (no controller) unless `--force` — they'd be lost.
- `drain` respects **PodDisruptionBudgets**: if evicting would breach `minAvailable`,
  it waits and retries.

---

## Commands you must know

```bash
k set resources deploy/<d> --requests=... --limits=...
k create quota ... --hard=...
k label node <n> key=value ; k label node <n> key-
k taint node <n> key=value:Effect ; k taint node <n> key=value:Effect-
k cordon|uncordon|drain <n>
k create priorityclass <name> --value=N
k get po -o wide                                 # where did it land?
k describe po <p> | grep -A5 Events              # why Pending?
```

## Exam tips

- `Pending` + event `0/3 nodes are available: 1 node(s) had untolerated taint ..., 2 Insufficient cpu` — the scheduler tells you exactly which filter failed for how many nodes. Read it.
- Need a pod on a specific node quickly? `nodeSelector: {kubernetes.io/hostname: node1}` — every node already has that label.
- Quota tasks: always `k describe quota` afterwards to confirm the Used column.

## Common pitfalls

- `500m` memory → that's 0.5 **bytes**. Memory uses `Mi`/`Gi`.
- `1G` vs `1Gi` — both valid, not equal. Use exactly what the task says.
- Forgetting that a toleration doesn't attract. Taint + toleration alone won't put the pod on that node.
- Removing a taint without the exact `key=value:Effect-` (or `key:Effect-`) form.
- Deleting a static mirror pod and wondering why it's back.

## Check yourself

1. A container has `limits.memory: 256Mi` and no requests. What's its memory request? QoS class?
2. A namespace has a quota on `requests.cpu`. A Deployment's pods have no requests. What do you see, and where?
3. Node affinity with two `nodeSelectorTerms`: AND or OR?
4. Which taint effect evicts already-running pods?
5. How do you permanently remove a static pod?

<details><summary>Answers</summary>

1. The request defaults to the limit (256Mi). QoS is **Burstable** — Guaranteed needs both CPU and memory set (requests = limits) on every container.
2. The Deployment shows 0 ready; the ReplicaSet events say pods are forbidden: must specify `requests.cpu`. `k describe rs`.
3. OR (expressions inside a term are AND).
4. `NoExecute`.
5. Delete (or move) its manifest file from the kubelet's `staticPodPath` on that node.
</details>

## Docs to bookmark

- Concepts → Scheduling, Preemption and Eviction → Assigning Pods to Nodes · Taints and Tolerations · Pod Topology Spread
- Concepts → Policy → Limit Ranges · Resource Quotas
- Concepts → Configuration → Resource Management for Pods and Containers
- Tasks → Configure Pods and Containers → Create static Pods

→ **Now do the [labs](labs.md).**
