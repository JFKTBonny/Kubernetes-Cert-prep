# 10 · Packaging & Extensions — Labs

Setup: `k create ns lab10 && k config set-context --current --namespace=lab10`
Requires `helm` on your machine (https://helm.sh/docs/intro/install/).

---

## Lab 10.1 — Helm install with values ⏱ 8 min · ★★

1. Add repo `podinfo` → `https://stefanprodan.github.io/podinfo`.
2. Find the values key for the replica count and for the UI message.
3. Install release `hello` in namespace `apps` (create it) with 2 replicas and message `exam ready`.
4. Verify: pods running, `helm get values` shows only your two values, the app returns your message.

<details><summary>Solution</summary>

```bash
helm repo add podinfo https://stefanprodan.github.io/podinfo && helm repo update
helm show values podinfo/podinfo | grep -n -E 'replicaCount|message'
helm install hello podinfo/podinfo -n apps --create-namespace \
  --set replicaCount=2 --set ui.message="exam ready"
k -n apps get po
helm get values hello -n apps
k -n apps port-forward svc/hello-podinfo 9898:9898 &
curl -s localhost:9898 | grep message; kill %1
```
</details>

## Lab 10.2 — Upgrade, history, rollback ⏱ 6 min · ★★

1. Upgrade `hello` to 3 replicas **keeping** the message.
2. Upgrade again with a bad image tag (`--set image.tag=does-not-exist`).
3. Roll back to the revision with 3 working replicas. Show the history.

<details><summary>Solution</summary>

```bash
helm upgrade hello podinfo/podinfo -n apps --reuse-values --set replicaCount=3
helm upgrade hello podinfo/podinfo -n apps --reuse-values --set image.tag=does-not-exist
k -n apps get po                     # ImagePullBackOff on new pods
helm history hello -n apps           # revision 2 = 3 replicas, good image
helm rollback hello 2 -n apps
helm history hello -n apps           # revision 4: "Rollback to 2"
```
</details>

## Lab 10.3 — Render, don't install ⏱ 4 min · ★

Render the chart with 4 replicas to `~/lab10/rendered.yaml` without touching the cluster.
How many `kind:` documents does it contain?

<details><summary>Solution</summary>

```bash
mkdir -p ~/lab10
helm template preview podinfo/podinfo --set replicaCount=4 > ~/lab10/rendered.yaml
grep -c '^kind:' ~/lab10/rendered.yaml
```
</details>

## Lab 10.4 — Kustomize base and overlays ⏱ 15 min · ★★★

Build this structure under `~/lab10/shop`:

- **base**: Deployment `shop` (`nginx:1.26`, 1 replica, label `app: shop`) and Service `shop` (80).
- **overlays/dev**: namespace `dev`, name prefix `dev-`, image tag `1.27`.
- **overlays/prod**: namespace `prod`, 3 replicas, a ConfigMap `shop-config` generated from literal `MODE=prod` and injected via `envFrom`, plus label `env: prod` on everything.

Render both, apply prod, and show that changing `MODE` triggers a rollout.

<details><summary>Solution</summary>

```bash
mkdir -p ~/lab10/shop/{base,overlays/dev,overlays/prod} && cd ~/lab10/shop
k create deploy shop --image=nginx:1.26 $do > base/deployment.yaml
k create svc clusterip shop --tcp=80:80 $do > base/service.yaml
```

`base/kustomization.yaml`

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- deployment.yaml
- service.yaml
```

`overlays/dev/kustomization.yaml`

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- ../../base
namespace: dev
namePrefix: dev-
images:
- name: nginx
  newTag: "1.27"
```

`overlays/prod/kustomization.yaml`

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- ../../base
namespace: prod
labels:
- pairs:
    env: prod
replicas:
- name: shop
  count: 3
configMapGenerator:
- name: shop-config
  literals:
  - MODE=prod
patches:
- target:
    kind: Deployment
    name: shop
  patch: |-
    - op: add
      path: /spec/template/spec/containers/0/envFrom
      value:
      - configMapRef:
          name: shop-config
```

```bash
kubectl kustomize overlays/dev
kubectl kustomize overlays/prod        # note shop-config-<hash> referenced in envFrom
k create ns prod && k apply -k overlays/prod
sed -i 's/MODE=prod/MODE=production/' overlays/prod/kustomization.yaml
k apply -k overlays/prod && k -n prod rollout status deploy shop    # new hash → new pods
```

The `k create svc clusterip shop` generator gives the Service selector `app: shop`, which matches the Deployment generated with the same name.
</details>

## Lab 10.5 — Write a CRD and a custom resource ⏱ 10 min · ★★★

1. CRD for kind `Website` in group `web.lab.io`, version `v1`, namespaced, short name `ws`.
   Schema: `spec.domain` (string, required), `spec.replicas` (integer, 1–5).
2. Create `Website` `blog` with domain `blog.lab.io` and 2 replicas.
3. Try creating one with `replicas: 9`. What happens?
4. Use `k explain` on your new kind.

<details><summary>Solution</summary>

```yaml
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: websites.web.lab.io
spec:
  group: web.lab.io
  scope: Namespaced
  names: {plural: websites, singular: website, kind: Website, shortNames: [ws]}
  versions:
  - name: v1
    served: true
    storage: true
    schema:
      openAPIV3Schema:
        type: object
        properties:
          spec:
            type: object
            required: [domain]
            properties:
              domain: {type: string}
              replicas: {type: integer, minimum: 1, maximum: 5}
---
apiVersion: web.lab.io/v1
kind: Website
metadata:
  name: blog
spec:
  domain: blog.lab.io
  replicas: 2
```

```bash
k apply -f crd.yaml      # if the CR fails with "no matches for kind", apply again after a second
k get ws
# replicas: 9 → The Website "x" is invalid: spec.replicas: Invalid value: 9: ... should be less than or equal to 5
k explain website.spec
```
</details>

## Lab 10.6 — Install an operator and use its CRDs ⏱ 12 min · ★★★

Install **cert-manager** with Helm (repo `https://charts.jetstack.io`, namespace
`cert-manager`, with its CRDs enabled — find the right value with `helm show values`).
Then:

