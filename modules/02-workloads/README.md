# 02 · Workloads — Pods, Controllers, Rollouts

> **Exam relevance**
> CKA — *Workloads & Scheduling* (15%): rolling updates and rollbacks, autoscaling, self-healing.
> CKAD — *Application Design & Build* (20%) and *Application Deployment* (20%): workload choice, multi-container patterns, rollouts, blue/green, canary.

## What you'll learn

1. Pods: lifecycle, restart policy, phases
2. Multi-container patterns: init, native sidecar, ambassador, adapter
3. ReplicaSets and Deployments — self-healing
4. Rolling updates and rollbacks
5. DaemonSets, StatefulSets, Jobs, CronJobs — choosing the right workload
6. Horizontal Pod Autoscaling
7. Deployment strategies: recreate, blue/green, canary

---

## 1. Pods

### Mental model

A pod is **one or more containers that share a network namespace (one IP, one
`localhost`) and can share volumes**, scheduled together onto one node. Pods are
disposable: they're never "fixed", only replaced.

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web
  labels: {app: web}
spec:
  restartPolicy: Always          # Always (default) | OnFailure | Never
  containers:
  - name: web
    image: nginx:1.27
    ports:
    - containerPort: 80          # informational, but good practice (and named ports)
    command: ["nginx"]           # overrides the image ENTRYPOINT
    args: ["-g", "daemon off;"]  # overrides the image CMD
```

**`command` vs `args`** — the most-confused pair in CKAD:

| Dockerfile | Pod spec | |
|---|---|---|
| `ENTRYPOINT` | `command` | the executable |
| `CMD` | `args` | its default arguments |

`k run x --image=busybox -- sleep 3600` sets **args**.
`k run x --image=busybox --command -- sleep 3600` sets **command**.

### Phases and container states

| Pod phase | Meaning |
|---|---|
| `Pending` | Accepted, but not all containers are running (not scheduled, pulling image, waiting for volumes) |
| `Running` | Bound to a node, at least one container running |
| `Succeeded` | All containers exited 0 and won't restart |
| `Failed` | All containers terminated, at least one failed |
| `Unknown` | Node unreachable |

`CrashLoopBackOff`, `ImagePullBackOff`, `CreateContainerConfigError` are **container
waiting reasons** shown in the STATUS column, not phases. Module 11 maps each to a fix.

## 2. Multi-container patterns

| Pattern | What it does | Example |
|---|---|---|
| **Init container** | Runs to completion **before** app containers start, in order | Wait for DB, render config, fix permissions |
| **Sidecar** | Runs **alongside** the app for the pod's lifetime | Log shipper, proxy, file syncer |
| **Ambassador** | A sidecar that proxies outbound connections | Local proxy to a sharded DB |
| **Adapter** | A sidecar that transforms output | Convert app metrics to Prometheus format |

### Init containers

```yaml
spec:
  initContainers:
  - name: wait-for-db
    image: busybox:1.36
    command: ['sh', '-c', 'until nslookup db; do echo waiting; sleep 2; done']
  containers:
  - name: app
    image: myapp:1.0
```

If an init container fails, the kubelet retries it (per `restartPolicy`). The pod
stays in `Init:0/1`, `Init:Error` or `Init:CrashLoopBackOff`.

### Native sidecar containers (stable since v1.33)

A sidecar is declared as an **init container with `restartPolicy: Always`**. It
starts before the app containers, keeps running alongside them, and — crucially
for Jobs — doesn't stop the pod from completing when the main container exits.

```yaml
spec:
  initContainers:
  - name: log-shipper
    image: busybox:1.36
    restartPolicy: Always              # ← this makes it a sidecar
    command: ['sh', '-c', 'tail -F /var/log/app/app.log']
    volumeMounts:
    - {name: logs, mountPath: /var/log/app}
  containers:
  - name: app
    image: busybox:1.36
    command: ['sh', '-c', 'while true; do date >> /var/log/app/app.log; sleep 5; done']
    volumeMounts:
    - {name: logs, mountPath: /var/log/app}
  volumes:
  - name: logs
    emptyDir: {}
