# 05 · Security — Who Can Do What, and What Pods May Do

> **Exam relevance**
> CKA — *Cluster Architecture, Installation & Configuration* (25%): manage RBAC. *Workloads & Scheduling*: Pod admission.
> CKAD — *Application Environment, Configuration & Security* (25%): authentication, authorization and admission control; ServiceAccounts; SecurityContexts and capabilities.

## What you'll learn

1. The life of an API request: authentication → authorization → admission
2. Authentication: users, certificates, ServiceAccount tokens
3. RBAC and ServiceAccounts
4. Admission control: plugins, Pod Security Admission, ValidatingAdmissionPolicy
5. SecurityContext and Linux capabilities

---

## 1. The life of an API request

### Mental model: a building with three checkpoints

```
request ──► [1. AuthN]  Who are you?            (certs, tokens, OIDC)      → 401 if unknown
        ──► [2. AuthZ]  Are you allowed?        (RBAC, Node authorizer)    → 403 if denied
        ──► [3. Admission] Should this object be accepted, maybe modified?
               mutating plugins/webhooks → schema validation → validating plugins/webhooks/policies
        ──► persisted to etcd
```

When something is denied, **the error tells you which checkpoint**:
`Unauthorized` (401) = authentication; `forbidden: User "x" cannot ...` = RBAC;
`admission webhook ... denied` / `violates PodSecurity` / `exceeded quota` = admission.

## 2. Authentication

- Kubernetes has **no User objects**. A "user" is whatever name an authenticator
  vouches for — most commonly the **CN** of a client certificate signed by the cluster
  CA, with **O** fields as groups.
- **ServiceAccounts** are real API objects — identities for **processes in pods**.
  Their username is `system:serviceaccount:<namespace>:<name>`.

### Creating a user with a client certificate (CKA)

```bash
openssl genrsa -out jane.key 2048
openssl req -new -key jane.key -out jane.csr -subj "/CN=jane/O=dev-team"
```
```yaml
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: jane
spec:
  request: <base64 -w0 of jane.csr>
  signerName: kubernetes.io/kube-apiserver-client
  usages: ["client auth"]
  expirationSeconds: 86400
```
```bash
k apply -f jane-csr.yaml
k certificate approve jane
k get csr jane -o jsonpath='{.status.certificate}' | base64 -d > jane.crt

k config set-credentials jane --client-certificate=jane.crt --client-key=jane.key --embed-certs
k config set-context jane --cluster=<cluster> --user=jane
```

### ServiceAccount tokens

- Every namespace has a `default` SA; pods use it unless `serviceAccountName` says otherwise.
- Pods get a short-lived, auto-rotating **projected token** at
  `/var/run/secrets/kubernetes.io/serviceaccount/token`.
- Get a token for testing: `k create token builder -n dev --duration=1h`.
- Don't want the token in the pod at all? `automountServiceAccountToken: false`
  (on the pod or the SA).

## 3. RBAC and ServiceAccounts

### Mental model: a sentence

> **Subject** (user, group, SA) **can** **verb** (get, list, create…) **resource** (pods, deployments…) **in scope** (namespace or cluster).

| Object | Defines | Scope |
|---|---|---|
| **Role** | A set of permissions | One namespace |
| **ClusterRole** | A set of permissions | Cluster-wide kinds, or reusable across namespaces |
| **RoleBinding** | Grants a Role **or ClusterRole** to subjects | **Within one namespace** |
| **ClusterRoleBinding** | Grants a ClusterRole to subjects | **All namespaces + cluster-scoped kinds** |

The combination people miss: **RoleBinding → ClusterRole** = "the permissions of this
reusable ClusterRole, but only in this namespace".

RBAC is **additive only** — there are no deny rules.

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: deploy-manager
  namespace: dev
rules:
- apiGroups: ["apps"]              # "" = core group (pods, services, secrets, configmaps...)
  resources: ["deployments", "deployments/scale"]
  verbs: ["get", "list", "watch", "create", "update", "patch"]
- apiGroups: [""]
  resources: ["pods", "pods/log"]  # subresources are separate resources
  verbs: ["get", "list"]
