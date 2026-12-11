# 08 · Observability & Debugging — Labs

Setup: `k create ns lab08 && k config set-context --current --namespace=lab08`
metrics-server must be installed for 8.4 (see lab-setup).

---

## Lab 8.1 — All three probes ⏱ 8 min · ★★

Deployment `probed` (1 replica, `nginx:1.27`):

- startup: HTTP GET `/` on port 80, allow up to 60 s (period 5 s)
- liveness: HTTP GET `/` on 80 every 10 s, 3 failures
- readiness: exec `cat /usr/share/nginx/html/index.html` every 5 s

Then break readiness (delete the file) and observe pod READY and the Service endpoints.
Then break liveness and observe restarts.

<details><summary>Solution</summary>

```yaml
        startupProbe:
          httpGet: {path: /, port: 80}
          periodSeconds: 5
          failureThreshold: 12
        livenessProbe:
          httpGet: {path: /, port: 80}
          periodSeconds: 10
          failureThreshold: 3
        readinessProbe:
          exec:
            command: [cat, /usr/share/nginx/html/index.html]
          periodSeconds: 5
```

```bash
k expose deploy probed --port=80
P=$(k get po -l app=probed -o name)
k exec $P -- rm /usr/share/nginx/html/index.html
k get po -l app=probed -w        # READY 0/1 after ~15 s (and liveness / now returns 403 → restart!)
k get ep probed                  # empty while not ready
```

Interesting twist: removing `index.html` also makes `GET /` return 403, so liveness fails too and the container restarts — which restores the file from the image. That's the difference between the two probes playing out live.
</details>

## Lab 8.2 — CrashLoopBackOff detective ⏱ 5 min · ★★

```bash
k run crasher --image=busybox:1.36 -- sh -c 'echo "config missing: DB_HOST"; exit 3'
```

Find the exit code and the reason using only `kubectl`. Write the log line to `~/lab08/crash.txt`.

<details><summary>Solution</summary>

```bash
k get po crasher                                   # CrashLoopBackOff
k describe po crasher | grep -A5 'Last State'      # Terminated, Exit Code: 3
k get po crasher -o jsonpath='{.status.containerStatuses[0].lastState.terminated.exitCode}'
mkdir -p ~/lab08 && k logs crasher --previous > ~/lab08/crash.txt
```
</details>

## Lab 8.3 — Logs from many places ⏱ 6 min · ★★

1. Deployment `chatty` (3 replicas, `busybox:1.36`) printing `hello from $HOSTNAME` every 3 s.
2. Show the last 2 lines from **every** pod, each prefixed with the pod name.
3. Show only the logs from the last 10 s of one pod, with timestamps.

<details><summary>Solution</summary>

```bash
k create deploy chatty --image=busybox:1.36 --replicas=3 -- sh -c 'while true; do echo hello from $HOSTNAME; sleep 3; done'
k logs -l app=chatty --prefix --tail=2
k logs deploy/chatty --since=10s --timestamps
```
</details>

## Lab 8.4 — Find the resource hog ⏱ 6 min · ★★

1. Create pods `idle` (`sleep`) and `hog` (`busybox:1.36`, `sh -c 'while true; do :; done'`).
2. After ~60 s, write the name of the pod in `lab08` using the most CPU to `~/lab08/hog.txt`.
3. Write the node with the highest memory usage to `~/lab08/node.txt`.

<details><summary>Solution</summary>

```bash
k run idle --image=busybox:1.36 -- sleep 3600
k run hog --image=busybox:1.36 -- sh -c 'while true; do :; done'
sleep 60
k top po --sort-by=cpu --no-headers | head -1 | awk '{print $1}' > ~/lab08/hog.txt
k top no --sort-by=memory --no-headers | head -1 | awk '{print $1}' > ~/lab08/node.txt
```
</details>

## Lab 8.5 — Debug a shell-less container ⏱ 7 min · ★★★

```bash
k run distroless --image=registry.k8s.io/pause:3.10
```

1. Try `k exec -it distroless -- sh`. What happens?
2. Attach an ephemeral container that can see the pod's processes and list them.
3. Show the ephemeral container in the pod spec.

<details><summary>Solution</summary>

```bash
k exec -it distroless -- sh          # exec: "sh": executable file not found
k debug -it distroless --image=busybox:1.36 --target=distroless -- ps
# PID 1 /pause
k get po distroless -o jsonpath='{.spec.ephemeralContainers[*].name}'
```
</details>

## Lab 8.6 — Port-forward ⏱ 3 min · ★

Port-forward local 8080 to Service `probed` and curl it from your machine.

<details><summary>Solution</summary>

```bash
k port-forward svc/probed 8080:80 &
curl -s localhost:8080 | head -3
kill %1
```
</details>

## Lab 8.7 — Migrate a deprecated manifest ⏱ 8 min · ★★

Fix this so it applies on a current cluster. Validate with a server-side dry run first.

```yaml
apiVersion: extensions/v1beta1
kind: Ingress
metadata:
  name: legacy
spec:
  rules:
  - host: legacy.local
    http:
      paths:
      - path: /
        backend:
          serviceName: probed
          servicePort: 80
```

<details><summary>Solution</summary>

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: legacy
spec:
  rules:
  - host: legacy.local
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: probed
            port:
              number: 80
```

```bash
k apply --dry-run=server -f legacy.yaml && k apply -f legacy.yaml
```
</details>

## Lab 8.8 — Events timeline ⏱ 4 min · ★

Write all **Warning** events in `lab08`, sorted by time, to `~/lab08/warnings.txt`.

<details><summary>Solution</summary>

```bash
k get events --field-selector type=Warning --sort-by=.lastTimestamp > ~/lab08/warnings.txt
```
</details>

---

Cleanup: `k delete ns lab08`