```

The "classic" sidecar — a second entry under `containers:` — still works and you'll
still see it in tasks. **Do what the task asks**: if it says "add a sidecar
container" without more detail, either form normally satisfies the grader; if it
says "native sidecar" or "init container that keeps running", use the form above.

## 3. ReplicaSets and Deployments — self-healing

```
Deployment ──manages──► ReplicaSet (one per template version) ──manages──► Pods
```

- **ReplicaSet**: keeps N pods matching a selector alive. You rarely create one directly.
- **Deployment**: manages ReplicaSets to give you **rollouts, rollback, and history**.

Robust, self-healing deployments combine:

- `replicas > 1` and pod anti-affinity or topology spread (module 03)
- **readiness probes** so traffic only goes to ready pods; **liveness probes** so hung containers restart (module 08)
- **resource requests** so the scheduler places pods sensibly (module 03)
- a **PodDisruptionBudget** so voluntary disruptions (drain) keep enough pods up

```bash
k create pdb web --selector=app=web --min-available=2
```

## 4. Rolling updates and rollbacks

```yaml
spec:
  replicas: 4
  revisionHistoryLimit: 10
  minReadySeconds: 5                 # a new pod must be Ready this long to count as available
  strategy:
    type: RollingUpdate              # default; or Recreate
    rollingUpdate:
      maxSurge: 1                    # up to 4+1 pods during the rollout
      maxUnavailable: 0              # never fewer than 4 available
```

A rollout is triggered **only by changes to `spec.template`** (image, env, labels in
template…). Scaling does not create a revision.

```bash
k set image deploy/web web=nginx:1.27          # container-name=image
k annotate deploy/web kubernetes.io/change-cause="upgrade to 1.27"   # shows in history
k rollout status deploy/web
k rollout history deploy/web
k rollout history deploy/web --revision=2       # what was in revision 2?
k rollout undo deploy/web                       # back to previous
k rollout undo deploy/web --to-revision=1
k rollout pause deploy/web                       # batch several edits...
k rollout resume deploy/web                      # ...into one rollout
k rollout restart deploy/web                     # new pods, same spec (e.g. reload config)
```

**Recreate** kills all old pods before starting new ones — downtime, but no two
versions run at once (needed when versions can't coexist, e.g. schema changes).

## 5. Choosing the right workload

| Kind | Use when | Key fields |
|---|---|---|
| **Deployment** | Stateless, interchangeable replicas | `replicas`, `strategy` |
| **StatefulSet** | Stable identity: `name-0`, `name-1`, stable DNS, per-pod storage, ordered start/stop | `serviceName` (headless Service), `volumeClaimTemplates` |
| **DaemonSet** | One pod per (matching) node — agents, log collectors, CNI | no `replicas`; use tolerations to include control-plane nodes |
| **Job** | Run to completion | `completions`, `parallelism`, `backoffLimit`, `activeDeadlineSeconds`, `ttlSecondsAfterFinished` |
| **CronJob** | Jobs on a schedule | `schedule`, `concurrencyPolicy`, `successfulJobsHistoryLimit`, `failedJobsHistoryLimit`, `startingDeadlineSeconds`, `suspend` |

### Job

```yaml
apiVersion: batch/v1
kind: Job
metadata:
  name: pi
spec:
  completions: 5          # need 5 successful pods in total
  parallelism: 2          # at most 2 at a time
  backoffLimit: 4         # retries before the Job is marked Failed
  activeDeadlineSeconds: 120
  ttlSecondsAfterFinished: 300
  template:
    spec:
      restartPolicy: Never          # Job pods must be Never or OnFailure
      containers:
      - name: pi
        image: perl:5.40
        command: ["perl", "-Mbignum=bpi", "-wle", "print bpi(200)"]
```

### CronJob

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: report
spec:
  schedule: "0 2 * * *"              # min hour day-of-month month day-of-week
  concurrencyPolicy: Forbid          # Allow | Forbid | Replace
  successfulJobsHistoryLimit: 3
  failedJobsHistoryLimit: 1
  jobTemplate:
    spec:
      template:
        spec:
          restartPolicy: OnFailure
          containers:
          - name: report
            image: busybox:1.36
            command: ["sh", "-c", "date; echo report done"]
```

Test a CronJob immediately: `k create job report-test --from=cronjob/report`.

### DaemonSet — there's no generator

```bash
k create deploy agent --image=busybox:1.36 $do -- sleep infinity > ds.yaml
# edit: kind: DaemonSet; delete replicas, strategy, status
```

To also run on control-plane nodes, add the toleration:

```yaml
tolerations:
- key: node-role.kubernetes.io/control-plane
  operator: Exists
  effect: NoSchedule
```

## 6. Horizontal Pod Autoscaling

The HPA controller periodically reads metrics (from **metrics-server**) and adjusts
`replicas` so that average utilisation meets the target:

```
desiredReplicas = ceil(currentReplicas × currentMetric / targetMetric)
```

Utilisation is measured **relative to the container's resource request** — no
requests, no CPU-percentage autoscaling.

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: web
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: web
  minReplicas: 2
  maxReplicas: 10
  metrics:
  - type: Resource
    resource:
      name: cpu
      target:
        type: Utilization
        averageUtilization: 70
  behavior:                          # optional: slow down scale-in
    scaleDown:
      stabilizationWindowSeconds: 300
