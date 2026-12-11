# 10 · Packaging & Extensions — Helm, Kustomize, CRDs, Operators, Interfaces

> **Exam relevance**
> CKA — *Cluster Architecture, Installation & Configuration* (25%): Helm and Kustomize to install cluster components; extension interfaces (CNI, CSI, CRI); CRDs and operators.
> CKAD — *Application Deployment* (20%): Helm, Kustomize. *Application Environment, Configuration & Security* (25%): discover and use CRDs and Operators.

## What you'll learn

1. Helm — install, configure, upgrade, roll back packages
2. Kustomize — patch YAML without templates
3. CRDs and Operators
4. Extension interfaces: CRI, CNI, CSI

---

## 1. Helm

### Mental model: a package manager with templates

| Term | Means |
|---|---|
| **Chart** | A package: templates + default `values.yaml` |
| **Values** | Inputs that fill the templates (`--set`, `-f values.yaml`) |
| **Release** | One installed instance of a chart, with a name, in a namespace |
| **Revision** | Each install/upgrade/rollback of a release |
| **Repository** | Where charts are published (HTTP index or OCI registry) |

Helm renders templates with your values and applies the result to the cluster. It
stores release history as Secrets in the release's namespace.

Examples use **podinfo**, a small demo app with a well-maintained public chart.

```bash
# Find and inspect
helm repo add podinfo https://stefanprodan.github.io/podinfo
helm repo update
helm search repo podinfo                     # in added repos
helm search repo podinfo/podinfo --versions  # all chart versions
helm show values podinfo/podinfo | less      # what can I configure?
helm show chart podinfo/podinfo

# Install
helm install web podinfo/podinfo -n web --create-namespace \
  --set replicaCount=2 --set ui.message="hello" --version <chart-version>
helm install web podinfo/podinfo -f my-values.yaml               # values from a file
helm install web oci://ghcr.io/stefanprodan/charts/podinfo       # same chart from an OCI registry

# Inspect releases
helm list -A                                # all releases, all namespaces
helm status web -n web
helm get values web -n web                  # user-supplied values  (--all for everything)
helm get manifest web -n web                # what was applied
helm history web -n web

# Change
helm upgrade web podinfo/podinfo -n web --set replicaCount=3 --reuse-values
helm upgrade --install web podinfo/podinfo -n web    # install if missing
helm rollback web 1 -n web
helm uninstall web -n web

# Render without installing
helm template web podinfo/podinfo --set replicaCount=2 > rendered.yaml
helm install web podinfo/podinfo -n web --dry-run    # renders and validates; nothing installed
```

> Helm 4 was released in late 2025; the everyday commands above are the same in Helm 3
> and 4. Use whatever `helm` the exam environment provides — `helm version` tells you.

**Exam tips:** the namespace flag applies to Helm too (`-n`). `helm list` without
`-A` only shows the current namespace — releases "disappear" otherwise. Values keys
are chart-specific: always `helm show values` and search (`/replica` in `less`).

## 2. Kustomize

### Mental model: layers of patches over plain YAML

No templating language — you keep **valid YAML** in a `base/` and describe
per-environment changes as **overlays**. Built into kubectl (`-k`).

```
app/
├── base/
│   ├── kustomization.yaml
│   ├── deployment.yaml
│   └── service.yaml
└── overlays/
    ├── dev/kustomization.yaml
    └── prod/
        ├── kustomization.yaml
        └── replicas-patch.yaml
```

`base/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- deployment.yaml
- service.yaml
labels:
- pairs:
    app.kubernetes.io/name: shop
  includeSelectors: true        # also add to selectors (like the older commonLabels)
```

`overlays/prod/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- ../../base
namespace: prod                 # set namespace on everything
namePrefix: prod-               # prod-shop, prod-shop-svc...
images:
- name: nginx                   # change image tag without touching the base
  newTag: "1.27"
replicas:
- name: shop
  count: 5
configMapGenerator:             # generates a ConfigMap with a content-hash suffix
- name: shop-config
  literals:
  - MODE=production
patches:
- path: replicas-patch.yaml     # strategic merge patch file
- target:                       # JSON6902 patch, inline
    kind: Deployment
    name: shop
  patch: |-
    - op: add
      path: /spec/template/spec/containers/0/env
      value: [{name: TIER, value: prod}]
```

```bash
kubectl kustomize overlays/prod          # render to stdout — always look before applying
kubectl apply -k overlays/prod
kubectl delete -k overlays/prod
kubectl diff -k overlays/prod
```

**Why the hash suffix on generated ConfigMaps?** Changing a literal changes the name
(`shop-config-7g2c9k`), and Kustomize rewrites references in the Deployment — so the
Deployment's pod template changes and **pods roll automatically**.

Older fields you'll still see: `commonLabels` (deprecated → `labels`),
`patchesStrategicMerge` / `patchesJson6902` (deprecated → `patches`), `bases` (→ `resources`).

## 3. CRDs and Operators

### Mental model: teach the API a new noun, then hire someone to act on it

- A **CustomResourceDefinition (CRD)** adds a new resource type to the API server
  (`kind: Backup`), with a schema. After that, `kubectl get backups` just works.
