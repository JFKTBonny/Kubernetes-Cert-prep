# 08 · Observability & Debugging

> **Exam relevance**
> CKA — *Troubleshooting* (30%): monitor resource usage; manage container output streams. Also self-healing (probes) in *Workloads*.
> CKAD — *Application Observability & Maintenance* (15%): API deprecations, probes, CLI monitoring, container logs, debugging.

## What you'll learn

1. Probes: liveness, readiness, startup
2. Events and `describe` — the "why" of failures
3. Logs
4. Resource monitoring with metrics-server
5. Debugging: exec, ephemeral containers, `kubectl debug`, port-forward
6. API deprecations and version migrations

---

## 1. Probes

### Mental model: three different questions

| Probe | Question | On failure |
|---|---|---|
| **startupProbe** | "Has the app finished starting?" | Keep waiting (up to `failureThreshold × periodSeconds`), then kill/restart. Other probes are **disabled until it succeeds**. |
| **livenessProbe** | "Is the app alive, or stuck?" | **Restart** the container |
| **readinessProbe** | "Can the app take traffic right now?" | **Remove the pod from Service endpoints** (no restart) |

Confusing liveness with readiness is the classic mistake: a liveness probe that checks
a database dependency will restart healthy pods every time the database blips.

```yaml
containers:
- name: app
  image: nginx:1.27
  ports:
  - {name: http, containerPort: 80}
  startupProbe:
    httpGet: {path: /, port: http}
    failureThreshold: 30           # 30 × 5s = up to 150s to start
    periodSeconds: 5
  livenessProbe:
    httpGet: {path: /, port: http}
    periodSeconds: 10
    failureThreshold: 3
    timeoutSeconds: 1
  readinessProbe:
    tcpSocket: {port: 80}
    initialDelaySeconds: 5
    periodSeconds: 5
```

| Mechanism | Success when |
|---|---|
| `httpGet` (path, port, httpHeaders, scheme) | HTTP 200–399 |
| `tcpSocket` (port) | TCP connection opens |
| `exec` (command) | Exit code 0 — e.g. `["cat", "/tmp/healthy"]` |
| `grpc` (port, service) | gRPC health check returns SERVING |

Timing fields: `initialDelaySeconds` (0), `periodSeconds` (10), `timeoutSeconds` (1),
`successThreshold` (1; must be 1 for liveness/startup), `failureThreshold` (3).

**Symptoms:**
- Failing liveness → `RESTARTS` climbs; events `Liveness probe failed ... will be restarted`.
- Failing readiness → `READY 0/1`, pod `Running`, Service has **no endpoints**.

## 2. Events and describe

```bash
k describe po <p>                                  # Events at the bottom — read them first
k get events --sort-by=.lastTimestamp              # namespace timeline
k get events -A --field-selector type=Warning
k get events --field-selector involvedObject.name=<p>
k events --for=pod/<p>                             # newer kubectl subcommand
```

Events expire (default 1 h). If there are none, the problem is older or elsewhere.

## 3. Logs

Container logs are whatever the process writes to **stdout/stderr**. The kubelet
stores them under `/var/log/pods/` on the node (with symlinks in `/var/log/containers/`).

```bash
k logs <pod>                          # single-container pod
k logs <pod> -c <container>           # multi-container: required
k logs <pod> --all-containers
k logs <pod> --previous               # the crashed instance — essential for CrashLoopBackOff
k logs <pod> -f --since=10m --tail=50 --timestamps
k logs deploy/web                     # picks one pod of the Deployment
k logs -l app=web --prefix            # all pods matching the label
```

If an app logs to a **file** instead, `k logs` shows nothing — add a sidecar that
streams the file to stdout (module 02, lab 2.3).

On a node when the API server is down (CKA):

```bash
crictl ps -a                          # all containers, including exited
crictl logs <container-id>
journalctl -u kubelet -f              # kubelet itself
ls /var/log/pods/
```

## 4. Resource monitoring

**metrics-server** scrapes the kubelets and serves `metrics.k8s.io` — the source for
`kubectl top` and the HPA. It keeps only current values (no history).

```bash
k top nodes
k top po -A --sort-by=memory
k top po --containers -n web
k top po -l app=web --no-headers | sort -k2 -nr | head -1     # busiest pod
```

`error: Metrics API not available` → metrics-server missing or not ready
(`k -n kube-system get deploy metrics-server`, `k get apiservice v1beta1.metrics.k8s.io`).

Also useful: `k describe node <n>` → **Allocated resources** (sum of requests and
limits vs allocatable) and **Conditions** (`MemoryPressure`, `DiskPressure`, `PIDPressure`, `Ready`).

## 5. Debugging toolkit

```bash
k exec -it <pod> [-c <container>] -- sh                 # shell, if the image has one
k exec <pod> -- env ; k exec <pod> -- cat /etc/resolv.conf
k port-forward svc/web 8080:80                           # reach a service from your machine
k port-forward pod/<p> 5432
k cp <pod>:/path/file ./file
```

### Ephemeral debug containers — for images without a shell

