# 02 · Workloads — Labs

Setup: `k create ns lab02 && k config set-context --current --namespace=lab02`

---

## Lab 2.1 — command vs args ⏱ 4 min · ★

Create a pod `echo` (image `busybox:1.36`) whose container runs `sh -c 'echo hello from $HOSTNAME; sleep 3600'`.
Then create pod `echo2` that **only overrides args** of an `nginx:1.27` container to `-v`
(and observe what happens).

<details><summary>Solution</summary>

```bash
k run echo --image=busybox:1.36 --command -- sh -c 'echo hello from $HOSTNAME; sleep 3600'
k logs echo

k run echo2 --image=nginx:1.27 -- -v
k logs echo2     # /docker-entrypoint.sh: 47: exec: -v: not found  → Error / CrashLoopBackOff
```

`-- -v` sets **args** only, so the image's ENTRYPOINT (`/docker-entrypoint.sh`) still runs and
receives `-v`. That script ends with `exec "$@"`: the args replace the image's `CMD`
(`nginx -g 'daemon off;'`) entirely, so it tries to execute a program called `-v`.
Args don't append to `CMD`, they replace it. To get the version, pass the whole command
as args:

```bash
k run echo3 --image=nginx:1.27 -- nginx -v
k logs echo3     # nginx version: nginx/1.27.x  → then Completed / CrashLoopBackOff (restartPolicy Always)
```
</details>

## Lab 2.2 — Init container + shared volume ⏱ 6 min · ★★

Create pod `web-init`:

- init container `fetch` (`busybox:1.36`) writes `<h1>built by init</h1>` to `/work/index.html`
- app container `web` (`nginx:1.27`) serves that file from `/usr/share/nginx/html`
- share them through an `emptyDir` volume named `content`

Verify with a temporary pod that the page contains "built by init".

<details><summary>Solution</summary>

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web-init
  labels: {app: web-init}
spec:
  initContainers:
  - name: fetch
    image: busybox:1.36
    command: ['sh', '-c', 'echo "<h1>built by init</h1>" > /work/index.html']
    volumeMounts:
    - {name: content, mountPath: /work}
  containers:
  - name: web
    image: nginx:1.27
    volumeMounts:
    - {name: content, mountPath: /usr/share/nginx/html}
  volumes:
  - name: content
    emptyDir: {}
```

```bash
k apply -f web-init.yaml
IP=$(k get po web-init -o jsonpath='{.status.podIP}')
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- $IP
```
</details>

## Lab 2.3 — Sidecar log shipper ⏱ 7 min · ★★

Pod `logger`:

- main container `app` (`busybox:1.36`) appends the date to `/var/log/app.log` every 2 s
- **native sidecar** `shipper` (`busybox:1.36`) runs `tail -F /var/log/app.log`
- `k logs logger -c shipper` must show the dates

<details><summary>Solution</summary>

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: logger
spec:
  initContainers:
  - name: shipper
    image: busybox:1.36
    restartPolicy: Always
    command: ['sh', '-c', 'touch /var/log/app.log; tail -F /var/log/app.log']
    volumeMounts:
    - {name: logs, mountPath: /var/log}
  containers:
  - name: app
    image: busybox:1.36
    command: ['sh', '-c', 'while true; do date >> /var/log/app.log; sleep 2; done']
    volumeMounts:
    - {name: logs, mountPath: /var/log}
  volumes:
  - name: logs
    emptyDir: {}
```

```bash
k logs logger -c shipper -f
```
</details>

## Lab 2.4 — Rollout and rollback ⏱ 8 min · ★★

1. Create Deployment `shop` with 4 replicas of `nginx:1.26`. Strategy: never fewer than 4 available pods, at most 2 extra during rollout.
2. Update to `nginx:1.27`, recording the change cause "bump to 1.27".
3. Update to `nginx:9.99-doesnotexist`. Observe the stuck rollout.
4. Roll back to the revision that runs `nginx:1.26`, using `--to-revision`.
5. Write the current image to `~/lab02/shop-image.txt`.

<details><summary>Solution</summary>

```bash
k create deploy shop --image=nginx:1.26 --replicas=4 $do > shop.yaml
# edit spec.strategy:
#   strategy:
#     type: RollingUpdate
#     rollingUpdate: {maxSurge: 2, maxUnavailable: 0}
k apply -f shop.yaml

k set image deploy/shop nginx=nginx:1.27
k annotate deploy/shop kubernetes.io/change-cause="bump to 1.27"
k rollout status deploy/shop

k set image deploy/shop nginx=nginx:9.99-doesnotexist
k rollout status deploy/shop --timeout=20s     # times out; old pods still serve (maxUnavailable 0)
k get po                                       # 2 new pods in ImagePullBackOff

k rollout history deploy/shop
k rollout history deploy/shop --revision=1     # confirm it's nginx:1.26
k rollout undo deploy/shop --to-revision=1

mkdir -p ~/lab02
k get deploy shop -o jsonpath='{.spec.template.spec.containers[0].image}' > ~/lab02/shop-image.txt
```

Note: undoing to revision 1 creates a new revision number (e.g. 4) — history renumbers.
</details>

## Lab 2.5 — Job with parallelism ⏱ 5 min · ★★

