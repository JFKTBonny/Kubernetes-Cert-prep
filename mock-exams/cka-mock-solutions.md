# CKA Mock — Solutions

Score strictly: a task earns its weight only if **every** requirement holds.

---

### Task 1 (3%)

```bash
k config get-contexts -o name > /opt/mock-cka/q1/contexts.txt
k config current-context > /opt/mock-cka/q1/current.txt
```

### Task 2 (7%)

```bash
k create ns ops --dry-run=client -o yaml | k apply -f -       # exists from setup; harmless
k -n ops create sa log-collector
k create clusterrole pod-log-reader --verb=get,list,watch --resource=pods,pods/log
k create clusterrolebinding log-collector --clusterrole=pod-log-reader --serviceaccount=ops:log-collector
k -n ops create rolebinding auditor-view --clusterrole=view --user=auditor

SA=system:serviceaccount:ops:log-collector
k auth can-i list pods -A --as=$SA                 # yes
k auth can-i get pods --subresource=log -n kube-system --as=$SA   # yes
k auth can-i delete pods -n ops --as=$SA           # no
k auth can-i list deploy -n ops --as=auditor       # yes
k auth can-i list deploy -n default --as=auditor   # no
```

### Task 3 (7%)

```bash
sudo grep -E 'listen-client-urls|cert-file|key-file|trusted-ca-file' /etc/kubernetes/manifests/etcd.yaml
sudo ETCDCTL_API=3 etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /opt/mock-cka/etcd-backup.db
sudo etcdutl snapshot status /opt/mock-cka/etcd-backup.db -w table
sudo etcdutl snapshot status /opt/mock-cka/etcd-backup.db -w json | grep -o '"totalKey":[0-9]*' | cut -d: -f2 \
  > /opt/mock-cka/q3/keys.txt
```

Practise the **restore** too (module 09, lab 9.3) — it's a classic CKA task, left out here only because it would rewind the rest of the mock.

### Task 4 (10%)

Follow module 09 §4 "Control plane node", in order:

```bash
sudo sed -i 's|/v1.<N>/|/v1.<N+1>/|' /etc/apt/sources.list.d/kubernetes.list
sudo apt-get update && apt-cache madison kubeadm | head -3
sudo apt-mark unhold kubeadm && sudo apt-get install -y kubeadm='<ver>-*' && sudo apt-mark hold kubeadm
sudo kubeadm upgrade plan
sudo kubeadm upgrade apply v<ver>
k drain cp --ignore-daemonsets
sudo apt-mark unhold kubelet kubectl && sudo apt-get install -y kubelet='<ver>-*' kubectl='<ver>-*' && sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload && sudo systemctl restart kubelet
k uncordon cp
k get no            # cp at the new version, worker1 unchanged, both Ready
```

Grading points: cp kubelet version, control-plane pod images, cp schedulable, worker1 untouched.

### Task 5 (8%)

```bash
k describe no worker1 | grep -A8 Conditions          # Kubelet stopped posting node status
ssh worker1
sudo systemctl status kubelet                        # running, but...
sudo journalctl -u kubelet -n 30 --no-pager | grep -iE 'refused|dial|6444'
# ... dial tcp <cp-ip>:6444: connect: connection refused
sudo grep server /etc/kubernetes/kubelet.conf        # https://<cp-ip>:6444
sudo sed -i 's|:6444|:6443|' /etc/kubernetes/kubelet.conf
sudo systemctl restart kubelet
sudo systemctl is-enabled kubelet                    # setup also disabled it → enable
sudo systemctl enable kubelet
exit
echo "kubelet.conf pointed at API server port 6444 instead of 6443; kubelet was also disabled" > /opt/mock-cka/q5/cause.txt
k get no -w
```

### Task 6 (6%)

```bash
k -n sched create deploy cp-agent --image=busybox:1.36 --replicas=2 $do -- sleep 36000 > q6.yaml
```

Pod spec additions:

```yaml
      nodeSelector:
        node-role.kubernetes.io/control-plane: ""
      tolerations:
      - key: node-role.kubernetes.io/control-plane
        operator: Exists
        effect: NoSchedule
```