1. List the CRDs it added, write their names to `~/lab10/cm-crds.txt`.
2. Create a self-signed `ClusterIssuer` named `selfsigned`.
3. Create a `Certificate` in `lab10` for `demo.lab.io` using it; confirm the TLS Secret appears.

<details><summary>Solution</summary>

```bash
helm repo add jetstack https://charts.jetstack.io && helm repo update
helm show values jetstack/cert-manager | grep -n -i -A3 crds     # e.g. crds.enabled
helm install cert-manager jetstack/cert-manager -n cert-manager --create-namespace --set crds.enabled=true
k -n cert-manager get po
k get crd -o name | grep cert-manager.io > ~/lab10/cm-crds.txt
k explain certificate.spec | head -30
```

```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: selfsigned
spec:
  selfSigned: {}
---
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: demo
  namespace: lab10
spec:
  secretName: demo-tls
  dnsNames: [demo.lab.io]
  issuerRef:
    name: selfsigned
    kind: ClusterIssuer
```

```bash
k get certificate demo        # READY True
k get secret demo-tls         # kubernetes.io/tls
```

This is the operator pattern end-to-end: CRDs define `Certificate`; the cert-manager controller reconciles each one into a Secret.
</details>

## Lab 10.7 — Interfaces on a node ⏱ 6 min · ★★ (CKA)

On a node (kind: `docker exec -it <cluster>-worker bash`):

1. Which CRI runtime and socket is the kubelet using?
2. Which CNI config file is active?
3. List running containers with `crictl` and find the kube-proxy container's logs.
4. Which CSI drivers are registered in the cluster?

<details><summary>Solution</summary>

```bash
ps aux | grep kubelet | tr ' ' '\n' | grep -i -E 'container-runtime|config'
grep -i containerRuntimeEndpoint /var/lib/kubelet/config.yaml   # recent versions keep it here
cat /etc/crictl.yaml 2>/dev/null
ls /etc/cni/net.d/ && cat /etc/cni/net.d/*
crictl ps | grep kube-proxy
crictl logs <id> | tail
# from a kubectl machine:
k get csidriver        # empty on kind: its local-path provisioner isn't a CSI driver
k get no -o jsonpath='{.items[*].status.nodeInfo.containerRuntimeVersion}'
```

An empty `csidriver` list is a valid answer — it means no CSI driver is registered. Storage
can still be provisioned dynamically by a non-CSI provisioner (compare `k get sc`).
</details>

---

Cleanup: `helm uninstall hello -n apps; helm uninstall cert-manager -n cert-manager; k delete ns lab10 apps prod dev cert-manager; k delete crd websites.web.lab.io`
