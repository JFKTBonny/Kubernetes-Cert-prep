# 04 · Configuration — ConfigMaps, Secrets, and Getting Data into Pods

> **Exam relevance**
> CKA — *Workloads & Scheduling* (15%): use ConfigMaps and Secrets to configure applications.
> CKAD — *Application Environment, Configuration & Security* (25%): understand ConfigMaps; create and consume Secrets.

## What you'll learn

1. ConfigMaps
2. Secrets — and what "secret" really means
3. The four ways to consume them, and how updates propagate
4. The Downward API

---

## Mental model: separate the "what" from the "where"

The **image** is the same in dev and prod. **Configuration** varies by environment.
ConfigMaps (non-sensitive) and Secrets (sensitive) hold that configuration as
key/value pairs, and the pod spec decides **how** each value reaches the process:
as an environment variable or as a file.

```
ConfigMap / Secret ──► env:            (single key → one variable)
                   ──► envFrom:        (all keys → variables)
                   ──► volume mount    (each key → a file)
                   ──► projected vol.  (several sources → one directory)
```

## 1. ConfigMaps

```bash
k create cm app-cfg --from-literal=MODE=prod --from-literal=LOG_LEVEL=info
k create cm nginx-conf --from-file=nginx.conf                 # key = filename
k create cm nginx-conf --from-file=default.conf=my-site.conf  # key = custom name
k create cm env-cfg --from-env-file=app.env                   # KEY=VALUE lines → keys
k create cm dir-cfg --from-file=./config/                     # every file in the dir
```

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-cfg
data:
  MODE: prod
  LOG_LEVEL: info
  app.properties: |
    cache.size=256
    feature.x=true
```

Max size is 1 MiB. `immutable: true` stops edits (and reduces API server watch load).

## 2. Secrets

```bash
k create secret generic db-cred --from-literal=USER=app --from-literal=PASSWORD='p@ss w0rd'
k create secret generic tls-files --from-file=./certs/
k create secret tls web-tls --cert=tls.crt --key=tls.key
k create secret docker-registry regcred --docker-server=registry.example.com \
  --docker-username=me --docker-password=xxx
```

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: db-cred
type: Opaque
stringData:          # plain text in — the API server stores it base64-encoded in .data
  USER: app
  PASSWORD: "p@ss w0rd"
```

### What "secret" really means

- `data` values are **base64-encoded, not encrypted**. Anyone who can `get` the Secret can read it.
- Protection comes from: **RBAC** (restrict `get/list` on secrets), **encryption at rest**
  in etcd (an API server `--encryption-provider-config`), and mounting only what each pod needs.
- Secrets are mounted into pods on **tmpfs** (memory), not written to node disk.

```bash
k get secret db-cred -o jsonpath='{.data.PASSWORD}' | base64 -d; echo
echo -n 'p@ss w0rd' | base64            # -n! otherwise you encode a trailing newline
```

### Using a registry Secret

```yaml
spec:
  imagePullSecrets:
  - name: regcred
```

(Or attach it to the ServiceAccount: `k patch sa default -p '{"imagePullSecrets":[{"name":"regcred"}]}'`.)

## 3. Consuming configuration

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: app
spec:
  containers:
  - name: app
    image: busybox:1.36
    command: ['sh', '-c', 'env; ls /etc/app /etc/secret; sleep 3600']
    env:
    - name: MODE                       # 1) one key → one variable
      valueFrom:
        configMapKeyRef:
          name: app-cfg
          key: MODE
    - name: DB_PASSWORD
      valueFrom:
        secretKeyRef:
          name: db-cred
          key: PASSWORD
          optional: false              # pod won't start if missing (CreateContainerConfigError)
    envFrom:                           # 2) all keys → variables
    - configMapRef:
        name: app-cfg
      prefix: CFG_                     # optional: CFG_MODE, CFG_LOG_LEVEL...
    - secretRef:
        name: db-cred
    volumeMounts:
    - name: cfg                        # 3) keys → files
      mountPath: /etc/app
      readOnly: true
    - name: secret
      mountPath: /etc/secret
      readOnly: true
    - name: one-file                   # mount ONE key as ONE file, without hiding the directory
      mountPath: /opt/conf/app.properties
      subPath: app.properties
  volumes:
  - name: cfg
    configMap:
      name: app-cfg
      items:                           # optional: pick keys and rename files
      - key: app.properties
        path: application.properties
  - name: secret
    secret:
      secretName: db-cred              # note: secretName, not name
      defaultMode: 0400
  - name: one-file
    configMap:
      name: app-cfg