Create Job `batch` that runs `busybox:1.36` with `sh -c 'echo working; sleep 5'`,
needs **6 successful completions**, runs **3 at a time**, retries at most **2** times,
and is deleted automatically **60 s** after finishing.

<details><summary>Solution</summary>

```bash
k create job batch --image=busybox:1.36 $do -- sh -c 'echo working; sleep 5' > job.yaml
```

Add under `spec`:

```yaml
  completions: 6
  parallelism: 3
  backoffLimit: 2
  ttlSecondsAfterFinished: 60
```

```bash
k apply -f job.yaml && k get job batch -w     # COMPLETIONS goes 0/6 → 3/6 → 6/6
```
</details>

## Lab 2.6 — CronJob ⏱ 5 min · ★★

CronJob `cleanup` runs every 15 minutes, image `busybox:1.36`, command `echo cleaning`.
It must never run two Jobs concurrently, keep 2 successful and 1 failed Job in history.
Trigger it manually once and read the output.

<details><summary>Solution</summary>

```bash
k create cronjob cleanup --image=busybox:1.36 --schedule='*/15 * * * *' $do -- echo cleaning > cj.yaml
# add under spec:
#   concurrencyPolicy: Forbid
#   successfulJobsHistoryLimit: 2
#   failedJobsHistoryLimit: 1
k apply -f cj.yaml
k create job cleanup-manual --from=cronjob/cleanup
k logs job/cleanup-manual
```
</details>

## Lab 2.7 — DaemonSet on every node ⏱ 6 min · ★★

Create DaemonSet `node-agent` (`busybox:1.36`, `sleep infinity`) that runs on **every**
node including the control plane. Verify the pod count equals the node count.

<details><summary>Solution</summary>

```bash
k create deploy node-agent --image=busybox:1.36 $do -- sleep infinity > ds.yaml
```

Edit: `kind: DaemonSet`; remove `replicas`, `strategy`, `status`; add to the pod spec:

```yaml
      tolerations:
      - key: node-role.kubernetes.io/control-plane
        operator: Exists
        effect: NoSchedule
```

```bash
k apply -f ds.yaml
k get ds node-agent; k get no --no-headers | wc -l
```
</details>

## Lab 2.8 — HPA ⏱ 8 min · ★★ (needs metrics-server)

1. Deployment `burn` (`registry.k8s.io/hpa-example`), container port 80, CPU request `200m`; expose it as Service `burn:80`.
2. HPA: 1–5 replicas, target 50% CPU.
3. Generate load and watch it scale.

<details><summary>Solution</summary>

```bash
k create deploy burn --image=registry.k8s.io/hpa-example --port=80
k set resources deploy burn --requests=cpu=200m
k expose deploy burn --port=80
k autoscale deploy burn --min=1 --max=5 --cpu-percent=50

k run load --image=busybox:1.36 --restart=Never -- sh -c 'while true; do wget -qO- http://burn >/dev/null; done'
k get hpa burn -w          # replicas climb within a minute or two
k delete po load           # scale-in follows after the stabilisation window
```
</details>

## Lab 2.9 — Blue/green switch ⏱ 10 min · ★★★

1. Deployments `app-blue` and `app-green` (2 replicas each, `nginx:1.27`). Pod labels: `app=app` plus `version=blue` / `version=green`.
   Make each serve a different page (hint: an init container or `command` writing to `/usr/share/nginx/html/index.html`).
2. Service `app` (port 80) sends traffic **only to blue**.
3. Switch to green with a single command. Verify. Switch back.

<details><summary>Solution</summary>

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app-blue
spec:
  replicas: 2
  selector:
    matchLabels: {app: app, version: blue}
  template:
    metadata:
      labels: {app: app, version: blue}
    spec:
      containers:
      - name: nginx
        image: nginx:1.27
        command: ['sh', '-c', 'echo blue > /usr/share/nginx/html/index.html && exec nginx -g "daemon off;"']
---
apiVersion: v1
kind: Service
metadata:
  name: app
spec:
  selector: {app: app, version: blue}
  ports:
  - port: 80
    targetPort: 80
```

Copy the Deployment as `app-green` with `version: green` and `echo green`.

```bash
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- http://app     # blue
k patch svc app -p '{"spec":{"selector":{"app":"app","version":"green"}}}'
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- http://app     # green
k patch svc app -p '{"spec":{"selector":{"app":"app","version":"blue"}}}'
```
</details>

## Lab 2.10 — Canary at ~20% ⏱ 8 min · ★★★

Using the blue/green setup, create Service `app-canary` selecting only `app=app`, then
scale so that roughly 20% of requests hit green. Sample 20 requests and count.

<details><summary>Solution</summary>

```bash
k expose deploy app-blue --name=app-canary --port=80 --selector=app=app
k scale deploy app-blue --replicas=4
k scale deploy app-green --replicas=1
k run t --image=busybox:1.36 --rm -it --restart=Never -- \
  sh -c 'for i in $(seq 20); do wget -qO- http://app-canary; done | sort | uniq -c'
```

Expect about 16 blue / 4 green (kube-proxy load-balancing is random, so it varies).
</details>

---

Cleanup: `k delete ns lab02`
