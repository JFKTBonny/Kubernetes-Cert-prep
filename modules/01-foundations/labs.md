# 01 · Foundations — Labs

**Rules:** set a timer for the target time. Work from memory and `k explain`/`-h`
only. Open the solution after you've finished or the timer ran out.

Difficulty: ★ easy · ★★ exam-typical · ★★★ harder than the exam

Setup: `k create ns lab01 && k config set-context --current --namespace=lab01`

---

## Lab 1.1 — Explore the control plane ⏱ 5 min · ★

1. List every pod in `kube-system` with the node it runs on.
2. Identify which of them are **static pods**. (Hint: look at their names and at `ownerReferences`.)
3. Write the names of all cluster-scoped resource kinds to `~/lab01/cluster-scoped.txt`, one per line.

<details><summary>Solution</summary>

```bash
k -n kube-system get po -o wide

# Static pods are suffixed with the node name and owned by the Node object
k -n kube-system get po -o custom-columns=NAME:.metadata.name,OWNER:.metadata.ownerReferences[0].kind
# OWNER=Node → static pod (etcd, kube-apiserver, kube-controller-manager, kube-scheduler)

mkdir -p ~/lab01
k api-resources --namespaced=false -o name > ~/lab01/cluster-scoped.txt
```

`-o name` prints `kind.group` names, one per line — exactly the format such tasks want.
</details>

## Lab 1.2 — Labels and selectors ⏱ 5 min · ★★

1. Create pods `a`, `b`, `c` (image `nginx:1.27`) with labels:
   `a: app=shop,env=prod` · `b: app=shop,env=dev` · `c: app=blog,env=prod`
2. List only pods that are `app=shop` **and not** `env=dev`.
3. List pods whose `env` is `prod` or `staging`.
4. Change `b`'s env to `prod`, then remove the `env` label from `c`.
5. Show all pods with their labels.

<details><summary>Solution</summary>

```bash
k run a --image=nginx:1.27 -l app=shop,env=prod
k run b --image=nginx:1.27 -l app=shop,env=dev
k run c --image=nginx:1.27 -l app=blog,env=prod

k get po -l 'app=shop,env!=dev'
k get po -l 'env in (prod,staging)'

k label po b env=prod --overwrite
k label po c env-
k get po --show-labels
```
</details>

## Lab 1.3 — Watch reconciliation happen ⏱ 5 min · ★

1. Create a Deployment `recon` with 3 replicas of `nginx:1.27`.
2. In a second terminal, run `k get po -w`.
3. Delete one pod. What happens and which controller did it?
4. Delete the ReplicaSet. What happens?
5. Delete the Deployment with `--cascade=orphan`. What's left?

<details><summary>Solution</summary>

```bash
k create deploy recon --image=nginx:1.27 --replicas=3
k delete po <one-pod>            # ReplicaSet controller creates a replacement immediately
k delete rs -l app=recon         # Deployment controller recreates the ReplicaSet → new pods
k delete deploy recon --cascade=orphan
k get rs,po                      # ReplicaSet and pods remain, now without a Deployment owner
k delete rs -l app=recon         # clean up
```

Lesson: each layer reconciles the layer below. Orphaning breaks the chain from the top.
</details>

## Lab 1.4 — kubeconfig surgery ⏱ 8 min · ★★

1. Show the API server URL of your current context, using only `k config view` and a jsonpath.
2. Create a new context `lab01-ctx` that uses the same cluster and user as your current context but defaults to namespace `lab01`.
3. Switch to it, verify the namespace, then switch back.
4. Write the names of all contexts to `~/lab01/contexts.txt`.

<details><summary>Solution</summary>

```bash
k config view --minify -o jsonpath='{.clusters[0].cluster.server}{"\n"}'

CLUSTER=$(k config view --minify -o jsonpath='{.contexts[0].context.cluster}')
USER=$(k config view --minify -o jsonpath='{.contexts[0].context.user}')
ORIG=$(k config current-context)
k config set-context lab01-ctx --cluster="$CLUSTER" --user="$USER" --namespace=lab01

k config use-context lab01-ctx
k config view --minify -o jsonpath='{..namespace}{"\n"}'
k config use-context "$ORIG"

k config get-contexts -o name > ~/lab01/contexts.txt
```
</details>

## Lab 1.5 — Find a field fast ⏱ 4 min · ★★

Without opening the browser, find the exact field path for:

1. A container's memory **limit**
2. The pod-level setting that makes all containers run as user 1000
3. The Deployment field that controls how many extra pods may be created during a rollout
4. The Service field for session affinity

<details><summary>Solution</summary>

```bash
k explain pod.spec.containers.resources.limits
k explain pod.spec.securityContext.runAsUser
k explain deploy.spec.strategy.rollingUpdate.maxSurge
k explain svc.spec.sessionAffinity
```
</details>

---

Cleanup: `k delete ns lab01`