`k -n sched get po -o wide` → both on `cp`. A toleration alone is not enough (it permits, it doesn't attract).

### Task 7 (5%)

```bash
k run static-probe --image=busybox:1.36 $do -- sleep 36000 > static-probe.yaml
# add resources: requests: {cpu: 10m, memory: 20Mi}
scp static-probe.yaml worker1:/tmp/
ssh worker1 'sudo grep staticPodPath /var/lib/kubelet/config.yaml; sudo cp /tmp/static-probe.yaml /etc/kubernetes/manifests/'
k get po -A | grep static-probe-worker1
```

### Task 8 (5%)

```bash
k -n sched create deploy scale-me --image=nginx:1.27
k -n sched set resources deploy scale-me --requests=cpu=100m
```

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: scale-me
  namespace: sched
spec:
  scaleTargetRef: {apiVersion: apps/v1, kind: Deployment, name: scale-me}
  minReplicas: 2
  maxReplicas: 6
  metrics:
  - type: Resource
    resource:
      name: cpu
      target: {type: Utilization, averageUtilization: 60}
  behavior:
    scaleDown:
      stabilizationWindowSeconds: 120
```

`k autoscale` can't set `behavior`, so write YAML (or autoscale `$do` and add the block).

### Task 9 (7%)

```yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: mock-manual
provisioner: kubernetes.io/no-provisioner
volumeBindingMode: WaitForFirstConsumer
reclaimPolicy: Retain
---
apiVersion: v1
kind: PersistentVolume
metadata:
  name: pv-mock
spec:
  capacity: {storage: 500Mi}
  accessModes: [ReadWriteOnce]
  persistentVolumeReclaimPolicy: Retain
  storageClassName: mock-manual
  hostPath:
    path: /srv/pv-mock
    type: DirectoryOrCreate
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: pvc-mock
  namespace: storage
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: mock-manual
  resources:
    requests: {storage: 200Mi}
---
apiVersion: v1
kind: Pod
metadata:
  name: pv-user
  namespace: storage
spec:
  containers:
  - name: c
    image: busybox:1.36
    command: ['sh', '-c', 'echo hello > /data/hello.txt; sleep 36000']
    volumeMounts: [{name: d, mountPath: /data}]
  volumes:
  - name: d
    persistentVolumeClaim: {claimName: pvc-mock}
```

`k get pv pv-mock; k -n storage get pvc pvc-mock` → Bound (after the pod is scheduled).

### Task 10 (7%)

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: restrict-ingress
  namespace: secure-net
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress:
  - from:
    - namespaceSelector:
        matchLabels: {kubernetes.io/metadata.name: monitoring}
    ports:
    - {protocol: TCP, port: 9090}
  - from:
    - podSelector: {}
```

Two **rules**: the first is (monitoring namespace AND port 9090); the second allows any pod of `secure-net` on any port. `podSelector: {}` inside `from` means "all pods in **this** namespace".

### Task 11 (6%)

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: mock-gw
  namespace: web-gw
spec:
  gatewayClassName: mock-class
  listeners:
  - name: http
    protocol: HTTP
    port: 80
    allowedRoutes:
      namespaces:
        from: All
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: store
  namespace: store
spec:
  parentRefs:
  - name: mock-gw
    namespace: web-gw
  hostnames: [store.mock.local]
  rules:
  - matches:
    - path: {type: PathPrefix, value: /checkout}
    backendRefs:
    - {name: checkout, port: 8080}
  - matches:
    - path: {type: PathPrefix, value: /}
    backendRefs:
    - {name: store, port: 80, weight: 90}
    - {name: store-v2, port: 80, weight: 10}
```

### Task 12 (5%)

```bash
mkdir -p /opt/mock-cka/q12
k -n kube-system get cm coredns -o yaml > /opt/mock-cka/q12/coredns-backup.yaml
k -n kube-system edit cm coredns
```

Append a server block to the Corefile:

```
mock.internal:53 {
    errors
    cache 30
    forward . 10.0.0.53
}
```

```bash
k -n kube-system rollout restart deploy coredns
k -n kube-system rollout status deploy coredns
k run t --image=busybox:1.36 --rm -it --restart=Never -- nslookup kubernetes.default   # still works
```

### Task 13 (7%)

```bash
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/ && helm repo update
helm show values metrics-server/metrics-server | grep -n -A3 '^args'
helm install metrics-server metrics-server/metrics-server -n kube-system \
  --set 'args={--kubelet-insecure-tls}'
k -n kube-system rollout status deploy metrics-server
sleep 30; k top nodes > /opt/mock-cka/q13/top.txt
```

If metrics-server was already installed from a manifest, delete that first (same object names would conflict).

### Task 14 (7%)

```bash
k -n inventory get po                              # ImagePullBackOff
k -n inventory describe po -l app=inventory | grep -E 'Image|Failed'   # nginx:1.277 not found
k -n inventory set image deploy/inventory nginx=nginx:1.27
k -n inventory get po                              # now CreateContainerConfigError
k -n inventory describe po -l app=inventory | tail -3   # couldn't find key DB_HOST in ConfigMap inventory/inventory-cfg
k -n inventory get cm inventory-cfg -o yaml        # key is DB-HOST
k -n inventory edit deploy inventory               # configMapKeyRef.key: DB-HOST
k -n inventory rollout status deploy inventory
```

Two faults layered — the second appears only after fixing the first. Always re-check after a fix.

### Task 15 (5%)

```bash
k get crd -o custom-columns=NAME:.metadata.name,KIND:.spec.names.kind | grep MockBackup
k get crd -o jsonpath='{range .items[?(@.spec.names.kind=="MockBackup")]}{.metadata.name}{"\n"}{end}' \
  > /opt/mock-cka/q15/crd.txt
k explain mockbackup.spec
```

```yaml
apiVersion: ops.mock.io/v1
kind: MockBackup
metadata:
  name: nightly
  namespace: ops
spec:
  schedule: "0 1 * * *"
  target: etcd
```

### Task 16 (5%)

```bash
k -n monitor logs crashy --previous > /opt/mock-cka/q16/previous.log
k -n monitor get po crashy -o jsonpath='{.status.containerStatuses[0].restartCount}' > /opt/mock-cka/q16/restarts.txt
```

---

## Score sheet

| Task | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Weight | 3 | 7 | 7 | 10 | 8 | 6 | 5 | 5 | 7 | 7 | 6 | 5 | 7 | 7 | 5 | 5 |
| Yours | | | | | | | | | | | | | | | | |

Restore your VM snapshot afterwards.
