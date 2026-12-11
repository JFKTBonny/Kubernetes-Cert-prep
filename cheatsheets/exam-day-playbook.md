# Exam-Day Playbook

## The week before

- [ ] Run the PSI system check on the **exact** machine, network and room you'll use.
- [ ] Clear your desk completely. One external monitor at most (check the handbook's current rules); no second screens on.
- [ ] Valid government ID matching your registration name.
- [ ] Do both killer.sh sessions — they're harder than the exam on purpose. Review every solution, especially the ones you got right slowly.
- [ ] Re-run this repo's mock exam you scored lowest on.

## The night before

- Stop studying new material. Skim your own notes of mistakes.
- Sleep. A tired brain misreads task text, and misreading costs more points than not knowing.

## First 2 minutes

```bash
alias k ; type k                        # usually preconfigured
complete -o default -F __start_kubectl k
export do="--dry-run=client -o yaml"
export now="--force --grace-period=0"
echo 'set expandtab tabstop=2 shiftwidth=2 autoindent' >> ~/.vimrc
```

Skip anything already configured. Don't spend more than 2 minutes here.

## For every task

1. **Read the whole task once.** Note: weight %, context/host, namespace, exact names, output file paths.
2. **Run the context / ssh command** shown at the top of the task. Every time.
3. **Copy names** from the task text (Ctrl+Shift+C / Ctrl+Shift+V in the terminal).
4. **Generate → edit → apply.** Save YAML in a per-task file: `vi 7.yaml`.
5. **Verify** with one command. Exit any `ssh` session before moving on.
6. > 7 minutes and not close? **Flag it and move on.**

## Triage order

| Task looks like | Do it |
|---|---|
| ≤ 3 lines of imperative commands | Now |
| YAML you can write from muscle memory | Now |
| Needs the docs for a field or two | Now, if weight ≥ 4% |
| Cluster upgrade / etcd restore / broken node (CKA) | Now if you've drilled it; they're high-weight |
| Anything you're unsure where to start | Flag → pass 2 |

## Common last-minute mark losers

- Wrong namespace (check `-n` or the context namespace)
- Wrong name (typo, plural, `-deployment` suffix)
- Output file written to the wrong path, or with extra text
- Resource created but not running (always check `READY`/`STATUS`)
- Left a static-pod backup inside `/etc/kubernetes/manifests/`
- Forgot `systemctl daemon-reload && systemctl restart kubelet`
- Edited a pod managed by a Deployment instead of the Deployment

## If something goes wrong technically

- The remote desktop freezes: stay calm, use the PSI chat to contact the proctor. Time is usually paused for platform problems.
- Broke a cluster while working on a task? Several tasks can share a cluster, so restore it from your backup copy right away (this is why you back up system files before editing them), then continue.

## Final 10 minutes

- Go through flagged tasks for anything half done that can be finished quickly.
- Spot-check high-weight tasks: `k get` the resources by the exact names in the task.
