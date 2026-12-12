# 11 · Troubleshooting — Labs

Each lab has three folds:

1. **Break it** — run these commands *without studying them* (or ask a study partner to).
2. **Hints** — open only if you're stuck after the target time.
3. **Fix** — the diagnosis path and the fix.

For **random, blind** application scenarios, run `./scripts/break-app.sh` — it breaks
something in namespace `trouble` without telling you what. Fix it, then run
`./scripts/break-app.sh --check`. To drill one failure type, pass its number
(`./scripts/break-app.sh 6`); `--reveal` lists what scenario you just had.

Labs 11.6–11.10 need the **kubeadm VM lab** (snapshot first!) or a kind node
(`docker exec -it <cluster>-control-plane bash` — kind nodes run systemd and a real kubelet).

---

## Lab 11.1 — The pending pod ⏱ 5 min · ★★

<details><summary>Break it</summary>

```bash
k create ns t1
k -n t1 create deploy big --image=nginx:1.27 $do | \
  sed 's/resources: {}/resources: {requests: {cpu: "64", memory: 1Gi}}/' | k apply -f -
```
</details>

**Task:** make `big` run 1 replica. You may change the Deployment but the request must stay ≥ 100m CPU.

<details><summary>Hints</summary>

`describe` the pod. How much CPU is a node's `Allocatable`?
</details>

<details><summary>Fix</summary>

```bash
k -n t1 describe po -l app=big | grep -A3 Events     # Insufficient cpu
k describe no | grep -A6 Allocatable
k -n t1 set resources deploy big --requests=cpu=100m,memory=64Mi
```
</details>

## Lab 11.2 — The silent Service ⏱ 6 min · ★★

<details><summary>Break it</summary>

```bash
k create ns t2
k -n t2 create deploy api --image=nginx:1.27 --replicas=2
k -n t2 expose deploy api --port=80
k -n t2 patch svc api -p '{"spec":{"selector":{"app":"API"}}}'
k -n t2 patch deploy api --type=json -p='[{"op":"add","path":"/spec/template/spec/containers/0/readinessProbe","value":{"httpGet":{"path":"/ready","port":80}}}]'
```
</details>

**Task:** `wget http://api.t2` must return the nginx page. There are **two** problems.

<details><summary>Hints</summary>

Check endpoints. Then check READY.
</details>

<details><summary>Fix</summary>

```bash
k -n t2 get ep api                       # <none>
k -n t2 get svc api -o jsonpath='{.spec.selector}'; k -n t2 get po --show-labels
k -n t2 patch svc api -p '{"spec":{"selector":{"app":"api"}}}'
k -n t2 get po                           # 0/1 READY — readiness on /ready → 404
k -n t2 patch deploy api --type=json -p='[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/path","value":"/"}]'
k -n t2 get ep api                       # two IPs
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://api.t2
```
</details>

## Lab 11.3 — CrashLoop with a twist ⏱ 6 min · ★★

<details><summary>Break it</summary>

```bash
k create ns t3
cat <<'EOF' | k -n t3 apply -f -
apiVersion: apps/v1
kind: Deployment
metadata: {name: worker}
spec:
  selector: {matchLabels: {app: worker}}
  template:
    metadata: {labels: {app: worker}}
    spec:
      containers:
      - name: worker
        image: busybox:1.36
        command: ['sh', '-c', 'test -n "$QUEUE_URL" || { echo "QUEUE_URL not set"; exit 1; }; echo working; sleep 3600']
        envFrom:
        - configMapRef: {name: worker-config, optional: true}
EOF
k -n t3 create cm worker-cfg --from-literal=QUEUE_URL=amqp://queue:5672
```
</details>

**Task:** get `worker` running without changing its command.

<details><summary>Fix</summary>

```bash
k -n t3 logs deploy/worker --previous        # QUEUE_URL not set
k -n t3 get cm                               # worker-cfg exists; the Deployment wants worker-config (optional → no error!)
k -n t3 create cm worker-config --from-literal=QUEUE_URL=amqp://queue:5672
k -n t3 rollout restart deploy worker        # envFrom is read at start
```

Lesson: `optional: true` hides the missing ConfigMap — the only clue is the app's own log line.
</details>

## Lab 11.4 — Forbidden ⏱ 6 min · ★★

<details><summary>Break it</summary>

```bash
k create ns t4
k -n t4 create sa deployer
k -n t4 create role deployer --verb=get,list,create --resource=deployment
k -n t4 create rolebinding deployer --role=deployer --serviceaccount=default:deployer
```
</details>

**Task:** SA `deployer` in `t4` must be able to create and **scale** Deployments in `t4`. Prove it.

<details><summary>Fix</summary>

```bash
SA=system:serviceaccount:t4:deployer
k -n t4 auth can-i create deploy --as=$SA          # no — why?
k -n t4 get rolebinding deployer -o yaml | grep -A3 subjects   # namespace: default ← wrong
k -n t4 delete rolebinding deployer
k -n t4 create rolebinding deployer --role=deployer --serviceaccount=t4:deployer
k -n t4 auth can-i create deploy --as=$SA          # yes
k -n t4 auth can-i patch deployments.apps --subresource=scale --as=$SA   # no → add the subresource
k -n t4 create role deployer --verb=get,list,create,update,patch \
  --resource=deployments.apps,deployments.apps/scale $do | k apply -f -
k -n t4 auth can-i patch deployments.apps --subresource=scale --as=$SA   # yes
k -n t4 scale deploy x --replicas=2 --as=$SA 2>&1 | head -1             # (NotFound, not Forbidden — permission OK)
```
</details>