- apiGroups: [""]
  resources: ["configmaps"]
  resourceNames: ["app-cfg"]       # restrict to named objects
  verbs: ["get", "update"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: builder-deploy-manager
  namespace: dev
subjects:
- kind: ServiceAccount
  name: builder
  namespace: dev
- kind: User
  name: jane
  apiGroup: rbac.authorization.k8s.io
roleRef:                            # immutable — delete & recreate to change
  kind: Role
  name: deploy-manager
  apiGroup: rbac.authorization.k8s.io
```

Faster, imperatively:

```bash
k create sa builder -n dev
k create role deploy-manager -n dev --verb=get,list,watch,create,update,patch \
  --resource=deployments.apps,deployments.apps/scale
k create rolebinding builder-deploy-manager -n dev --role=deploy-manager \
  --serviceaccount=dev:builder --user=jane
k create clusterrole node-reader --verb=get,list,watch --resource=nodes
k create clusterrolebinding ops-node-reader --clusterrole=node-reader --group=ops
```

**Always verify** with impersonation:

```bash
k auth can-i create deployments -n dev --as=system:serviceaccount:dev:builder   # yes
k auth can-i delete deployments -n dev --as=system:serviceaccount:dev:builder   # no
k auth can-i list nodes --as=jane --as-group=ops
k auth can-i --list -n dev --as=system:serviceaccount:dev:builder               # everything it can do
```

Find the API group for a resource: `k api-resources | grep -i deploy` → `apps`.

Built-in ClusterRoles worth knowing: `cluster-admin`, `admin`, `edit`, `view`.

### Using a ServiceAccount in a pod

```yaml
spec:
  serviceAccountName: builder       # set at creation; changing it needs a new pod
```

For a Deployment: `k set serviceaccount deploy/web builder` (triggers a rollout).

## 4. Admission control

Admission plugins are compiled into the API server and enabled with
`--enable-admission-plugins` in `/etc/kubernetes/manifests/kube-apiserver.yaml`.
Defaults include `NamespaceLifecycle`, `LimitRanger`, `ServiceAccount`,
`ResourceQuota`, `PodSecurity`, mutating/validating webhooks, and more.

### Pod Security Admission (PSA)

Enforces the **Pod Security Standards** per namespace via labels:

| Level | Allows |
|---|---|
| `privileged` | Everything |
| `baseline` | Blocks known privilege escalations (privileged, hostNetwork, hostPath…) |
| `restricted` | Hardened: must run as non-root, drop ALL capabilities, no privilege escalation, seccomp `RuntimeDefault` |

| Mode | Effect on violation |
|---|---|
| `enforce` | Pod rejected |
| `warn` | Warning shown to the user |
| `audit` | Recorded in audit log |

```bash
k label ns prod pod-security.kubernetes.io/enforce=restricted \
               pod-security.kubernetes.io/warn=restricted
```

Enforcement checks **pods** — a Deployment is accepted, but its ReplicaSet can't
create pods. Look at `k describe rs` events (just like quota).

A pod that passes `restricted`:

```yaml
spec:
  securityContext:
    runAsNonRoot: true
    seccompProfile:
      type: RuntimeDefault
  containers:
  - name: app
    image: nginxinc/nginx-unprivileged:1.27   # listens on 8080 as non-root
    securityContext:
      allowPrivilegeEscalation: false
      capabilities:
        drop: ["ALL"]
```

### ValidatingAdmissionPolicy (GA since v1.30)

In-process validation rules written in **CEL** — no webhook server needed:

```yaml
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata:
  name: max-replicas
spec:
  failurePolicy: Fail
  matchConstraints:
    resourceRules:
    - apiGroups: ["apps"]
      apiVersions: ["v1"]
      operations: ["CREATE", "UPDATE"]
      resources: ["deployments"]
  validations:
  - expression: "object.spec.replicas <= 5"
    message: "replicas must be 5 or fewer"
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata:
  name: max-replicas-binding
spec:
  policyName: max-replicas
  validationActions: ["Deny"]
```

## 5. SecurityContext and capabilities

Two levels — **pod** (applies to all containers; some fields only here) and
**container** (overrides pod-level; some fields only here).

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: secure
spec:
  securityContext:                  # POD level
    runAsUser: 1000                 # UID for all container processes
    runAsGroup: 3000                # primary GID
    fsGroup: 2000                   # group owner of mounted volumes
    runAsNonRoot: true              # refuse to start if the image would run as root
    seccompProfile:
      type: RuntimeDefault
  containers:
  - name: app
    image: busybox:1.36
    command: ['sh', '-c', 'id; sleep 3600']
    securityContext:                # CONTAINER level
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      privileged: false
      capabilities:                 # container-level ONLY
        drop: ["ALL"]
        add: ["NET_BIND_SERVICE"]   # e.g. bind ports < 1024 as non-root
    volumeMounts:
    - {name: tmp, mountPath: /tmp}  # writable scratch space with a read-only root FS
  volumes:
  - name: tmp
    emptyDir: {}
```

| Field | Pod | Container |
|---|:-:|:-:|
| `runAsUser`, `runAsGroup`, `runAsNonRoot`, `seccompProfile`, `seLinuxOptions` | ✓ | ✓ (overrides) |
| `fsGroup`, `supplementalGroups`, `sysctls` | ✓ | — |
| `capabilities`, `privileged`, `allowPrivilegeEscalation`, `readOnlyRootFilesystem` | — | ✓ |

Capabilities are named **without** the `CAP_` prefix: `NET_ADMIN`, `SYS_TIME`, `NET_BIND_SERVICE`.

---

## Commands you must know

```bash
k create sa|role|clusterrole|rolebinding|clusterrolebinding ...
k auth can-i <verb> <resource> [-n ns] --as=<user|system:serviceaccount:ns:sa> [--list]
k create token <sa> [--duration=1h]
k certificate approve|deny <csr>
k set serviceaccount deploy/<d> <sa>
k label ns <ns> pod-security.kubernetes.io/enforce=<level>
k exec <pod> -- id
```

## Exam tips

- RBAC tasks almost always want proof — run `k auth can-i` for each verb the task lists (yes **and** no cases).
- `--resource=deployments.apps` avoids guessing the API group in `k create role`.
- Subresources: `pods/log`, `pods/exec`, `deployments/scale` — needed for `logs`, `exec`, `scale`.
- `--serviceaccount=<namespace>:<name>` — the namespace prefix is mandatory.
- If the task says "the pod must run as user 1000 and no container may escalate", that's `runAsUser` (pod) + `allowPrivilegeEscalation: false` (each container).

## Common pitfalls

- Binding a ClusterRole with a **RoleBinding** and expecting cluster-wide access — it's namespace-limited.
- `roleRef` is immutable — you can't edit a binding to point to another role.
- Putting `capabilities` at pod level — invalid; it's container-level only.
- `runAsNonRoot: true` with an image that runs as root and no `runAsUser` → `CreateContainerConfigError`.
- `readOnlyRootFilesystem: true` on nginx without writable `emptyDir`s for `/var/cache/nginx`, `/var/run` → crash.

## Check yourself

1. User `jane` gets `forbidden` listing pods in `dev`. Which checkpoint, and what do you create?
2. You need the built-in `view` permissions in namespaces `a` and `b` only. What objects?
3. What's the full username of SA `ci` in namespace `tools`?
4. A namespace enforces `restricted`. A Deployment shows 0/3 ready. Where do you find the reason?
5. Pod-level or container-level: `fsGroup`? `capabilities`? `runAsUser`?

<details><summary>Answers</summary>

1. Authorization (RBAC). A Role (or use ClusterRole `view`) + RoleBinding in `dev` for user `jane`.
2. Two RoleBindings (one in `a`, one in `b`) referencing ClusterRole `view`.
3. `system:serviceaccount:tools:ci`.
4. `k describe rs <rs>` events (PodSecurity violation message).
5. Pod only; container only; both.
</details>

## Docs to bookmark

- Reference → API Access Control → Using RBAC Authorization · Admission Controllers · Certificates and Certificate Signing Requests
- Concepts → Security → Pod Security Standards · Pod Security Admission · Service Accounts
- Tasks → Configure Pods and Containers → Configure a Security Context · Configure Service Accounts for Pods

→ **Now do the [labs](labs.md).**
