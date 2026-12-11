# 11 · Troubleshooting — A Method, Not a Guess

> **Exam relevance**
> CKA — *Troubleshooting* (**30%**, the largest domain): clusters and nodes, cluster components, resource usage, container output, services and networking.
> CKAD — "Debugging in Kubernetes" (*Observability & Maintenance*, 15%) — sections 1, 2 and 5.

Do this module **last**. It uses everything else.

## What you'll learn

1. A repeatable troubleshooting method
2. Application failures — status → cause → fix
3. Control-plane failures
4. Node and kubelet failures
5. Service and network failures

---

## 1. The method

### Mental model: follow the request down the stack

Every failure is a **broken link in a chain** (module 01 §2). Don't guess — walk the
chain from the symptom downwards, and at each link ask *"what does this component
say about itself?"*

```
1. SCOPE     What exactly is broken? One pod, one service, one node, the whole API?
2. OBSERVE   get -o wide → describe (Events!) → logs (--previous) → events -A
3. LOCATE    Which link? object spec · scheduler · kubelet/runtime · network · control plane
4. HYPOTHESIZE one cause that explains ALL symptoms
5. FIX       the smallest change, at the source (fix the Deployment, not the pod)
6. VERIFY    see it work: Ready, endpoints, curl, auth can-i
```

### Where to look, by layer

| Layer | Tools |
|---|---|
| Objects | `k get -o yaml`, `k describe`, `k get events` |
| Containers | `k logs [--previous]`, `k exec`, `k debug` |
| Scheduler/controllers | `k -n kube-system logs <pod>`, `describe` of the owner (RS/Job) |
| Node | `k describe node`, `ssh node` → `systemctl status kubelet`, `journalctl -u kubelet` |
| Runtime | `crictl ps -a`, `crictl logs`, `systemctl status containerd` |
| Control plane (static pods) | `/etc/kubernetes/manifests/*.yaml`, `crictl`, `/var/log/pods/` |
| Network | temp client pod, `nslookup`, `wget`/`nc`, `k get ep`, `k get netpol`, CNI pods |

## 2. Application failures

| Symptom (`STATUS` / event) | Usual cause | Confirm with | Fix |
|---|---|---|---|
| `Pending`, no node | Insufficient CPU/memory; taints; affinity/nodeSelector; PVC unbound; quota | `describe po` → `FailedScheduling` message | Adjust requests/affinity/tolerations; bind PVC; add nodes |
| `Pending`, no events at all | Scheduler down, or `schedulerName` points to a non-existent scheduler | `k -n kube-system get po`; `spec.schedulerName` | Fix scheduler (§3) / field |
| No pods at all for a Deployment | Quota, PodSecurity, admission webhook | `describe rs` events | Satisfy the policy |
| `ImagePullBackOff` / `ErrImagePull` | Wrong image name/tag, private registry without `imagePullSecrets` | `describe po` → `Failed to pull image ...` | Fix image / add secret |
| `CrashLoopBackOff` | App exits: bad command/args, missing config, failing liveness | `logs --previous`; `describe` → Last State, Exit Code | Fix command, env, probe |
| `OOMKilled` (exit 137) | Memory limit too low | `describe` → Last State Reason | Raise limit / fix leak |
| `CreateContainerConfigError` | Missing ConfigMap/Secret/key; `runAsNonRoot` vs root image | `describe` → message | Create object / fix securityContext |
| `ContainerCreating` (stuck) | Volume can't mount (PVC, Secret), CNI failure | `describe` → `FailedMount`, `FailedCreatePodSandBox` | Fix volume / CNI |
| `Running`, `0/1 READY` | Readiness probe failing | `describe` → `Readiness probe failed` | Fix probe or app |
| `Running`, restarts climbing | Liveness probe failing | `describe` → `Liveness probe failed` | Fix probe (port/path/timing) |
| `Completed` repeatedly in a Deployment | Command exits immediately (wrong image use) | `logs` | Long-running command |
| `Terminating` forever | Finalizer, or node unreachable | `get -o yaml` → `finalizers` | Fix the controller, or `--force --grace-period=0` |
| `Init:CrashLoopBackOff` | Init container failing | `logs <pod> -c <init>` | Fix init container |

