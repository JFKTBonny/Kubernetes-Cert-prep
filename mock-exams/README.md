# Mock Exams

| Exam | Tasks | Time | Pass mark | Needs |
|---|---|---|---|---|
| [CKAD mock](ckad-mock.md) | 17 | 120 min | 66% | kind cluster, metrics-server, Helm, Docker/Podman |
| [CKA mock](cka-mock.md) | 16 | 120 min | 66% | kubeadm VM cluster (1 CP + 1 worker), Helm |

## Rules — make it realistic

1. Run the setup script first: `./mock-exams/setup-ckad.sh` or `./mock-exams/setup-cka.sh`.
2. Set a **2-hour timer**. Don't pause it.
3. Only kubernetes.io docs (and the tool docs your handbook allows) in one browser tab.
4. No looking at this repo's modules or solutions until the timer ends.
5. Mark each task: **full** weight if every requirement is met, **0** otherwise (be strict — the real grader is).

## After the mock

- Score it with the solutions file.
- For every task you lost or took > 8 minutes on, write **one line**: *what slowed me / what I got wrong*. That list is your study plan for the next few days.
- Retake it a week later. Then do killer.sh.

The tasks are **original** and written to the published curriculum — they don't reproduce real exam content.