- A **custom resource (CR)** is an instance of it.
- On its own, a CR is just data in etcd. An **Operator** is a controller (usually a
  Deployment) that watches those CRs and **reconciles** real things — exactly like
  built-in controllers do for Deployments.

```yaml
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: backups.stable.example.com      # <plural>.<group> — required format
spec:
  group: stable.example.com
  scope: Namespaced                     # or Cluster
  names:
    plural: backups
    singular: backup
    kind: Backup
    shortNames: [bk]
  versions:
  - name: v1
    served: true
    storage: true                       # exactly one version stores data
    schema:
      openAPIV3Schema:
        type: object
        properties:
          spec:
            type: object
            required: [schedule]
            properties:
              schedule: {type: string}
              retentionDays: {type: integer, minimum: 1}
---
apiVersion: stable.example.com/v1
kind: Backup
metadata:
  name: nightly
spec:
  schedule: "0 3 * * *"
  retentionDays: 7
```

```bash
k get crd
k get crd backups.stable.example.com -o yaml
k api-resources --api-group=stable.example.com
k explain backup.spec                 # works when the CRD has a schema
k get bk -A
```

Installing an operator is usually: apply its CRDs, then its controller (often via
Helm). Example tasks: "install operator X with Helm and create a CR of kind Y";
"list all CRDs from group Z and write them to a file"; "find which fields a CR needs".

## 4. Extension interfaces — CRI, CNI, CSI

Kubernetes doesn't implement containers, networking or storage itself; it defines
**interfaces** and lets plugins implement them.

| Interface | Kubernetes side | Plugin examples | Where to look on a node |
|---|---|---|---|
| **CRI** — Container Runtime Interface | kubelet calls the runtime over gRPC | containerd, CRI-O | `crictl` (config `/etc/crictl.yaml`), runtime socket e.g. `unix:///run/containerd/containerd.sock`, `systemctl status containerd` |
| **CNI** — Container Network Interface | runtime calls CNI binaries when a pod sandbox is created | Calico, Cilium, Flannel | `/etc/cni/net.d/` (config), `/opt/cni/bin/` (binaries), CNI DaemonSet in `kube-system` |
| **CSI** — Container Storage Interface | external-provisioner/attacher sidecars + kubelet call the driver | AWS EBS, GCE PD, Ceph, local-path… | `k get csidriver`, `k get csinode`, driver pods (controller Deployment + node DaemonSet) |

Other extension points worth naming: **admission webhooks** and **ValidatingAdmissionPolicy** (module 05), the **aggregation layer** (`k get apiservices` — metrics-server uses it), **device plugins** (GPUs), **scheduler plugins**.

`crictl` cheat sheet (CKA troubleshooting when the API is down):

```bash
sudo crictl ps -a                       # containers (including exited)
sudo crictl pods                        # pod sandboxes
sudo crictl logs <id>
sudo crictl inspect <id> | less
sudo crictl images ; sudo crictl rmi <img>
```

---

## Commands you must know

```bash
helm repo add|update ; helm search repo ; helm show values
helm install|upgrade [--install]|rollback|uninstall|list -A|history|get values|template
kubectl kustomize <dir> ; kubectl apply|delete|diff -k <dir>
k get crd ; k api-resources --api-group=<g> ; k explain <kind>
k get csidriver,sc ; crictl ps|pods|logs
```

## Exam tips

- Helm task with a specific chart version? `--version`. With a specific namespace? `-n` **and** `--create-namespace` if it doesn't exist.
- Kustomize: render with `kubectl kustomize` before applying — catches wrong paths and patches instantly.
- "Which CRDs belong to operator X?" → `k get crd | grep <group>` or `k api-resources --api-group=<group> -o name`.

## Common pitfalls

- `helm upgrade` without `--reuse-values` (or `-f`) → resets values you set earlier to chart defaults.
- Kustomize `resources:` paths are **relative to the kustomization file**.
- CRD `metadata.name` not equal to `<plural>.<group>` → rejected.
- Creating a CR before its CRD is `Established` → `no matches for kind`.

## Check yourself

1. Where does Helm store release history?
2. Why does a `configMapGenerator` cause pods to restart when values change?
3. A CR exists but nothing happens. What's missing?
4. Which interface does the kubelet use to talk to containerd? Which configures pod networking?
5. Show the values you set when installing release `web` in namespace `shop`.

<details><summary>Answers</summary>

1. In Secrets (type `helm.sh/release.v1`) in the release's namespace.
2. The generated name includes a content hash; the Deployment's reference changes → new pod template → rollout.
3. The operator/controller that reconciles that kind (or it's failing — check its logs).
4. CRI; CNI.
5. `helm get values web -n shop`.
</details>

## Docs to bookmark

- Helm docs (allowed per handbook): helm.sh/docs → Using Helm · Helm commands
- Tasks → Manage Kubernetes Objects → Declarative Management of Kubernetes Objects Using Kustomize
- Tasks → Extend Kubernetes → Use Custom Resources → Extend the Kubernetes API with CustomResourceDefinitions
- Concepts → Extending Kubernetes → Operator pattern · Compute, Storage, and Networking Extensions

→ **Now do the [labs](labs.md).**