## Lab 11.5 — DNS is down ⏱ 8 min · ★★★ (CKA)

<details><summary>Break it</summary>

```bash
k -n kube-system scale deploy coredns --replicas=0
```
</details>

**Task:** pods report `bad address` for every Service name. Find and fix it.

<details><summary>Fix</summary>

```bash
k run t --image=busybox:1.36 --rm -it --restart=Never -- nslookup kubernetes.default   # timeout
k -n kube-system get svc kube-dns ; k -n kube-system get ep kube-dns    # no endpoints
k -n kube-system get deploy coredns                                     # 0/0
k -n kube-system scale deploy coredns --replicas=2
```

Variations you should also practise: a broken Corefile (CoreDNS in CrashLoopBackOff — `k -n kube-system logs`), and an egress NetworkPolicy blocking port 53.
</details>

## Lab 11.6 — The scheduler is gone ⏱ 8 min · ★★★ (CKA)

<details><summary>Break it (on the control-plane node)</summary>

```bash
sudo sed -i 's/- kube-scheduler$/- kube-schedulerr/' /etc/kubernetes/manifests/kube-scheduler.yaml
```
</details>

**Task:** new pods stay `Pending`. Fix the cluster.

<details><summary>Fix</summary>

```bash
k run p --image=nginx:1.27 ; k describe po p | tail -3      # no scheduling events at all
k -n kube-system get po | grep scheduler                     # CrashLoopBackOff / RunContainerError
k -n kube-system describe po kube-scheduler-<node> | grep -A3 -i 'state\|message'
# "exec: kube-schedulerr: executable file not found"
sudo vi /etc/kubernetes/manifests/kube-scheduler.yaml        # fix the command
k get po p -w                                                # Running
```
</details>

## Lab 11.7 — API server down ⏱ 10 min · ★★★ (CKA)

<details><summary>Break it (on the control-plane node)</summary>

```bash
sudo cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/apiserver.bak
sudo sed -i 's|--etcd-servers=https://127.0.0.1:2379|--etcd-servers=https://127.0.0.1:2380|' /etc/kubernetes/manifests/kube-apiserver.yaml
```
</details>

**Task:** `kubectl` stopped working. Restore it.

<details><summary>Fix</summary>

```bash
k get no                                     # connection refused
sudo crictl ps -a | grep apiserver           # Exited, restarting
sudo crictl logs $(sudo crictl ps -a --name kube-apiserver -q | head -1) 2>&1 | tail
# "... dial tcp 127.0.0.1:2380 ... connection ... " / handshake errors → wrong etcd port
sudo grep listen-client-urls /etc/kubernetes/manifests/etcd.yaml   # 2379
sudo sed -i 's|127.0.0.1:2380|127.0.0.1:2379|' /etc/kubernetes/manifests/kube-apiserver.yaml
watch sudo crictl ps                         # apiserver Running
k get no
```
</details>

## Lab 11.8 — Node NotReady: kubelet stopped ⏱ 6 min · ★★ (CKA)

<details><summary>Break it (on worker1)</summary>

```bash
sudo systemctl stop kubelet && sudo systemctl disable kubelet
```
</details>

**Task:** `worker1` is `NotReady`. Make it `Ready` and ensure it survives a reboot.

<details><summary>Fix</summary>

```bash
k get no ; k describe no worker1 | grep -A5 Conditions    # "Kubelet stopped posting node status"
ssh worker1
sudo systemctl status kubelet                            # inactive (dead), disabled
sudo systemctl enable --now kubelet
```
</details>

## Lab 11.9 — Node NotReady: broken kubelet config ⏱ 10 min · ★★★ (CKA)

<details><summary>Break it (on worker1)</summary>

```bash
sudo sed -i 's|/etc/kubernetes/pki/ca.crt|/etc/kubernetes/pki/ca-wrong.crt|' /var/lib/kubelet/config.yaml
sudo systemctl restart kubelet
```
</details>

**Task:** fix `worker1`.

<details><summary>Fix</summary>

```bash
ssh worker1
sudo systemctl status kubelet          # activating (auto-restart) / failed
sudo journalctl -u kubelet -n 20 --no-pager
# "unable to load client CA file /etc/kubernetes/pki/ca-wrong.crt: no such file"
sudo grep -n clientCAFile /var/lib/kubelet/config.yaml
sudo sed -i 's|ca-wrong.crt|ca.crt|' /var/lib/kubelet/config.yaml
sudo systemctl restart kubelet
```
</details>

## Lab 11.10 — Node NotReady: container runtime ⏱ 6 min · ★★ (CKA)

<details><summary>Break it (on worker1)</summary>

```bash
sudo systemctl stop containerd
```
</details>

**Task:** fix `worker1`.

<details><summary>Fix</summary>

```bash
sudo journalctl -u kubelet -n 20 --no-pager | grep -i runtime   # container runtime is down / socket
sudo systemctl status containerd
sudo systemctl enable --now containerd
```
</details>

## Lab 11.11 — Mixed bag under time pressure ⏱ 20 min · ★★★

Run `./scripts/break-app.sh` four times (it creates a fresh scenario each time — fix and
`--check` before the next). Track your time per scenario. Target: under 5 minutes each.

---

Cleanup: `k delete ns t1 t2 t3 t4 trouble`; restore VM snapshots.