Distroless and scratch images have no `sh`. Attach a temporary container that shares
the target's process namespace:

```bash
k debug -it <pod> --image=busybox:1.36 --target=<container>   # ps shows the app's processes
k debug <pod> -it --copy-to=<pod>-dbg --image=busybox:1.36 --share-processes   # debug a copy
k debug <pod> -it --copy-to=<pod>-dbg --container=<c> -- sh   # copy with a changed command
```

### Node debugging

```bash
k debug node/<node> -it --image=busybox:1.36    # pod in the node's namespaces; host FS at /host
# chroot /host  → behave as if on the node (if the node image allows)
```

### A temporary client pod — your Swiss army knife

```bash
k run t --image=busybox:1.36 --rm -it --restart=Never -- sh
#   wget -qO- -T2 http://svc.ns:port    nslookup svc.ns    nc -zv -w2 host port
k run t --image=curlimages/curl:8.10.1 --rm -it --restart=Never -- curl -sv http://svc
```

## 6. API deprecations

Kubernetes APIs go through `v1alpha1 → v1beta1 → v1`. Deprecated versions are
eventually **removed**; manifests still using them fail with
`no matches for kind "X" in version "Y"`.

Policy summary: GA (`v1`) APIs are not removed within a major version; beta APIs are
removed after a deprecation period (at least 9 months or 3 releases).

```bash
k api-resources | grep -i <kind>        # current group/version for a kind
k api-versions | grep <group>           # versions served
k explain <kind> | head -5              # shows the preferred version
```

Historical removals worth recognising in old manifests:

| Old | Current |
|---|---|
| `extensions/v1beta1`, `networking.k8s.io/v1beta1` Ingress | `networking.k8s.io/v1` (and `pathType`, `service.name/port` backend) |
| `apps/v1beta1`, `apps/v1beta2`, `extensions/v1beta1` Deployment | `apps/v1` (`selector` required) |
| `batch/v1beta1` CronJob | `batch/v1` |
| `policy/v1beta1` PodDisruptionBudget | `policy/v1` |
| `autoscaling/v2beta2` HPA | `autoscaling/v2` |
| `policy/v1beta1` PodSecurityPolicy | removed (use Pod Security Admission) |

Converting: update `apiVersion`, then fix fields the new version requires — validate
with `k apply --dry-run=server -f file.yaml`. (The `kubectl convert` plugin can help
but isn't installed by default.)

Deprecation warnings appear in kubectl output: `Warning: <x> is deprecated in v1.N+, unavailable in v1.M+`.

---

## Commands you must know

```bash
k describe po <p>; k get events --sort-by=.lastTimestamp
k logs <p> [-c c] [--previous] [-f] [--tail] [--since] [-l sel --prefix]
k top no|po [--containers] [--sort-by=cpu|memory]
k exec -it <p> -- sh ; k debug ... ; k port-forward ...
k apply --dry-run=server -f x.yaml
k api-resources ; k api-versions ; k explain
```

## Exam tips

- `CrashLoopBackOff` → `k logs --previous` **first**. The current container may have no output yet.
- "Write the name of the pod using the most CPU to /opt/x" → `k top po --sort-by=cpu --no-headers | head -1 | awk '{print $1}' > /opt/x`. Check the namespace the task means (or `-A`).
- When a task says "the probe should check `/healthz` on port 8080 every 10 s", map each phrase to a field: path, port, `periodSeconds`.
- `--dry-run=server` validates against the real API (admission included) without creating anything.

## Common pitfalls

- Liveness probe with `initialDelaySeconds` too short (and no startup probe) for a slow app → endless restarts.
- Probe `port` pointing at the Service port instead of the **container** port.
- Using `k logs` on a multi-container pod without `-c` (kubectl picks the default container — maybe not the one you want).
- Treating `top` numbers as historical — they're a snapshot.

## Check yourself

1. Pod is `Running`, `READY 0/1`, Service has no endpoints, restarts 0. Which probe?
2. Restarts climbing every ~30 s, logs look normal. Which probe, and what to check?
3. How do you see the logs of the previous crashed container instance?
4. The image has no shell. How do you inspect its processes?
5. A manifest uses `apiVersion: extensions/v1beta1, kind: Ingress`. What do you change?

<details><summary>Answers</summary>

1. Readiness is failing.
2. Liveness probe is failing — check path/port/timeout and `k describe` events.
3. `k logs <pod> --previous` (add `-c` if multi-container).
4. `k debug -it <pod> --image=busybox:1.36 --target=<container>` then `ps`.
5. `networking.k8s.io/v1`; add `pathType`; backend becomes `service: {name, port: {number}}`.
</details>

## Docs to bookmark

- Tasks → Configure Pods and Containers → Configure Liveness, Readiness and Startup Probes
- Tasks → Monitoring, Logging, and Debugging → Debug Running Pods · Debug Services · Troubleshooting Clusters
- Reference → Deprecated API Migration Guide · Kubernetes Deprecation Policy

→ **Now do the [labs](labs.md).**