Exit codes: **0** success · **1** app error · **126** not executable · **127** command not found · **137** SIGKILL (OOM or killed) · **143** SIGTERM.

## 3. Control-plane failures

Symptoms: `kubectl` errors (`connection refused`, `The connection to the server ... was refused`),
or things silently stop happening (no scheduling, no ReplicaSets).

| Broken component | Symptom |
|---|---|
| kube-apiserver | `kubectl` fails entirely |
| etcd | API server crashes or times out |
| kube-scheduler | New pods stay `Pending` with **no** scheduling events |
| kube-controller-manager | Deployments don't create ReplicaSets/pods; scaling does nothing; no new ServiceAccount tokens; nodes never marked NotReady |

**Workflow on a kubeadm control plane:**

```bash
ssh controlplane
sudo crictl ps -a | grep -E 'apiserver|etcd|scheduler|controller'   # Exited? restarting?
sudo crictl logs <container-id>                                     # the error message
ls /var/log/pods/ ; sudo tail /var/log/pods/kube-system_kube-apiserver-*/kube-apiserver/*.log
sudo journalctl -u kubelet | grep -i -E 'apiserver|static|manifest' | tail   # YAML parse errors show here
sudo vi /etc/kubernetes/manifests/kube-apiserver.yaml                # fix; kubelet restarts it
```

Typical injected faults: a typo in a flag or binary name (`kube-apiserverr`), a wrong
certificate path, a wrong `--etcd-servers` port, an invalid YAML indent, a wrong
hostPath volume. If the manifest has a YAML **syntax** error, there's no container
at all — check the kubelet journal.

`kubectl` not working but the API server is fine? Check the kubeconfig: wrong server
address/port, wrong context, expired or wrong client cert (`k config view`).

## 4. Node and kubelet failures

Symptom: node `NotReady`; pods on it `Unknown`/`Terminating`; new pods avoid it.

```bash
k describe node <n>          # Conditions, last heartbeat, taints (node.kubernetes.io/unreachable…)
ssh <n>
sudo systemctl status kubelet          # active? failed? which config?
sudo journalctl -u kubelet -n 50 --no-pager
sudo systemctl status containerd
```

| kubelet journal says | Cause | Fix |
|---|---|---|
| `inactive (dead)` / `disabled` | Stopped | `systemctl enable --now kubelet` |
| `failed to load Kubelet config file /var/lib/kubelet/config.yaml` | Wrong/broken config path or file | Fix file or drop-in path |
| `unable to load client CA file` / x509 errors | Wrong cert path in `config.yaml` / `kubelet.conf` | Fix path |
| `connection refused` to `<cp>:6443` | Wrong API server address/port in `/etc/kubernetes/kubelet.conf` | Fix server URL |
| `executable file not found` / `exec: "/usr/bin/kubelett"` | Wrong binary path in systemd unit/drop-in | Fix `ExecStart`; `systemctl daemon-reload` |
| `container runtime is down` / runtime socket errors | containerd stopped or wrong endpoint | `systemctl start containerd`; fix `containerRuntimeEndpoint` |
| `running with swap on is not supported` | Swap enabled | `swapoff -a` (and `/etc/fstab`) |
| `cni plugin not initialized` | No/broken CNI | Install/fix CNI; check `/etc/cni/net.d/` |
| Disk/memory pressure conditions | Node resources exhausted | Free space (`crictl rmi --prune`), evicted pods |

**After any change to systemd unit files:** `sudo systemctl daemon-reload && sudo systemctl restart kubelet`.

Where the kubelet's settings come from (in order of how kubeadm wires them):

