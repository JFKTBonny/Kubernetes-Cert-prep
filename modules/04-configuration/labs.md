# 04 · Configuration — Labs

Setup: `k create ns lab04 && k config set-context --current --namespace=lab04`

---

## Lab 4.1 — ConfigMap three ways ⏱ 6 min · ★

1. Create ConfigMap `web-cfg` with keys `COLOR=blue` and `SIZE=large`.
2. Create ConfigMap `web-file` from a local file `index.html` containing `<h1>hi</h1>`.
3. Pod `cfg-pod` (`nginx:1.27`): env var `THEME` from `web-cfg`'s `COLOR`; all `web-cfg` keys as env vars; `web-file` mounted so nginx serves it.
4. Verify all three.

<details><summary>Solution</summary>

```bash
k create cm web-cfg --from-literal=COLOR=blue --from-literal=SIZE=large
echo '<h1>hi</h1>' > index.html && k create cm web-file --from-file=index.html
```

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: cfg-pod
spec:
  containers:
  - name: web
    image: nginx:1.27
    env:
    - name: THEME
      valueFrom:
        configMapKeyRef: {name: web-cfg, key: COLOR}
    envFrom:
    - configMapRef: {name: web-cfg}
    volumeMounts:
    - {name: html, mountPath: /usr/share/nginx/html}
  volumes:
  - name: html
    configMap: {name: web-file}
```

```bash
k exec cfg-pod -- env | grep -E 'THEME|COLOR|SIZE'
k exec cfg-pod -- curl -s localhost
```
</details>

## Lab 4.2 — Secret as env and as files ⏱ 6 min · ★★

1. Secret `db` with `user=admin`, `password=S3cure!` — create it from YAML using `stringData`.
2. Pod `db-client` (`busybox:1.36`, sleeping): env `DB_USER` from `user`; the whole Secret mounted read-only at `/run/db` with file mode `0400`.
3. Print the decoded password using only `kubectl get` and `base64`.

<details><summary>Solution</summary>

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: db
stringData:
  user: admin
  password: "S3cure!"
---
apiVersion: v1
kind: Pod
metadata:
  name: db-client
spec:
  containers:
  - name: c
    image: busybox:1.36
    command: [sleep, "3600"]
    env:
    - name: DB_USER
      valueFrom:
        secretKeyRef: {name: db, key: user}
    volumeMounts:
    - {name: creds, mountPath: /run/db, readOnly: true}
  volumes:
  - name: creds
    secret:
      secretName: db
      defaultMode: 0400
```

```bash
k exec db-client -- sh -c 'echo $DB_USER; ls -lL /run/db/; cat /run/db/password'
k get secret db -o jsonpath='{.data.password}' | base64 -d; echo
```

`-L` follows symlinks: Secret and ConfigMap volume files are symlinks into a `..data/`
directory (that's how the kubelet swaps in updates atomically), so plain `ls -l` shows
`lrwxrwxrwx` instead of the `0400` mode you set.
</details>

## Lab 4.3 — Update propagation ⏱ 8 min · ★★

Using `cfg-pod` from 4.1:

1. Change `web-cfg`'s `COLOR` to `green` and `web-file`'s page to `<h1>updated</h1>`.
2. Check the env var and the served page. Which updated? Wait 60–90 s and check again.
3. Make the env var update without editing the pod spec. (Hint: bare pods can't `rollout restart`.)

<details><summary>Solution</summary>

```bash
k create cm web-cfg --from-literal=COLOR=green --from-literal=SIZE=large $do | k apply -f -
echo '<h1>updated</h1>' > index.html
k create cm web-file --from-file=index.html $do | k apply -f -

k exec cfg-pod -- env | grep THEME     # still blue
k exec cfg-pod -- curl -s localhost    # updated after kubelet sync

k get po cfg-pod -o yaml > cfg-pod.yaml && k replace --force -f cfg-pod.yaml
k exec cfg-pod -- env | grep THEME     # green
```

The `create ... $do | k apply -f -` idiom is the fastest way to **update** a ConfigMap or Secret from literals/files.
</details>

## Lab 4.4 — One file without hiding the directory ⏱ 6 min · ★★

Pod `nginx-extra` (`nginx:1.27`): add a file `/etc/nginx/conf.d/health.conf` from a ConfigMap
`health-cfg` (contents below) **without removing** the image's `default.conf`.
Verify both files exist and `curl localhost:8081/health` returns `ok`.

```nginx
server { listen 8081; location /health { return 200 'ok'; } }
```

<details><summary>Solution</summary>

```bash
cat > health.conf <<'EOF'
server { listen 8081; location /health { return 200 'ok'; } }
EOF
k create cm health-cfg --from-file=health.conf
```

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: nginx-extra
spec:
  containers:
  - name: nginx
    image: nginx:1.27
    volumeMounts:
    - name: health
      mountPath: /etc/nginx/conf.d/health.conf
      subPath: health.conf
  volumes:
  - name: health
    configMap: {name: health-cfg}
```

```bash
k exec nginx-extra -- ls /etc/nginx/conf.d       # default.conf  health.conf
k exec nginx-extra -- curl -s localhost:8081/health
```
</details>

## Lab 4.5 — Fix the broken pod ⏱ 5 min · ★★

Apply this and make the pod run **without changing the pod**:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: broken-cfg
spec:
  containers:
  - name: c
    image: busybox:1.36
    command: [sleep, "3600"]
    env:
    - name: API_KEY
      valueFrom:
        secretKeyRef: {name: api, key: key}
```

<details><summary>Solution</summary>

```bash
k get po broken-cfg                  # CreateContainerConfigError
k describe po broken-cfg | tail -3   # secret "api" not found
k create secret generic api --from-literal=key=abc123
k get po broken-cfg -w               # kubelet retries → Running
```
</details>

## Lab 4.6 — Downward API ⏱ 5 min · ★★

Pod `whoami` (`busybox:1.36`) prints `I am <pod-name> on <node-name> with IP <pod-ip>` once, then sleeps.

<details><summary>Solution</summary>

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: whoami
spec:
  containers:
  - name: c
    image: busybox:1.36
    command: ['sh', '-c', 'echo "I am $POD_NAME on $NODE_NAME with IP $POD_IP"; sleep 3600']
    env:
    - name: POD_NAME
      valueFrom: {fieldRef: {fieldPath: metadata.name}}
    - name: NODE_NAME
      valueFrom: {fieldRef: {fieldPath: spec.nodeName}}
    - name: POD_IP
      valueFrom: {fieldRef: {fieldPath: status.podIP}}
```

`k logs whoami`
</details>

---

Cleanup: `k delete ns lab04`
