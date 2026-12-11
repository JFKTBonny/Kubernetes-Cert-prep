# Exam Overview — Know the Game

> Facts below reflect the Linux Foundation exam pages as of **December 2026**.
> The details that change most (Kubernetes version, price, allowed resources) must be
> re-checked on the official pages and in the **Candidate Handbook** before you book:
>
> - CKA: https://training.linuxfoundation.org/certification/certified-kubernetes-administrator-cka/
> - CKAD: https://training.linuxfoundation.org/certification/certified-kubernetes-application-developer/

## Format at a glance

| | CKA | CKAD |
|---|---|---|
| Type | Performance-based (real clusters, command line) | Same |
| Duration | 2 hours | 2 hours |
| Tasks | ~15–20, each individually weighted | ~15–20 |
| Pass mark | 66% historically — confirm in the handbook | 66% historically — confirm |
| Kubernetes version | v1.37 (Dec 2026) | v1.37 (Dec 2026) |
| Prerequisites | None | None |
| Included | One free retake, two killer.sh simulator sessions | Same |
| Validity | 2 years | 2 years |

The exam environment usually moves to a new Kubernetes minor release within a few
weeks of upstream. Study on the same minor version the exam uses (or one newer).

## The environment — what it feels like

- You join via a secure browser into a **remote Linux desktop**. Inside it you have a
  terminal and a browser limited to the allowed documentation sites.
- Each task says **which host or cluster context to use**. Typically you `ssh` into a
  given host, do the work, then `exit` back. **Always run the context/ssh command
  shown at the top of the task**, even if you think you're already there. Working in
  the wrong cluster scores zero for that task.
- `kubectl` with the `k` alias and bash completion are usually preconfigured. Check
  with `alias` and `type k` in your first minute — don't assume.
- Copy/paste inside the remote desktop uses **Ctrl+Shift+C / Ctrl+Shift+V** in the
  terminal. Practise this; it trips people up.
- The screen is smaller than your usual monitor. Practise with one terminal and one
  browser window side by side.

## Allowed resources

During the exam you may open one browser tab to official documentation such as:

- https://kubernetes.io/docs/ and https://kubernetes.io/blog/
- A small set of tool docs relevant to the curriculum (e.g. Helm, Gateway API) —
  **check the handbook's current list**.

No personal notes, no bookmarks, no other sites. Practise navigating kubernetes.io
with its search box — see the "Docs to bookmark" section in each module for the
pages worth knowing how to find.

## How scoring works (and what it means for strategy)

- Tasks have **different weights** (typically 2%–10%). The weight is shown on each task.
- Grading is **automated and checks end state**: does the resource exist, with the
  right name, in the right namespace, with the right fields? It does not care *how*
  you got there.
- Partial credit exists for multi-part tasks — a half-finished high-weight task can
  be worth more than a perfect low-weight one.

**Consequences:**

1. **Names and namespaces must match exactly.** `nginx-deploy` ≠ `nginx-deployment`.
   Copy names from the task text instead of retyping them.
2. **Write output files exactly where asked** (e.g. `/opt/course/1/pods.txt`). The
   grader reads that path.
3. **Don't get stuck.** Budget ~6–7 minutes per task. If you're past that, flag it,
   move on, come back.

## Time strategy

```
Pass 1 (≈ 75 min): do every task you can finish in < 7 minutes. Flag the rest.
Pass 2 (≈ 35 min): go back to flagged tasks, highest weight first.
Pass 3 (≈ 10 min): verify — re-run `get`/`describe` on answers you were unsure of.
```

## CKA vs CKAD — which first?

| If you are… | Start with |
|---|---|
| A developer who deploys to Kubernetes | **CKAD** — narrower, builds speed |
| An ops/platform/SRE engineer | **CKA** — matches your job |
| Planning to take both | **CKAD first** usually works well: it drills the kubectl speed and workload YAML that CKA assumes, then CKA adds cluster lifecycle and troubleshooting |

CKA requires noticeably more Linux skills: `systemctl`, `journalctl`, editing files
under `/etc/kubernetes/`, reading certificates. CKAD requires more YAML fluency
under time pressure: multi-container pods, probes, security contexts, rollouts.

## Curriculum topics that were added in the 2025 refresh

If you're using older courses, make sure you also cover:

- **Helm** and **Kustomize** (both exams)
- **CRDs and Operators** (both exams)
- **Gateway API** (CKA)
- **CNI / CSI / CRI** extension interfaces (CKA)
- **Workload autoscaling** (CKA)
- **Native sidecar containers** (relevant to the multi-container patterns in CKAD)

## Next

→ [Lab setup](lab-setup.md) · [kubectl speed](kubectl-speed.md) · [Study plans](study-plan.md)
