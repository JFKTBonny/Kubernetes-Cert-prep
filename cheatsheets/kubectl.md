# kubectl Cheat Sheet — Organised by Intent

`k` = `kubectl` · `$do` = `--dry-run=client -o yaml` · `$now` = `--force --grace-period=0`

## Where am I?

```bash
k config get-contexts ; k config current-context
k config use-context <ctx>
k config set-context --current --namespace=<ns>
k get ns ; k get no -o wide
k api-resources [--namespaced=false] [--api-group=<g>] ; k api-versions
k explain <kind>.<path> [--recursive]
```

## Create (generators)

```bash
k run <p> --image=<i> [--port=80] [-l k=v] [--env=K=V] [--restart=Never] $do [--command] -- <cmd>
k create deploy <d> --image=<i> [--replicas=N] [--port=80] $do [-- <cmd>]
k create job <j> --image=<i> $do -- <cmd>
k create job <j> --from=cronjob/<cj>
k create cronjob <cj> --image=<i> --schedule='*/5 * * * *' $do -- <cmd>
k create cm <cm> --from-literal=K=V --from-file=[key=]path --from-env-file=f
k create secret generic <s> --from-literal=K=V | tls <s> --cert --key | docker-registry <s> --docker-server ...
k create sa <sa>
k create role <r> --verb=get,list --resource=pods[,deployments.apps] [--resource-name=x]
k create clusterrole <r> --verb=... --resource=...
k create rolebinding <rb> --role=<r>|--clusterrole=<cr> --user=u --group=g --serviceaccount=ns:sa
k create clusterrolebinding <crb> --clusterrole=<cr> --user|--group|--serviceaccount
k create quota <q> --hard=pods=10,requests.cpu=2,requests.memory=4Gi
k create priorityclass <pc> --value=1000 [--global-default=false] [--description=...]
k create pdb <pdb> --selector=app=x --min-available=2|--max-unavailable=1
k create ingress <i> --class=<c> --rule="host/path*=svc:port[,tls=secret]"
k create token <sa> [--duration=1h]
k expose deploy|po|svc <x> --port=80 [--target-port=8080] [--type=NodePort] [--name=n] [--selector=k=v]
k create svc clusterip|nodeport|loadbalancer|externalname <s> --tcp=80:8080 [--node-port=30080]
k autoscale deploy <d> --min=2 --max=10 --cpu-percent=70
```

## Change

```bash
k apply -f f.yaml | -k dir/
k replace --force -f f.yaml               # recreate (immutable fields)
k edit <kind> <name>
k patch <kind> <name> -p '{"spec":{...}}'                       # strategic merge
k patch <kind> <name> --type=json -p='[{"op":"replace","path":"/spec/x","value":1}]'
k set image deploy/<d> <container>=<image>
k set resources deploy/<d> --requests=cpu=100m,memory=64Mi --limits=...
k set env deploy/<d> K=V | --from=configmap/<cm> | --from=secret/<s>
k set serviceaccount deploy/<d> <sa>
k scale deploy/<d> --replicas=N
k label <kind> <n> k=v [--overwrite] ; k label <kind> <n> k-
k annotate <kind> <n> k=v
k taint no <n> k=v:NoSchedule ; k taint no <n> k=v:NoSchedule-
k cordon|uncordon <n> ; k drain <n> --ignore-daemonsets --delete-emptydir-data [--force]
```

## Rollouts

```bash
k rollout status|history|pause|resume|restart deploy/<d>
k rollout history deploy/<d> --revision=N
k rollout undo deploy/<d> [--to-revision=N]
k annotate deploy/<d> kubernetes.io/change-cause="..."
```

## Inspect

```bash
k get <kind> [-o wide|yaml|json|name] [-A] [-l sel] [--show-labels] [-w]
k get po --field-selector status.phase!=Running
k get po --sort-by=.metadata.creationTimestamp
k get po -o custom-columns=NAME:.metadata.name,NODE:.spec.nodeName,IP:.status.podIP
k get po -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.containers[*].image}{"\n"}{end}'
k describe <kind> <name>
k get events [-A] --sort-by=.lastTimestamp [--field-selector type=Warning]
k top no|po [--containers] [--sort-by=cpu|memory] [-A]
```

## Debug

```bash
k logs <p> [-c c] [--previous] [-f] [--tail=N] [--since=5m] [--timestamps] [--all-containers]
k logs -l app=x --prefix ; k logs deploy/<d>
k exec -it <p> [-c c] -- sh ; k exec <p> -- env
k debug -it <p> --image=busybox:1.36 --target=<c>
k debug <p> -it --copy-to=<p>-dbg --image=busybox:1.36 --share-processes
k debug node/<n> -it --image=busybox:1.36
k port-forward svc/<s>|pod/<p> <local>:<remote>
k cp <p>:/path ./local
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://svc.ns:port
k run t --image=busybox:1.36 --rm -it --restart=Never -- nslookup svc.ns
k auth can-i <verb> <resource> [--subresource=x] [-n ns] --as=<user|system:serviceaccount:ns:sa> [--list]
k apply --dry-run=server -f f.yaml
```

## Delete

```bash
k delete <kind> <name> [$now] [--cascade=orphan]
k delete po -l app=x
k delete -f f.yaml | -k dir/
```

## JSONPath quick reference

| Want | Expression |
|---|---|
| One field | `{.metadata.name}` |
| All items | `{.items[*].metadata.name}` |
| Index | `{.items[0].spec.nodeName}` |
| Filter | `{.items[?(@.status.phase=="Running")].metadata.name}` |
| Map key with dots | `{.metadata.labels.app\.kubernetes\.io/name}` |
| Loop with newlines | `{range .items[*]}{.metadata.name}{"\n"}{end}` |

## Node-side (CKA)

```bash
systemctl status|restart|enable --now kubelet|containerd ; systemctl daemon-reload
journalctl -u kubelet [-f] [-n 50] [--no-pager]
crictl ps -a | pods | logs <id> | inspect <id> | images | rmi --prune
ls /etc/kubernetes/manifests ; cat /var/lib/kubelet/config.yaml ; systemctl cat kubelet
kubeadm token create --print-join-command ; kubeadm certs check-expiration
kubeadm upgrade plan|apply vX.Y.Z|node
ETCDCTL_API=3 etcdctl --endpoints=... --cacert --cert --key snapshot save f.db
etcdutl snapshot restore f.db --data-dir /var/lib/etcd-new
```

## Helm & Kustomize

```bash
helm repo add <n> <url> ; helm repo update ; helm search repo <x> [--versions]
helm show values <chart> ; helm template <rel> <chart> [--set ...]
helm install <rel> <chart> -n <ns> [--create-namespace] [--set k=v] [-f v.yaml] [--version x]
helm upgrade [--install] <rel> <chart> [--reuse-values] ; helm rollback <rel> <rev>
helm list -A ; helm history <rel> ; helm get values|manifest <rel> ; helm uninstall <rel>
kubectl kustomize <dir> ; kubectl apply|diff|delete -k <dir>
```
