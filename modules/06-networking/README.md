# 06 · Services & Networking

> **Exam relevance**
> CKA — *Services & Networking* (20%): pod connectivity, NetworkPolicies, Service types and endpoints, Gateway API, Ingress, CoreDNS. Also *Troubleshooting services and networking* (30% domain).
> CKAD — *Services & Networking* (20%): NetworkPolicies, Services, Ingress.

## What you'll learn

1. The Kubernetes network model and CNI
2. Services and EndpointSlices
3. DNS and CoreDNS
4. Ingress
5. Gateway API
6. NetworkPolicy

---

## 1. The network model

### Mental model: one flat network

Kubernetes imposes three rules; the **CNI plugin** (Calico, Cilium, Flannel…)
implements them:

1. Every pod gets its **own IP**.
2. Every pod can reach every other pod **directly, without NAT**, across nodes.
3. Agents on a node (kubelet) can reach all pods on that node.

Containers in one pod share an IP and talk over `localhost`.

Pod IPs are ephemeral — that's why **Services** exist. And because the network is flat
and open by default, **NetworkPolicies** exist.

Where things live:

- CNI config: `/etc/cni/net.d/`; CNI binaries: `/opt/cni/bin/`
- Pod CIDR: `kubeadm init --pod-network-cidr`, or `k get no -o jsonpath='{.items[*].spec.podCIDR}'` (when the controller-manager allocates per-node CIDRs)
- Service CIDR: `--service-cluster-ip-range` in the kube-apiserver manifest

Node `NotReady` with "network plugin not ready" / "cni plugin not initialized" → the
CNI isn't installed or is broken.

## 2. Services

### Mental model: a stable front door

A Service gets a **stable virtual IP and DNS name**. Its **selector** continuously
picks ready pods; the EndpointSlice controller lists their IPs; **kube-proxy** on every
node programs rules (iptables or nftables; IPVS on older setups) so traffic to the
Service IP lands on one of them.

```
client ─► web.shop.svc.cluster.local ─► ClusterIP 10.96.12.34:80
                                             │  (kube-proxy rules)
                     ┌───────────────────────┼───────────────────────┐
               10.244.1.5:8080         10.244.2.7:8080         10.244.2.9:8080
               (ready pods with app=web)
```

```yaml
apiVersion: v1
kind: Service
metadata:
  name: web
spec:
  type: ClusterIP             # ClusterIP | NodePort | LoadBalancer | ExternalName
  selector:
    app: web
  ports:
  - name: http
    port: 80                  # the Service's port
    targetPort: 8080          # the container's port (number or named port)
    protocol: TCP
```

| Type | Reachable from | Notes |
|---|---|---|
| **ClusterIP** | Inside the cluster | Default |
| **NodePort** | `<any-node-IP>:<nodePort>` (30000–32767) | Also gets a ClusterIP |
| **LoadBalancer** | External LB from the cloud provider | Also gets NodePort + ClusterIP; `EXTERNAL-IP <pending>` without a cloud/LB controller |
| **ExternalName** | DNS CNAME to an external name | No proxying, no selector |
| **Headless** (`clusterIP: None`) | DNS returns **pod IPs** directly | Used by StatefulSets |

```bash
k expose deploy web --port=80 --target-port=8080                       # ClusterIP
k expose deploy web --name=web-np --port=80 --target-port=8080 --type=NodePort
k create svc nodeport web-np --tcp=80:8080 --node-port=30080           # pick the nodePort
```

`k expose` copies the **workload's selector**. `k create svc` creates selector
`app=<service-name>` — check it matches your pods.

### Endpoints and EndpointSlices

```bash
k get endpointslices -l kubernetes.io/service-name=web
k get ep web          # the legacy Endpoints API — still readable, deprecated in favour of EndpointSlices
k describe svc web    # "Endpoints:" line
```

**Empty endpoints** is the #1 Service bug. Causes: selector doesn't match pod labels,
pods not Ready (failing readiness probe), wrong namespace.

A Service **without a selector** + a manually created EndpointSlice points at
anything (e.g. an external database IP).

## 3. DNS and CoreDNS

| Record | Name |
|---|---|
| Service | `<svc>.<ns>.svc.cluster.local` → ClusterIP (or pod IPs if headless) |
| StatefulSet pod (via headless svc) | `<pod>.<svc>.<ns>.svc.cluster.local` |
| Pod (by IP) | `10-244-1-5.<ns>.pod.cluster.local` |
| SRV for named port | `_http._tcp.<svc>.<ns>.svc.cluster.local` |

From a pod, short names work thanks to search domains in `/etc/resolv.conf`:
same namespace → `web`; other namespace → `web.shop`.

