# 06 · Services & Networking — Labs

Setup: `k create ns lab06 && k config set-context --current --namespace=lab06`

For labs 6.5–6.6 you need an Ingress controller and a Gateway API implementation.
Any conformant one works — install one with Helm following its quick-start (good
practice for module 10). Without one, you can still create and validate the objects;
they just won't route traffic.

---

## Lab 6.1 — Service types ⏱ 7 min · ★

1. Deployment `echo` (2 replicas, `registry.k8s.io/e2e-test-images/agnhost:2.53`, args `netexec --http-port=8080`).
2. ClusterIP Service `echo` on port 80 → 8080. Curl it from a temporary pod — the `/hostname` path returns the pod name.
3. NodePort Service `echo-np` on nodePort **30080**. Curl it from your machine (kind maps 30080 to localhost with this repo's config).
4. Write the ClusterIP of `echo` to `~/lab06/ip.txt`.

<details><summary>Solution</summary>

```bash
k create deploy echo --image=registry.k8s.io/e2e-test-images/agnhost:2.53 --replicas=2 \
  -- /agnhost netexec --http-port=8080
k expose deploy echo --port=80 --target-port=8080
k run t --image=busybox:1.36 --rm -it --restart=Never -- \
  sh -c 'for i in 1 2 3 4; do wget -qO- http://echo/hostname; echo; done'

k expose deploy echo --name=echo-np --type=NodePort --port=80 --target-port=8080 $do > np.yaml
# add `nodePort: 30080` under the port entry, then:
k apply -f np.yaml
k get ep echo-np
curl localhost:30080/hostname

mkdir -p ~/lab06 && k get svc echo -o jsonpath='{.spec.clusterIP}' > ~/lab06/ip.txt
```

Why not `k create svc nodeport echo-np --tcp=80:8080 --node-port=30080`? It works, but sets the selector to `app=echo-np`, which matches nothing here — you'd have to fix the selector. `k expose` copies the Deployment's selector for you.
</details>

## Lab 6.2 — Fix the broken Service ⏱ 6 min · ★★

```bash
k create deploy shop --image=nginx:1.27
k create svc clusterip shop --tcp=80:8080
```

Requests to `http://shop` fail. Find **all** problems and fix them without recreating the Deployment.

<details><summary>Solution</summary>

```bash
k get ep shop                    # endpoints exist (selector app=shop matches) ...
k describe svc shop              # ... but TargetPort 8080/TCP — nginx listens on 80
k patch svc shop -p '{"spec":{"ports":[{"port":80,"targetPort":80,"protocol":"TCP","name":"80-8080"}]}}'
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://shop
```

Port list patches merge by `port`; keeping the same `name` avoids a duplicate entry. `k edit svc shop` is just as good.
</details>

## Lab 6.3 — DNS ⏱ 6 min · ★★

1. From a pod in namespace `default`, resolve the Service `echo` in `lab06` by short-with-namespace name and by FQDN.
2. Create a headless Service `echo-headless` for the same pods. What does a lookup return now?
3. Print the search domains of a pod in `lab06`.

<details><summary>Solution</summary>

```bash
k -n default run d --image=busybox:1.36 --rm -it --restart=Never -- \
  sh -c 'nslookup echo.lab06; nslookup echo.lab06.svc.cluster.local'

k expose deploy echo --name=echo-headless --port=8080 --cluster-ip=None
k run d --image=busybox:1.36 --rm -it --restart=Never -- nslookup echo-headless   # two pod IPs

k run d --image=busybox:1.36 --rm -it --restart=Never -- cat /etc/resolv.conf
# search lab06.svc.cluster.local svc.cluster.local cluster.local
```
</details>

## Lab 6.4 — CoreDNS custom zone ⏱ 8 min · ★★★ (CKA)

Make every pod resolve names under `corp.internal` via the DNS server `10.0.0.53`
(it doesn't need to exist — verify the config is loaded). Then roll back.

<details><summary>Solution</summary>

```bash
k -n kube-system get cm coredns -o yaml > coredns-backup.yaml
k -n kube-system edit cm coredns
```

Add a server block after the `.:53 { ... }` block:

```
corp.internal:53 {
    errors
    cache 30
    forward . 10.0.0.53
}
```

```bash
k -n kube-system rollout restart deploy coredns
k -n kube-system logs -l k8s-app=kube-dns | tail      # no "plugin/..." errors
k run d --image=busybox:1.36 --rm -it --restart=Never -- nslookup -timeout=2 x.corp.internal
# times out (server unreachable) rather than NXDOMAIN — proves forwarding is configured

k apply -f coredns-backup.yaml && k -n kube-system rollout restart deploy coredns
```

**Always back up** before editing a system ConfigMap — a broken Corefile breaks DNS for the whole cluster.
</details>

## Lab 6.5 — Ingress with two paths ⏱ 8 min · ★★

1. Deployments `api` and `web` (agnhost netexec on 8080, as in 6.1); Services `api:8080` and `web:80→8080`.
2. Ingress `site` (your controller's class) for host `site.local`: `/api` (prefix) → `api:8080`, `/` → `web:80`.
3. Test with `curl -H 'Host: site.local'` against your controller.

<details><summary>Solution</summary>

```bash
for d in api web; do
  k create deploy $d --image=registry.k8s.io/e2e-test-images/agnhost:2.53 -- /agnhost netexec --http-port=8080
done
k expose deploy api --port=8080
k expose deploy web --port=80 --target-port=8080

k get ingressclass
k create ingress site --class=<class> \
  --rule="site.local/api*=api:8080" \
  --rule="site.local/*=web:80"
k describe ing site
curl -H 'Host: site.local' http://<controller-address>/api/hostname     # an api-... pod
curl -H 'Host: site.local' http://<controller-address>/hostname         # a web-... pod
```
</details>

## Lab 6.6 — Gateway API with a weighted split ⏱ 12 min · ★★★ (CKA)

1. Gateway `gw` in `lab06` using your GatewayClass, HTTP listener on port 80.
2. HTTPRoute `site` for host `site.local`: `/api` → `api:8080`; everything else split **80/20** between `web:80` and a new Service `web-v2:80` (create `web-v2` like `web`).
3. Check the route's status conditions, then test.

<details><summary>Solution</summary>

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: gw
spec:
  gatewayClassName: <your-class>
  listeners:
  - name: http
    protocol: HTTP
    port: 80
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: site
spec:
  parentRefs:
  - name: gw
  hostnames: ["site.local"]
  rules:
  - matches:
    - path: {type: PathPrefix, value: /api}
    backendRefs:
    - {name: api, port: 8080}
  - backendRefs:
    - {name: web, port: 80, weight: 80}
    - {name: web-v2, port: 80, weight: 20}
```

```bash
k get gateway gw                         # PROGRAMMED=True, ADDRESS set
k get httproute site -o jsonpath='{.status.parents[0].conditions[*].type}'   # Accepted ResolvedRefs
GW=$(k get gateway gw -o jsonpath='{.status.addresses[0].value}')
for i in $(seq 20); do curl -s -H 'Host: site.local' http://$GW/hostname; echo; done | cut -d- -f1 | sort | uniq -c
```

A rule with no `matches` matches all paths (`PathPrefix /`).
</details>

## Lab 6.7 — NetworkPolicy: lock down a three-tier app ⏱ 15 min · ★★★

Namespace `tiers` with pods (`nginx:1.27`) `frontend` (`tier=frontend`), `backend` (`tier=backend`), `db` (`tier=db`), each exposed by a Service of the same name on port 80.

1. Default-deny all ingress **and** egress in `tiers`.
2. Allow: frontend → backend:80, backend → db:80, and DNS egress for all pods.
3. Prove: frontend→backend ✓, backend→db ✓, frontend→db ✗, db→frontend ✗.

<details><summary>Solution</summary>

```bash
k create ns tiers
for t in frontend backend db; do
  k -n tiers run $t --image=nginx:1.27 -l tier=$t --expose --port=80
done
```

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: default-deny, namespace: tiers}
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-dns, namespace: tiers}
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
  - to:
    - namespaceSelector:
        matchLabels: {kubernetes.io/metadata.name: kube-system}
      podSelector:
        matchLabels: {k8s-app: kube-dns}
    ports:
    - {port: 53, protocol: UDP}
    - {port: 53, protocol: TCP}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: frontend-to-backend, namespace: tiers}
spec:
  podSelector: {matchLabels: {tier: frontend}}
  policyTypes: [Egress]
  egress:
  - to:
    - podSelector: {matchLabels: {tier: backend}}
    ports: [{port: 80}]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: backend-ingress, namespace: tiers}
spec:
  podSelector: {matchLabels: {tier: backend}}
  policyTypes: [Ingress, Egress]
  ingress:
  - from:
    - podSelector: {matchLabels: {tier: frontend}}
    ports: [{port: 80}]
  egress:
  - to:
    - podSelector: {matchLabels: {tier: db}}
    ports: [{port: 80}]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: db-ingress, namespace: tiers}
spec:
  podSelector: {matchLabels: {tier: db}}
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector: {matchLabels: {tier: backend}}
    ports: [{port: 80}]
```

```bash
k -n tiers exec frontend -- curl -s -m2 backend >/dev/null && echo OK || echo BLOCKED   # OK
k -n tiers exec backend  -- curl -s -m2 db      >/dev/null && echo OK || echo BLOCKED   # OK
k -n tiers exec frontend -- curl -s -m2 db      >/dev/null && echo OK || echo BLOCKED   # BLOCKED
k -n tiers exec db       -- curl -s -m2 frontend >/dev/null && echo OK || echo BLOCKED  # BLOCKED
```

Traffic needs **both** sides to allow it: egress from the source **and** ingress to the destination.
</details>

## Lab 6.8 — Cross-namespace policy (AND) ⏱ 6 min · ★★★

In `tiers`, allow ingress to `backend` **also** from pods labelled `role=monitor` **in namespace `ops`** only — not from `role=monitor` pods elsewhere, and not from any pod in `ops`.

<details><summary>Solution</summary>

Add a second `from` entry to `backend-ingress` — one list item with both selectors:

```yaml
  ingress:
  - from:
    - podSelector: {matchLabels: {tier: frontend}}
    - namespaceSelector:
        matchLabels: {kubernetes.io/metadata.name: ops}
      podSelector:
        matchLabels: {role: monitor}
    ports: [{port: 80}]
```

Test: `k create ns ops; k -n ops run m -l role=monitor --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 backend.tiers` → works; same without the label → times out.
</details>

---

Cleanup: `k delete ns lab06 tiers ops`