```bash
systemctl cat kubelet                      # unit + drop-ins (shows ExecStart and env files)
cat /var/lib/kubelet/kubeadm-flags.env     # extra flags
cat /var/lib/kubelet/config.yaml           # KubeletConfiguration
cat /etc/kubernetes/kubelet.conf           # how it reaches the API server
```

## 5. Service and network failures

Work **outside-in** and test each hop:

```
client pod ─(DNS)─► Service name ─► ClusterIP:port ─(kube-proxy)─► endpoints ─► pod:targetPort ─► process
```

```bash
# 1. DNS — does the name resolve?
k run t --image=busybox:1.36 --rm -it --restart=Never -- nslookup web.shop
#    fails → CoreDNS pods running? (k -n kube-system get po -l k8s-app=kube-dns), Corefile OK?, NetworkPolicy blocking UDP/TCP 53?

# 2. Service → endpoints — are there backends?
k -n shop get svc web -o wide ; k -n shop get endpointslices -l kubernetes.io/service-name=web
#    none → selector ≠ pod labels, or pods not Ready

# 3. Endpoint directly — does the pod answer on targetPort?
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://<pod-ip>:<targetPort>
#    fails → wrong targetPort / containerPort, app listening on 127.0.0.1 only, NetworkPolicy

# 4. ClusterIP — does the virtual IP route?
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://<cluster-ip>:<port>
#    pod IP works but ClusterIP doesn't → kube-proxy: k -n kube-system get po -l k8s-app=kube-proxy; logs

# 5. Policies
k get netpol -A
```

Pod-to-pod across nodes fails entirely → CNI pods (`k -n kube-system get po -o wide`),
`/etc/cni/net.d/`, node `Ready` condition.

---

## Exam tips

- **Read the events first.** Most tasks are solved by the first `describe`.
- Fix the **owner**, not the pod: edit the Deployment/DaemonSet, otherwise the controller undoes your fix.
- When the task says "the cluster is broken, fix it", check in this order: `k get no` → `k -n kube-system get po` → kubelet on any NotReady node.
- Keep a backup of any system file before editing: `cp x.yaml /root/x.yaml.bak` (never inside `manifests/`).
- Troubleshooting tasks often have a **write-to-file** part ("write the cause to /opt/x") — don't forget it.

## Common pitfalls

- Restarting things before reading logs — you lose the evidence (`--previous` only keeps one).
- Editing a static pod manifest and running `kubectl apply` on it.
- Forgetting `daemon-reload` after editing a systemd drop-in.
- Concluding "network is broken" when the Service simply has no endpoints.

## Check yourself

1. New pods stay `Pending` and `describe` shows **no events**. Two likely causes?
2. `kubectl` returns "connection refused" on port 6443. First three commands on the control plane?
3. A node is `NotReady`. The kubelet journal says it can't find `/var/lib/kubelet/confg.yaml`. Where's the typo, and what do you run after fixing it?
4. A Service has endpoints, but `wget <clusterIP>` times out while `wget <podIP>:<targetPort>` works. Suspect?
5. Deployment shows `0/3` and there are no pods. Where do you look?

<details><summary>Answers</summary>

1. Scheduler not running, or `schedulerName` set to a scheduler that doesn't exist.
2. `sudo crictl ps -a | grep apiserver`, `sudo crictl logs <id>`, `sudo journalctl -u kubelet | tail` (then inspect the manifest).
3. In the kubelet's systemd drop-in or `kubeadm-flags.env` (`--config=`). After fixing: `systemctl daemon-reload && systemctl restart kubelet`.
4. kube-proxy (or something intercepting Service routing on the node).
5. `k describe rs` (quota, PodSecurity, webhook) — and confirm the controller-manager is running.
</details>

## Docs to bookmark

- Tasks → Monitoring, Logging, and Debugging → Troubleshooting Applications (Debug Pods · Debug Services · Debug Running Pods) · Troubleshooting Clusters
- Reference → Command line tool → crictl (debugging Kubernetes nodes with crictl)

→ **Now do the [labs](labs.md).** Each lab is a *break → diagnose → fix* scenario.