```bash
k run dns --image=busybox:1.36 --rm -it --restart=Never -- nslookup web.shop
k run dns --image=busybox:1.36 --rm -it --restart=Never -- cat /etc/resolv.conf
```

CoreDNS runs as Deployment `coredns` in `kube-system`, behind Service `kube-dns`.
Its configuration is the **Corefile** in ConfigMap `coredns`:

```
.:53 {
    errors
    health
    ready
    kubernetes cluster.local in-addr.arpa ip6.arpa {   # serves cluster records
       pods insecure
       fallthrough in-addr.arpa ip6.arpa
    }
    forward . /etc/resolv.conf                          # upstream for everything else
    cache 30
    loop
    reload                                              # picks up ConfigMap edits
}
```

Example tasks: add a stub domain (`example.internal:53 { forward . 10.0.0.53 }`),
change the upstream, scale CoreDNS, fix a broken Corefile. After editing:
`k -n kube-system rollout restart deploy coredns` (or wait for `reload`).

## 4. Ingress

Ingress = **HTTP(S) routing rules** (host/path → Service). It does nothing without an
**Ingress controller** running in the cluster (which watches Ingresses and configures a
proxy). The `IngressClass` ties an Ingress to a controller.

> The Ingress API is stable and still on the curriculum. Note that the community
> *ingress-nginx* controller was retired by Kubernetes SIG Network in 2026; other
> controllers continue to implement Ingress, and **Gateway API** is the
> forward-looking replacement.

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: shop
spec:
  ingressClassName: nginx             # k get ingressclass
  tls:
  - hosts: [shop.example.com]
    secretName: shop-tls              # kubernetes.io/tls Secret
  rules:
  - host: shop.example.com
    http:
      paths:
      - path: /api
        pathType: Prefix              # Prefix | Exact | ImplementationSpecific
        backend:
          service:
            name: api
            port:
              number: 8080
      - path: /
        pathType: Prefix
        backend:
          service:
            name: web
            port:
              name: http              # named Service port also works
```

```bash
k create ingress shop --class=nginx \
  --rule="shop.example.com/api*=api:8080,tls=shop-tls" \
  --rule="shop.example.com/*=web:80"
# path ending in * → Prefix; without * → Exact
# ",tls=<secret>" on any rule adds that host to spec.tls with the given Secret
k get ingressclass
k describe ing shop          # backends resolve? events from the controller?
curl -H 'Host: shop.example.com' http://<controller-ip-or-node:nodeport>/api
```

## 5. Gateway API

The successor to Ingress: **role-oriented**, more expressive (header matching, traffic
splitting, multiple protocols), and portable across implementations. Its CRDs are
installed separately (`gateway.networking.k8s.io`).

```
GatewayClass  (infra provider: "which controller")       ← cluster-scoped
    └── Gateway  (cluster operator: listeners, ports, TLS) ← "the load balancer"
          └── HTTPRoute (app developer: host/path → Services, weights) ← "the rules"
```

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: web-gw
  namespace: infra
spec:
  gatewayClassName: example-class     # k get gatewayclass
  listeners:
  - name: http
    protocol: HTTP
    port: 80
    allowedRoutes:
      namespaces:
        from: All                     # Same (default) | All | Selector
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: shop
  namespace: shop
spec:
  parentRefs:
  - name: web-gw
    namespace: infra
  hostnames: ["shop.example.com"]
  rules:
  - matches:
    - path:
        type: PathPrefix
        value: /api
    backendRefs:
    - name: api
      port: 8080
  - matches:
    - path: {type: PathPrefix, value: /}
    backendRefs:                      # weighted split = precise canary
    - name: web-v1
      port: 80
      weight: 90
    - name: web-v2
      port: 80
      weight: 10
```

Other useful rule features: header matches, `filters` (`RequestHeaderModifier`,
`RequestRedirect` e.g. HTTP→HTTPS, `URLRewrite`). For TLS, add an `HTTPS` listener
with `tls.certificateRefs` pointing to a TLS Secret.

```bash
k get gatewayclass,gateway,httproute -A
k describe httproute shop        # status.parents[].conditions: Accepted, ResolvedRefs
```

**Ingress → Gateway API migration** is a plausible task: hosts become `hostnames`,
paths become `matches`, backends become `backendRefs`, TLS moves to the Gateway listener.

## 6. NetworkPolicy

### Mental model: default-open, then whitelist

- With **no** policy selecting a pod, all traffic to/from it is allowed.
- As soon as **any** policy selects a pod for a direction (`Ingress`/`Egress`), that
  direction becomes **deny-all except what some policy allows**. Policies are additive.
- Enforced by the CNI. A CNI without NetworkPolicy support silently ignores them.

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: api-allow
  namespace: shop