```

```bash
k autoscale deploy web --min=2 --max=10 --cpu-percent=70   # check `k autoscale -h` for your version's flag
k get hpa -w                      # TARGETS shows <unknown> until metrics arrive
```

Vertical scaling of a running pod: recent versions support **in-place resize** of
container CPU/memory through the pod's `resize` subresource. Know it exists; the
HPA is the exam staple.

## 7. Deployment strategies with plain Kubernetes

### Blue/green — switch all traffic at once

Two Deployments, one Service. The Service selector decides who gets traffic.

```
            Service web (selector: app=web, version=blue)
                 │
      ┌──────────┴──────────┐
 Deployment web-blue    Deployment web-green
 labels: app=web,         labels: app=web,
         version=blue             version=green
```

```bash
# green is deployed and tested (e.g. via its own temporary Service) — then switch:
k patch svc web -p '{"spec":{"selector":{"app":"web","version":"green"}}}'
# rollback = patch back to blue. Delete blue once you're confident.
```

### Canary — send a fraction of traffic to the new version

One Service selecting **only the shared label**; traffic splits roughly by **pod count**.

```
Service web (selector: app=web)
   ├── Deployment web-stable  (app=web, track=stable)  replicas: 4  → ~80%
   └── Deployment web-canary  (app=web, track=canary)  replicas: 1  → ~20%
```

Promote by scaling the canary up and the stable down (or updating stable's image).
For precise percentages independent of replica count, use Gateway API
`HTTPRoute` **backend weights** (module 06 §5) or an ingress controller's canary
feature.

---

## Commands you must know

```bash
k run / k create deploy|job|cronjob ... $do
k set image deploy/<d> <container>=<image>
k scale deploy/<d> --replicas=N
k rollout status|history|undo|pause|resume|restart deploy/<d>
k create job <name> --from=cronjob/<cj>
k autoscale deploy/<d> --min --max --cpu-percent
k create pdb <name> --selector=... --min-available=N
```

## Exam tips

- Container name ≠ deployment name? `k set image` needs the **container** name: `k get deploy web -o jsonpath='{.spec.template.spec.containers[*].name}'`.
- "Record the change cause" — use the `kubernetes.io/change-cause` annotation (the old `--record` flag is deprecated).
- Need a pod that just stays alive for testing? `busybox:1.36` with `sleep 3600`, or `--command -- sleep infinity`.
- For a Job that must "complete successfully N times", set `completions`; for "run N at once", set `parallelism`.
- CronJob schedule fields are checked literally — copy the string from the task.

## Common pitfalls

- `restartPolicy: Always` in a Job template → rejected. Use `Never` or `OnFailure`.
- Editing a pod's image via `k edit po` works, but most other spec fields are immutable → use `replace --force`.
- Changing a Deployment's `selector` — immutable. Delete and recreate.
- HPA showing `<unknown>`: no metrics-server, or the target pods have no CPU request.
- Blue/green: forgetting the extra label on the **pod template**, so both versions match the selector.

## Check yourself

1. Your pod's container exits with code 0 after 5 s and keeps restarting. Why, and how would you make it a one-off task instead?
2. What's the difference between `maxSurge: 0, maxUnavailable: 1` and `maxSurge: 1, maxUnavailable: 0`?
3. A Job's pod has a native sidecar. The main container finishes. Does the Job complete?
4. Your HPA targets 50% CPU; 4 pods average 100%. What replica count will it aim for?
5. How would you send ~10% of traffic to a new version using only Deployments and a Service?

<details><summary>Answers</summary>

1. Pods default to `restartPolicy: Always`, so a container that exits is restarted (eventually CrashLoopBackOff). Use a Job (or `restartPolicy: Never` for a bare pod).
2. The first replaces in place (capacity dips by one, no extra pods); the second creates an extra pod first (needs spare capacity, never dips).
3. Yes — native sidecars don't block completion; the kubelet terminates them after the main containers finish.
4. ceil(4 × 100/50) = 8 (capped by `maxReplicas`).
5. Two Deployments sharing a label the Service selects; 9 stable replicas and 1 canary.
</details>

## Docs to bookmark

- Concepts → Workloads → Pods → Init Containers · Sidecar Containers
- Concepts → Workloads → Workload Management → Deployments · Jobs · CronJob · DaemonSet · StatefulSets
- Tasks → Run Applications → Horizontal Pod Autoscaling (and its walkthrough)

→ **Now do the [labs](labs.md).**
