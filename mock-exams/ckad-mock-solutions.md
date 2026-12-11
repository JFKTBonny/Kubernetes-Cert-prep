# CKAD Mock — Solutions

Score strictly: a task earns its weight only if **every** requirement holds.
Verification commands are included so you can self-grade.

---

### Task 1 (4%)

```bash
k -n alpha run pod1 --image=httpd:2.4-alpine $do > q1.yaml
# rename the container: name: pod1  →  name: pod1-container
k apply -f q1.yaml
mkdir -p ~/mock/q1
echo 'kubectl -n alpha get pod pod1 -o jsonpath="{.status.phase}"' > ~/mock/q1/status.sh
sh ~/mock/q1/status.sh        # Running
```

Pitfalls: forgetting to rename the container; using `k` in the script; omitting `-n alpha`.

### Task 2 (6%)

```bash
k -n alpha create job neb --image=busybox:1.36 $do -- sh -c 'sleep 2 && echo done' > q2.yaml
```

Edit:

```yaml
spec:
  completions: 3
  parallelism: 2
  ttlSecondsAfterFinished: 120
  template:
    metadata:
      labels:
        job: neb
    spec:
      containers:
      - name: neb-c          # renamed; image and command stay as generated
```

```bash
k apply -f q2.yaml && k -n alpha get job neb -w      # 3/3
k -n alpha get po -l job=neb
```

### Task 3 (5%)

```bash
k -n beta create cronjob backup --image=busybox:1.36 --schedule='*/30 * * * *' $do -- echo backing up > q3.yaml
# add under spec: concurrencyPolicy: Forbid, successfulJobsHistoryLimit: 2, failedJobsHistoryLimit: 2
k apply -f q3.yaml
k -n beta create job backup-test --from=cronjob/backup
k -n beta logs job/backup-test
```

### Task 4 (7%)

```bash
k -n beta rollout history deploy api
k -n beta get rs -o wide             # which RS has READY pods? which image?
k -n beta rollout history deploy api --revision=<n>   # confirm the working image
k -n beta rollout undo deploy api --to-revision=<n>
k -n beta rollout status deploy api
mkdir -p ~/mock/q4
k -n beta get deploy api -o jsonpath='{.spec.template.spec.containers[0].image}' > ~/mock/q4/image.txt
```

The setup created revisions `nginx:1.26` → `nginx:1.27` → `nginx:1.27-broken`; the answer is `nginx:1.27`
(the most recent **working** one, not the first).

### Task 5 (8%)

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web-logs
  namespace: beta
spec:
  initContainers:
  - name: setup
    image: busybox:1.36
    command: ['sh', '-c', 'echo started > /var/log/web/boot.log']
    volumeMounts: [{name: logs, mountPath: /var/log/web}]
  - name: tail
    image: busybox:1.36
    restartPolicy: Always
    command: ['sh', '-c', 'tail -F /var/log/web/boot.log']
    volumeMounts: [{name: logs, mountPath: /var/log/web}]
  containers:
  - name: web
    image: nginx:1.27
    volumeMounts: [{name: logs, mountPath: /var/log/web}]
  volumes:
  - name: logs
    emptyDir: {}
```

`k -n beta logs web-logs -c tail` → `started`. Init containers run **in order**, so `setup` must come before `tail`.

### Task 6 (6%)

```bash
k -n gamma create secret generic db-secret --from-literal=DB_USER=app --from-literal=DB_PASS=Mock-Pass-42
```

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: app
  namespace: gamma
spec:
  containers:
  - name: app
    image: busybox:1.36
    command: [sleep, "3600"]
    envFrom:
    - configMapRef: {name: app-config}
    env:
    - name: PASSWORD
      valueFrom:
        secretKeyRef: {name: db-secret, key: DB_PASS}
    volumeMounts:
    - {name: db, mountPath: /etc/db, readOnly: true}
  volumes:
  - name: db
    secret: {secretName: db-secret}
```

Verify: `k -n gamma exec app -- sh -c 'env | sort; ls /etc/db'`.

### Task 7 (6%)

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: secure
  namespace: gamma
spec:
  securityContext:
    runAsUser: 1001
    runAsGroup: 1001
    fsGroup: 2001
  containers:
  - name: secure
    image: busybox:1.36
    command: [sleep, "3600"]
    securityContext:
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      capabilities:
        drop: [ALL]
        add: [NET_ADMIN]