spec:
  podSelector:                 # which pods this policy protects ({} = all in namespace)
    matchLabels: {app: api}
  policyTypes: [Ingress, Egress]
  ingress:
  - from:
    - podSelector:             # pods with app=web in THIS namespace
        matchLabels: {app: web}
    - namespaceSelector:       # OR any pod in namespaces labelled team=monitoring
        matchLabels: {team: monitoring}
    ports:
    - port: 8080
      protocol: TCP
  egress:
  - to:
    - podSelector:
        matchLabels: {app: db}
    ports:
    - port: 5432
  - to:                        # allow DNS, or name resolution breaks
    - namespaceSelector: {}
      podSelector:
        matchLabels: {k8s-app: kube-dns}
    ports:
    - {port: 53, protocol: UDP}
    - {port: 53, protocol: TCP}
```

### The AND vs OR trap

```yaml
# OR — two list items: (pods app=web in my ns) OR (any pod in ns team=x)
- from:
  - podSelector: {matchLabels: {app: web}}
  - namespaceSelector: {matchLabels: {team: x}}

# AND — one list item with both: pods app=web IN namespaces team=x
- from:
  - podSelector: {matchLabels: {app: web}}
    namespaceSelector: {matchLabels: {team: x}}
```

One dash = one peer. Count the dashes.

Namespaces automatically carry `kubernetes.io/metadata.name=<name>` — use it to
select a namespace by name.

### Standard policies to know by heart

```yaml
# Default deny all ingress and egress in a namespace
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
```

```yaml
# Allow all ingress to selected pods (explicit)
spec:
  podSelector: {matchLabels: {app: web}}
  ingress:
  - {}
```

`ipBlock` with `cidr` and `except` handles external ranges.

---

## Commands you must know

```bash
k expose deploy|po <x> --port --target-port --type --name
k create svc clusterip|nodeport|externalname ...
k get svc,ep,endpointslice -o wide
k create ingress <n> --class=<c> --rule="host/path*=svc:port[,tls=secret]"
k get ingressclass,gatewayclass,gateway,httproute -A
k get netpol; k describe netpol <n>
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://svc.ns:port
k run t --image=busybox:1.36 --rm -it --restart=Never -- nslookup svc.ns
k -n kube-system get cm coredns -o yaml
```

## Exam tips

- Test NetworkPolicies from a **pod with the right labels** in the **right namespace**: `k run t -n x -l app=web --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- -T2 http://api.shop:8080`. Use `-T2` so blocked traffic fails fast.
- `nc -zv -w2 host port` (busybox) tests non-HTTP ports.
- Service has no endpoints? Compare `k get svc x -o jsonpath='{.spec.selector}'` with `k get po --show-labels`.
- The task gives a port number → check whether it means `port`, `targetPort` or `nodePort`.

## Common pitfalls

- Egress default-deny without a DNS allow rule → everything "times out" because names don't resolve.
- `targetPort` pointing at a port the container doesn't listen on → connection refused.
- Ingress `pathType` missing → rejected. `Exact` when you meant `Prefix` → sub-paths 404.
- HTTPRoute in a different namespace from the Gateway, but the listener's `allowedRoutes` is the default `Same` → route not accepted.
- Writing `namespaceSelector` and `podSelector` as two items when you meant AND.

## Check yourself

1. A pod with `app=api` is selected by an Ingress-only policy allowing `app=web`. Can `app=api` make outbound calls?
2. What does `k get svc` show for a LoadBalancer Service in a cluster with no LB provider?
3. Write the DNS name of pod `db-0` of StatefulSet `db` with headless Service `db` in namespace `data`.
4. Canary at exactly 5% regardless of replica counts — which API?
5. Your policy allows ingress from `namespaceSelector: {matchLabels: {name: frontend}}` but nothing gets through. What's the most likely cause?

<details><summary>Answers</summary>

1. Yes — only Ingress is restricted (`policyTypes` doesn't include Egress, and no egress rules imply it).
2. `EXTERNAL-IP <pending>`; it still works as a NodePort/ClusterIP.
3. `db-0.db.data.svc.cluster.local`.
4. Gateway API `HTTPRoute` with `backendRefs` weights (95/5).
5. The namespace doesn't have the label `name=frontend`. Use `kubernetes.io/metadata.name: frontend` or label it.
</details>

## Docs to bookmark

- Concepts → Services, Load Balancing, and Networking → Service · Ingress · Gateway API · Network Policies · DNS for Services and Pods
- Tasks → Administer a Cluster → Customizing DNS Service · Declare Network Policy
- Gateway API site (if allowed in your handbook): gateway-api.sigs.k8s.io → Guides → HTTP routing, Traffic splitting

→ **Now do the [labs](labs.md).**
