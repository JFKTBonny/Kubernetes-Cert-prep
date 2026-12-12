# Kubernetes Certification Prep — CKA & CKAD

A hands-on study repository for the **Certified Kubernetes Administrator (CKA)** and
**Certified Kubernetes Application Developer (CKAD)** exams.

It is built around one idea: **both exams test whether your hands know Kubernetes, not
whether your head has memorised it.** Every module explains *why* something works,
then makes you *do* it until it is fast.

> **Curriculum baseline:** Linux Foundation curricula as published December 2026
> (exam environment: Kubernetes **v1.37**). Curricula and versions change — always
> confirm on the official exam pages before you book. See
> [`00-getting-started/exam-overview.md`](00-getting-started/exam-overview.md).

---

## How this repo is organised

The two exams overlap by roughly 60%. Instead of two parallel copies of the same
material, the repo is organised **by topic**, and a curriculum map tells you which
modules each exam needs.

```
k8s-cert-prep/
├── 00-getting-started/        Exam format, lab setup, kubectl speed, study plans
├── modules/
│   ├── 01-foundations/        Architecture, API model, kubectl, YAML
│   ├── 02-workloads/          Pods, multi-container, Deployments, Jobs, rollouts
│   ├── 03-scheduling/         Resources, QoS, affinity, taints, quotas
│   ├── 04-configuration/      ConfigMaps, Secrets, env, projected volumes
│   ├── 05-security/           AuthN/AuthZ/admission, RBAC, SAs, SecurityContext
│   ├── 06-networking/         Services, DNS, Ingress, Gateway API, NetworkPolicy
│   ├── 07-storage/            Volumes, PV/PVC, StorageClass, access modes
│   ├── 08-observability/      Probes, logs, metrics, debugging, deprecations
│   ├── 09-cluster-lifecycle/  kubeadm, upgrades, etcd backup/restore, HA, certs
│   ├── 10-packaging-extensions/ Helm, Kustomize, CRDs, Operators, CNI/CSI/CRI
│   ├── 11-troubleshooting/    A method, plus app/control-plane/node/network drills
│   └── 12-container-images/   Dockerfiles, builds, tags, multi-stage (CKAD)
├── cheatsheets/               kubectl, YAML skeletons, exam-day playbook
├── mock-exams/                Timed CKA and CKAD mock exams with solutions
├── scripts/                   Lab cluster, exam-like shell config, speed drills
└── tests/                     Checks that every example in the repo still works
```

Every module follows the **same template**, so you always know where to look:

| Section | What it gives you |
|---|---|
| **Exam relevance** | Which exam, which domain, what weight |
| **Mental model** | The one picture that makes the topic make sense |
| **Core concepts** | Explanations with minimal, annotated YAML |
| **Commands you must know** | The fastest way to do it on exam day |
| **Exam tips** | What saves time and points |
| **Pitfalls** | The mistakes that cost candidates marks |
| **Check yourself** | Questions to answer *without* looking |
| **Labs** (`labs.md`) | Timed tasks, solutions hidden under a fold |

---

## Curriculum map

### CKA — Certified Kubernetes Administrator

| Domain | Weight | Modules |
|---|---:|---|
| Troubleshooting | **30%** | [11](modules/11-troubleshooting), [08](modules/08-observability), [06](modules/06-networking) |
| Cluster Architecture, Installation & Configuration | **25%** | [09](modules/09-cluster-lifecycle), [05](modules/05-security) (RBAC), [10](modules/10-packaging-extensions), [01](modules/01-foundations) |
| Services & Networking | **20%** | [06](modules/06-networking) |
| Workloads & Scheduling | **15%** | [02](modules/02-workloads), [03](modules/03-scheduling), [04](modules/04-configuration) |
| Storage | **10%** | [07](modules/07-storage) |

### CKAD — Certified Kubernetes Application Developer

| Domain | Weight | Modules |
|---|---:|---|
| Application Environment, Configuration & Security | **25%** | [04](modules/04-configuration), [05](modules/05-security), [03](modules/03-scheduling), [10](modules/10-packaging-extensions) (CRDs) |
| Application Design & Build | **20%** | [12](modules/12-container-images), [02](modules/02-workloads), [07](modules/07-storage) |
| Application Deployment | **20%** | [02](modules/02-workloads), [10](modules/10-packaging-extensions) (Helm, Kustomize) |
| Services & Networking | **20%** | [06](modules/06-networking) |
| Application Observability & Maintenance | **15%** | [08](modules/08-observability) |

A competency-by-competency map is in
[`00-getting-started/curriculum-map.md`](00-getting-started/curriculum-map.md).

---

## How to use this repo

1. **Read** [`exam-overview.md`](00-getting-started/exam-overview.md) — know the game before you train for it.
2. **Build a lab** with [`lab-setup.md`](00-getting-started/lab-setup.md). You cannot pass by reading.
3. **Configure your shell** like the exam: `source scripts/exam-shell.sh`.
4. **Pick a plan** from [`study-plan.md`](00-getting-started/study-plan.md) (CKA, CKAD, or both).
5. **Per module:** read the README → close it → do `labs.md` from memory → only then open solutions.
6. **Drill daily** for 10 minutes: `./scripts/drill.sh`.
7. **Two weeks out:** take the [mock exams](mock-exams) under real time pressure, then the official killer.sh sessions included with your exam.

### The three rules of this repo

1. **Imperative first, YAML second.** Generate a skeleton with `kubectl ... --dry-run=client -o yaml`, then edit. Never type a manifest from scratch on exam day.
2. **Verify every task.** A task isn't done until you have *seen* it work (`get`, `describe`, `logs`, `curl`, `auth can-i`).
3. **The docs are your memory.** You may use kubernetes.io during the exam. Practise *finding* things there, not memorising every field.

---

## Recommended order

```
Both exams:   00 → 01 → 02 → 04 → 03 → 05 → 06 → 07 → 08 → 10
CKA adds:     09 → 11  (do 11 last — it uses everything)
CKAD adds:    12, and go deeper in 02 (deployment strategies) and 08 (probes, debugging)
```

## Contributing / keeping it current

Kubernetes ships three minor releases a year and the exam follows within weeks.
When something here disagrees with kubernetes.io, **kubernetes.io wins** — open an
issue or fix it. Each module lists the docs pages it is based on.

### Checking the repo itself

Every YAML example in this repo is checked by machine, so a stale field or a removed
API version gets caught before it misleads you:

```bash
pip install pyyaml
python3 tests/check_docs.py      # every ```yaml block parses; every relative link resolves
./scripts/lab-up.sh              # then, against a live cluster:
python3 tests/dry_run.py         # every complete manifest passes `kubectl apply --dry-run=server`
shellcheck -x scripts/*.sh mock-exams/*.sh
```

`.github/workflows/checks.yml` runs the same checks in CI on a kind cluster. Run
`dry_run.py` again after bumping the Kubernetes version: the API server validates the
manifests for you.

## Licence

MIT — see [LICENSE](LICENSE). Not affiliated with CNCF or the Linux Foundation.
"CKA" and "CKAD" are trademarks of The Linux Foundation.
