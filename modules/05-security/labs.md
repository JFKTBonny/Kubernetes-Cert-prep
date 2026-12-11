# 05 · Security — Labs

Setup: `k create ns lab05 && k config set-context --current --namespace=lab05`

---

## Lab 5.1 — ServiceAccount with least privilege ⏱ 7 min · ★★

1. Create SA `reporter` in `lab05`.
2. It may **get, list, watch** pods and **get** pod logs in `lab05` only. Nothing else.
3. Prove: can list pods ✓, can get pods/log ✓, cannot delete pods ✗, cannot list pods in `default` ✗, cannot list secrets ✗.

<details><summary>Solution</summary>

```bash
k create sa reporter
k create role pod-reader --verb=get,list,watch --resource=pods,pods/log
k create rolebinding reporter-pod-reader --role=pod-reader --serviceaccount=lab05:reporter

SA=system:serviceaccount:lab05:reporter
k auth can-i list pods        --as=$SA -n lab05      # yes
k auth can-i get pods/log     --as=$SA -n lab05      # yes  (pods --subresource=log also works)
k auth can-i delete pods      --as=$SA -n lab05      # no
k auth can-i list pods        --as=$SA -n default    # no
k auth can-i list secrets     --as=$SA -n lab05      # no
```

Strictly, `watch`/`list` on `pods/log` aren't meaningful; granting `get` on `pods/log` is what `kubectl logs` needs.
</details>

## Lab 5.2 — Reuse a ClusterRole in two namespaces ⏱ 6 min · ★★

Group `auditors` must have the built-in `view` permissions in `lab05` and `lab05b`, and
**read nodes** cluster-wide. Nothing else.

<details><summary>Solution</summary>

```bash
k create ns lab05b
k create rolebinding auditors-view -n lab05  --clusterrole=view --group=auditors
k create rolebinding auditors-view -n lab05b --clusterrole=view --group=auditors
k create clusterrole node-reader --verb=get,list,watch --resource=nodes
k create clusterrolebinding auditors-nodes --clusterrole=node-reader --group=auditors

k auth can-i list deploy -n lab05b --as=someone --as-group=auditors   # yes
k auth can-i list deploy -n default --as=someone --as-group=auditors  # no
k auth can-i list nodes --as=someone --as-group=auditors              # yes
```
</details>

## Lab 5.3 — A pod that uses its ServiceAccount ⏱ 8 min · ★★★

Run pod `api-client` (`curlimages/curl:8.10.1`, sleeping) as SA `reporter`. From inside the pod,
call the API to list pods in `lab05` using the mounted token. Then try listing secrets — confirm 403.

<details><summary>Solution</summary>

```bash
k run api-client --image=curlimages/curl:8.10.1 --overrides='{"spec":{"serviceAccountName":"reporter"}}' \
  --command -- sleep 3600
k exec -it api-client -- sh
```

Inside the pod:

```sh
D=/var/run/secrets/kubernetes.io/serviceaccount
TOKEN=$(cat $D/token)
curl -s --cacert $D/ca.crt -H "Authorization: Bearer $TOKEN" \
  https://kubernetes.default.svc/api/v1/namespaces/lab05/pods | head -20
curl -s --cacert $D/ca.crt -H "Authorization: Bearer $TOKEN" \
  https://kubernetes.default.svc/api/v1/namespaces/lab05/secrets     # "code": 403
```

(Writing the pod YAML with `serviceAccountName: reporter` is equally fine — and usually faster than `--overrides`.)
</details>

## Lab 5.4 — Create a user with a certificate ⏱ 12 min · ★★★ (CKA)

Create user `dev1` (group `developers`) with a client certificate approved through the CSR API.
Give the user `edit` in `lab05`. Add a kubeconfig context `dev1` and use it to create a deployment.

<details><summary>Solution</summary>

