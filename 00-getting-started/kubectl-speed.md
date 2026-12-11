# kubectl Speed — The Skill Underneath Every Other Skill

Both exams are **time-limited**. Most candidates who fail *knew* the material but ran
out of time. Speed comes from three habits:

1. **Generate, don't type** — let kubectl write YAML skeletons.
2. **Look up, don't remember** — `kubectl explain` and the docs.
3. **Verify fast** — one command to confirm each task.

---

## 1. Shell setup (first 60 seconds of the exam)

The exam usually has `k` and completion preconfigured. Check, then add only what's missing:

```bash
alias k=kubectl                         # usually present already
complete -o default -F __start_kubectl k   # completion for the alias

export do="--dry-run=client -o yaml"    # k run web --image=nginx $do > web.yaml
export now="--force --grace-period=0"   # k delete pod web $now
```

Vim (the default editor for `kubectl edit`) — put in `~/.vimrc`:

```vim
set expandtab tabstop=2 shiftwidth=2 autoindent
```

This stops tabs (invalid in YAML) and gives 2-space indents. When pasting into vim,
use `:set paste` first, then `:set nopaste`, so auto-indent doesn't mangle the YAML.

[`scripts/exam-shell.sh`](../scripts/exam-shell.sh) sets all of this for your lab.

## 2. Generate YAML with `--dry-run=client -o yaml`

| You need | Generator |
|---|---|
| Pod | `k run web --image=nginx --port=80 --labels=app=web $do` |
| Pod with command | `k run b --image=busybox:1.36 $do --command -- sh -c 'sleep 3600'` |
| Deployment | `k create deploy web --image=nginx --replicas=3 --port=80 $do` |
| Service | `k expose deploy web --port=80 --target-port=8080 --type=NodePort $do` |
| Job | `k create job hello --image=busybox:1.36 $do -- echo hi` |
| CronJob | `k create cronjob tick --image=busybox:1.36 --schedule='*/5 * * * *' $do -- date` |
| ConfigMap | `k create cm cfg --from-literal=MODE=prod --from-file=app.conf $do` |
| Secret | `k create secret generic db --from-literal=PASSWORD=s3cr3t $do` |
| TLS secret | `k create secret tls web-tls --cert=tls.crt --key=tls.key` |
| ServiceAccount | `k create sa builder $do` |
| Role | `k create role pod-reader --verb=get,list,watch --resource=pods $do` |
| RoleBinding | `k create rolebinding rb --role=pod-reader --serviceaccount=dev:builder $do` |
| ClusterRole(Binding) | `k create clusterrole ...` / `k create clusterrolebinding ...` |
| Ingress | `k create ingress web --class=nginx --rule='app.example.com/=web:80' $do` |
| ResourceQuota | `k create quota q --hard=pods=10,requests.cpu=2,limits.memory=4Gi $do` |
| PriorityClass | `k create priorityclass high --value=1000 $do` |
| PodDisruptionBudget | `k create pdb web --selector=app=web --min-available=2 $do` |
| HPA | `k autoscale deploy web --min=2 --max=10 --cpu-percent=70 $do` |

> kubectl evolves: some flags get renamed between releases (e.g. newer `kubectl
> autoscale` versions accept `--cpu=70%`). When unsure, `k <verb> -h` shows the
> examples for *your* version — faster than the docs.

**Things with no generator** (PV, PVC, NetworkPolicy, StorageClass, DaemonSet,
StatefulSet): copy from the docs, or convert a near neighbour — e.g. generate a
Deployment and change `kind: DaemonSet`, then delete `replicas`, `strategy`, `status`.

## 3. Look things up without leaving the terminal

```bash
k explain pod.spec.containers.securityContext          # one level
k explain pod.spec.affinity --recursive | less          # the whole tree
k explain deploy.spec.strategy.rollingUpdate
k api-resources | grep -i netpol                         # short names, API group, namespaced?
k api-resources --namespaced=false                       # cluster-scoped kinds
k <verb> -h                                              # examples for any command
```

`k explain` is often faster than the docs for "what's the field called and where does
it go?" Use the docs when you need a full working example.

## 4. Edit live objects safely

| Situation | Do this |
|---|---|
| Change a mutable field (replicas, image, labels) | `k edit`, `k set image`, `k scale`, `k label`, `k patch` |
| Change an **immutable** Pod field (most of `spec`) | `k get pod x -o yaml > x.yaml` → edit → `k replace --force -f x.yaml` |
| `k edit` rejected your change | kubectl saved it to `/tmp/kubectl-edit-*.yaml` — `k replace --force -f` that file |

## 5. Fast verification

```bash
k get po -o wide                     # node, IP, status at a glance
k get po --show-labels               # did the selector match?
k get ep,endpointslice -l app=web    # does the Service have backends?
k describe po x | tail -20           # events — the "why" of most failures
k logs x -c sidecar --previous       # logs of the crashed container
k auth can-i create deploy --as=system:serviceaccount:dev:builder -n dev
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://web.dev
```

## 6. Output tricks that answer "write X to a file" tasks

```bash
k get po -A --sort-by=.metadata.creationTimestamp
k get po -o custom-columns=NAME:.metadata.name,NODE:.spec.nodeName
k get po -o jsonpath='{.items[*].metadata.name}'
k get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.nodeInfo.kubeletVersion}{"\n"}{end}'
k top po -A --sort-by=cpu | head -5         # needs metrics-server
k get events -A --sort-by=.lastTimestamp | tail
```

## 7. Context discipline

```bash
k config get-contexts
k config use-context <ctx>                       # run the command given in each task
k config set-context --current --namespace=dev   # then forget about -n
k config view --minify | grep namespace          # where am I?
```

**Habit:** after switching namespace for a task, switch it back (or always use `-n`).
A wrong default namespace is a classic way to lose an easy task.

## Drill it

Run `./scripts/drill.sh` daily — it prints a random one-line task and times you.
Target: most generator tasks in under 30 seconds.