```

### How updates propagate — a favourite exam trap

| Consumption | Sees updates to the ConfigMap/Secret? |
|---|---|
| `env` / `envFrom` | **No** — only at container start. Restart: `k rollout restart deploy/x` |
| Volume mount | **Yes**, eventually (kubelet sync, typically within a minute) |
| Volume with `subPath` | **No** |

The application must still re-read the file to notice — Kubernetes only updates the file.

### Projected volumes — several sources in one directory

```yaml
volumes:
- name: all-config
  projected:
    sources:
    - configMap: {name: app-cfg}
    - secret: {name: db-cred}
    - downwardAPI:
        items:
        - path: labels
          fieldRef: {fieldPath: metadata.labels}
    - serviceAccountToken:
        path: token
        expirationSeconds: 3600
        audience: vault
```

## 4. Downward API — let the pod know about itself

```yaml
env:
- name: POD_NAME
  valueFrom:
    fieldRef: {fieldPath: metadata.name}
- name: POD_IP
  valueFrom:
    fieldRef: {fieldPath: status.podIP}
- name: NODE_NAME
  valueFrom:
    fieldRef: {fieldPath: spec.nodeName}
- name: MEM_LIMIT
  valueFrom:
    resourceFieldRef:
      containerName: app
      resource: limits.memory
```

---

## Commands you must know

```bash
k create cm <n> --from-literal=K=V --from-file=[key=]path --from-env-file=f
k create secret generic|tls|docker-registry ...
k get secret <s> -o jsonpath='{.data.KEY}' | base64 -d
k set env deploy/<d> --from=configmap/<cm>          # quick envFrom-like injection
k set env deploy/<d> KEY=value
k exec <pod> -- env | grep KEY
k exec <pod> -- cat /etc/app/<file>
```

## Exam tips

- `k set env deploy/web --from=secret/db-cred` adds all keys as `valueFrom` env vars in one command.
- If the task says "mount the Secret **as a volume** at /x", it wants files, not env vars — the grader checks.
- Copy key names from the task. `DB_PASSWORD` ≠ `DB_PASS`.
- `stringData` in YAML saves you from base64 entirely.

## Common pitfalls

- `CreateContainerConfigError` → a referenced ConfigMap/Secret or **key** doesn't exist (check `k describe po`).
- Mounting a volume over a directory **hides** the image's original files there. Use `subPath` or `items` for a single file.
- `secret.name` instead of `secret.secretName` in a volume.
- Encoding with `echo` without `-n`, leaving a newline inside the value.
- Expecting env vars to change after editing the ConfigMap.

## Check yourself

1. You update a ConfigMap consumed via `envFrom`. What must happen for the app to see it?
2. Is a Secret encrypted? What protects it?
3. You need `/etc/nginx/conf.d/site.conf` from a ConfigMap without hiding the other files in `conf.d`. How?
4. A pod is in `CreateContainerConfigError`. Most likely cause?
5. Which Secret type do you use for pulling images from a private registry?

<details><summary>Answers</summary>

1. The container must restart (e.g. `k rollout restart deploy/<d>`).
2. Base64-encoded only. RBAC, encryption at rest in etcd, and least-privilege mounting protect it.
3. `subPath: site.conf` on the volumeMount with `mountPath: /etc/nginx/conf.d/site.conf`.
4. Referenced ConfigMap/Secret or key missing.
5. `kubernetes.io/dockerconfigjson` (`k create secret docker-registry`).
</details>

## Docs to bookmark

- Concepts → Configuration → ConfigMaps · Secrets
- Tasks → Configure Pods and Containers → Configure a Pod to Use a ConfigMap
- Tasks → Inject Data Into Applications → Distribute Credentials Securely Using Secrets · Expose Pod Information Through Environment Variables

→ **Now do the [labs](labs.md).**