```bash
openssl genrsa -out dev1.key 2048
openssl req -new -key dev1.key -out dev1.csr -subj "/CN=dev1/O=developers"

cat <<EOF | k apply -f -
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: dev1
spec:
  request: $(base64 -w0 < dev1.csr)
  signerName: kubernetes.io/kube-apiserver-client
  usages: ["client auth"]
EOF

k certificate approve dev1
k get csr dev1 -o jsonpath='{.status.certificate}' | base64 -d > dev1.crt
k create rolebinding dev1-edit -n lab05 --clusterrole=edit --user=dev1

CLUSTER=$(k config view --minify -o jsonpath='{.clusters[0].name}')
k config set-credentials dev1 --client-certificate=dev1.crt --client-key=dev1.key --embed-certs
k config set-context dev1 --cluster=$CLUSTER --user=dev1 --namespace=lab05
k --context=dev1 create deploy hello --image=nginx:1.27
k --context=dev1 get po -n default        # Forbidden
```
</details>

## Lab 5.5 — Security context ⏱ 8 min · ★★

Pod `hardened` (`busybox:1.36`, `sleep 3600`):

- all processes run as UID 1000, GID 3000; volume files owned by group 2000
- no privilege escalation, read-only root filesystem, drop **all** capabilities
- a writable `emptyDir` at `/data`

Prove: `id` output, writing to `/data` works, writing to `/` fails.

<details><summary>Solution</summary>

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: hardened
spec:
  securityContext:
    runAsUser: 1000
    runAsGroup: 3000
    fsGroup: 2000
  containers:
  - name: c
    image: busybox:1.36
    command: [sleep, "3600"]
    securityContext:
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      capabilities:
        drop: ["ALL"]
    volumeMounts:
    - {name: data, mountPath: /data}
  volumes:
  - name: data
    emptyDir: {}
```

```bash
k exec hardened -- id                      # uid=1000 gid=3000 groups=2000,3000
k exec hardened -- sh -c 'touch /data/ok && ls -ln /data'   # group 2000
k exec hardened -- touch /nope             # Read-only file system
```
</details>

## Lab 5.6 — Pod Security Admission ⏱ 10 min · ★★★

1. Namespace `psa` enforces `restricted`.
2. `k create deploy web --image=nginx:1.27 -n psa`. Why are there no pods? Find the message.
3. Fix the Deployment so its pods are admitted and running (hint: `nginxinc/nginx-unprivileged:1.27`).

<details><summary>Solution</summary>

```bash
k create ns psa
k label ns psa pod-security.kubernetes.io/enforce=restricted
k create deploy web --image=nginx:1.27 -n psa      # accepted: enforce only checks Pods
                                                   # (add the warn label to also get a warning here)
k -n psa describe rs | grep -i forbidden           # violates PodSecurity "restricted:latest": ...
```

Fixed pod template:

```yaml
    spec:
      securityContext:
        runAsNonRoot: true
        seccompProfile: {type: RuntimeDefault}
      containers:
      - name: nginx
        image: nginxinc/nginx-unprivileged:1.27
        securityContext:
          allowPrivilegeEscalation: false
          capabilities: {drop: ["ALL"]}
```

`k -n psa edit deploy web` (or apply a fixed file), then `k -n psa get po`.
</details>

## Lab 5.7 — Capability add ⏱ 5 min · ★★

Pod `clock` (`busybox:1.36`) must be able to change the system time (`date -s`) — but
don't make it privileged. Show `date -s` succeeds. (Careful in shared clusters — this
changes the node's clock! Do it in kind or a throwaway VM, or just verify the spec.)

<details><summary>Solution</summary>

```yaml
    securityContext:
      capabilities:
        add: ["SYS_TIME"]
```

That's container-level. Without it, `date -s` fails with "Operation not permitted".
</details>

---

Cleanup: `k delete ns lab05 lab05b psa; k delete clusterrole node-reader; k delete clusterrolebinding auditors-nodes; k delete csr dev1`
