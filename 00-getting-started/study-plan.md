# Study Plans

Pick the plan that matches your target. Each assumes **~1–1.5 hours on weekdays and
2–3 hours on one weekend day**. If you already use Kubernetes daily, compress by a
third; if `kubectl` is new to you, add two weeks to the start for module 01.

**Every day, regardless of plan:** 10 minutes of `./scripts/drill.sh`.

**Every module:** read → close → do the labs from memory → check solutions → redo
the ones you got wrong two days later.

---

## Plan A — CKAD in 6 weeks

| Week | Modules | Outcome |
|---|---|---|
| 1 | 00, 01, 12 | Shell set up; fluent with generators; build and tag images |
| 2 | 02 (all), 04 | Multi-container pods, Jobs, rollouts; ConfigMaps and Secrets in your sleep |
| 3 | 03 (resources, quotas), 05 (SAs, RBAC basics, SecurityContext) | Can lock down a pod and size it correctly |
| 4 | 06 (Services, Ingress, NetworkPolicy), 07 (PVC, volumes) | Expose and isolate apps; persistent data |
| 5 | 08, 10 (Helm, Kustomize, CRDs), 02 (blue/green, canary) | Probes, debugging, packaging, deployment strategies |
| 6 | Mock CKAD ×2, killer.sh ×2, redo weak labs | Exam-ready: finish a mock in < 100 min with > 80% |

## Plan B — CKA in 8 weeks

| Week | Modules | Outcome |
|---|---|---|
| 1 | 00, 01, kubeadm lab built (lab-setup Option B) | Know every control-plane component and where its config lives |
| 2 | 02, 04, 03 | Workloads, config, scheduling (affinity, taints, static pods) |
| 3 | 05 (RBAC deep), 09 (install, join, kubeconfig, certs) | Can build a cluster and grant precise access |
| 4 | 09 (upgrade, etcd backup/restore, HA) | Upgrade a cluster and restore etcd without notes |
| 5 | 06 (all incl. Gateway API, CoreDNS) | Debug any "can't reach my service" problem |
| 6 | 07, 10 (Helm, Kustomize, CRDs, CNI/CSI/CRI) | Storage provisioning; install anything with Helm |
| 7 | 11 (all drills), 08 | Troubleshooting method automatic — 30% of the exam |
| 8 | Mock CKA ×2, killer.sh ×2, redo weak labs | Exam-ready |

## Plan C — Both, back to back (11 weeks)

1. Weeks 1–6: **Plan A** → sit **CKAD**.
2. Weeks 7–11: Plan B weeks 3, 4, 5, 7, 8 (you already have the workload skills) → sit **CKA**.

---

## Readiness checklist

You're ready to book when you can, **without notes**:

- [ ] Create a Deployment, expose it, and curl it from a temporary pod — in < 2 min
- [ ] Write a pod with an init container, a sidecar, a shared `emptyDir`, probes, resource requests and a security context
- [ ] Grant a ServiceAccount exactly one permission and prove it with `auth can-i`
- [ ] Write a default-deny NetworkPolicy plus one allow rule, and test both directions
- [ ] Create a PVC that binds and mount it into a pod
- [ ] Roll out a new image, watch it, and roll back to a specific revision
- [ ] Install a Helm chart with custom values; build a Kustomize overlay
- [ ] Find why a pod is `Pending`, `CrashLoopBackOff`, `ImagePullBackOff`, or `CreateContainerConfigError`
- [ ] **(CKA)** Back up and restore etcd
- [ ] **(CKA)** Upgrade a kubeadm control plane and a worker by one minor version
- [ ] **(CKA)** Fix a node that's `NotReady` because kubelet is broken
- [ ] **(CKA)** Fix a broken static control-plane pod manifest
- [ ] Score > 80% on the matching mock exam in this repo, inside the time limit