```

### Task 8 (6%)

```bash
k -n gamma create sa pipeline
k -n gamma create role pipeline-cm --verb=get,list,create,delete --resource=configmaps
k -n gamma create rolebinding pipeline-cm --role=pipeline-cm --serviceaccount=gamma:pipeline
k -n gamma create deploy pipeline-runner --image=busybox:1.36 -- sleep 3600
k -n gamma set serviceaccount deploy pipeline-runner pipeline
mkdir -p ~/mock/q8
kubectl auth can-i delete configmaps -n gamma --as=system:serviceaccount:gamma:pipeline > ~/mock/q8/can-i.txt
cat ~/mock/q8/can-i.txt       # yes
```

### Task 9 (6%)

```bash
k create ns quota-ns
k -n quota-ns create quota q --hard=pods=4,requests.cpu=1,requests.memory=1Gi
k -n quota-ns create deploy capped --image=nginx:1.27 --replicas=2
k -n quota-ns set resources deploy capped --requests=cpu=200m,memory=128Mi --limits=cpu=400m,memory=256Mi
k -n quota-ns get po            # 2 Running (the first ReplicaSet couldn't create pods; the new one can)
k -n quota-ns describe quota q  # requests.cpu 400m/1, requests.memory 256Mi/1Gi, pods 2/4
```

Faster alternative: generate the Deployment with `$do`, add the resources block, then apply once.

### Task 10 (7%)

```bash
k -n delta get deploy shop -o jsonpath='{.spec.template.metadata.labels}'; echo   # {"app":"shop"}
k -n delta get svc shop -o yaml | grep -A4 -E 'selector|ports'                    # selector app: shopp, targetPort 8080
k -n delta edit svc shop        # selector app: shop ; targetPort: 80
k -n delta get ep shop
mkdir -p ~/mock/q10
k -n delta get endpointslices -l kubernetes.io/service-name=shop \
  -o jsonpath='{range .items[*].endpoints[*]}{.addresses[0]}{"\n"}{end}' > ~/mock/q10/endpoints.txt
k run t -n delta --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://shop.delta | head -3
```

### Task 11 (7%)

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: api-ingress
  namespace: delta
spec:
  podSelector:
    matchLabels: {role: api}
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector:
        matchLabels: {role: frontend}
    ports:
    - {protocol: TCP, port: 80}
```

```bash
API=$(k -n delta get po api -o jsonpath='{.status.podIP}')
k -n delta exec frontend -- wget -qO- -T2 $API >/dev/null && echo allowed
k -n delta exec other    -- wget -qO- -T2 $API >/dev/null || echo blocked
```

Only `Ingress` in `policyTypes` — adding `Egress` would restrict other traffic, violating the task.

### Task 12 (6%)

```bash
k -n delta create ingress shop --class=nginx \
  --rule="shop.mock.local/*=shop:80" \
  --rule="shop.mock.local/api*=api-svc:8080"
k -n delta get ing shop -o yaml | grep -E 'path|pathType|name:|number'
```

### Task 13 (6%)

`k -n epsilon edit deploy health`, add to the container:

```yaml
        readinessProbe:
          httpGet: {path: /, port: 80}
          periodSeconds: 5
        livenessProbe:
          tcpSocket: {port: 80}
          initialDelaySeconds: 10
          periodSeconds: 15
```

`k -n epsilon rollout status deploy health`

### Task 14 (6%)

```bash
helm repo add podinfo https://stefanprodan.github.io/podinfo && helm repo update
k create ns helm-apps
helm install pi podinfo/podinfo -n helm-apps --set replicaCount=2 --set ui.message=mock
helm upgrade pi podinfo/podinfo -n helm-apps --reuse-values --set replicaCount=3
mkdir -p ~/mock/q14 && helm history pi -n helm-apps > ~/mock/q14/history.txt
helm get values pi -n helm-apps      # replicaCount: 3, ui.message: mock
```

### Task 15 (5%)

`~/mock/q15/overlays/prod/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- ../../base
namespace: epsilon
namePrefix: prod-
replicas:
- name: catalog
  count: 3
images:
- name: nginx
  newTag: "1.27"
```

```bash
kubectl kustomize ~/mock/q15/overlays/prod
k apply -k ~/mock/q15/overlays/prod
k -n epsilon get deploy prod-catalog
```

`replicas[].name` refers to the **original** name (`catalog`), not the prefixed one.

### Task 16 (5%)

```bash
cd ~/mock/q16
docker build -t mock-app:v1 .            # or podman build
docker save mock-app:v1 -o ~/mock/q16/mock-app.tar
ls -lh ~/mock/q16/mock-app.tar
```

### Task 17 (4%)

```bash
k apply -f ~/mock/q17/cron.yaml     # no matches for kind "CronJob" in version "batch/v1beta1"
sed -i 's|batch/v1beta1|batch/v1|' ~/mock/q17/cron.yaml
k apply -f ~/mock/q17/cron.yaml -n alpha
```

If the manifest had other removed fields, `k apply --dry-run=server` would name them.

---

## Score sheet

| Task | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 | 17 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Weight | 4 | 6 | 5 | 7 | 8 | 6 | 6 | 6 | 6 | 7 | 7 | 6 | 6 | 6 | 5 | 5 | 4 |
| Yours | | | | | | | | | | | | | | | | | |
