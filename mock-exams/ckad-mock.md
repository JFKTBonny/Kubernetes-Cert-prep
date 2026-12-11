# CKAD Mock Exam

**Time: 120 minutes · 17 tasks · 100 points · Pass: 66**

Setup first: `./mock-exams/setup-ckad.sh` (creates namespaces `alpha`…`epsilon`,
pre-existing resources, and files under `~/mock/`). Solutions: [ckad-mock-solutions.md](ckad-mock-solutions.md).

All tasks run on your single lab cluster. Use the namespace each task names.

---

### Task 1 — 4% · namespace `alpha`

Create a Pod `pod1` with image `httpd:2.4-alpine`. The container must be named `pod1-container`.
Write a shell command that prints the status phase of `pod1` using **`kubectl`** (not the
`k` alias) to the file `~/mock/q1/status.sh`. It must be runnable with `sh ~/mock/q1/status.sh`.

### Task 2 — 6% · namespace `alpha`

Create a Job `neb` that runs image `busybox:1.36` with command `sh -c 'sleep 2 && echo done'`.

- It must complete **3** times in total, running **2** pods in parallel.
- The container must be named `neb-c`; pods must carry the label `job=neb`.
- Finished Jobs must be cleaned up automatically after **120** seconds.

Start it and make sure it completes.

### Task 3 — 5% · namespace `beta`

Create a CronJob `backup` with image `busybox:1.36` running `echo backing up` **every 30 minutes**.
It must never run concurrently, and must keep **2** successful and **2** failed Jobs.
Then create a Job `backup-test` from that CronJob to test it.

### Task 4 — 7% · namespace `beta`

Deployment `api` was updated recently and is no longer healthy.

1. Roll it back to the most recent revision whose pods became ready.
2. Write the image of that working revision to `~/mock/q4/image.txt` (image only, e.g. `repo:tag`).
3. Make sure all 3 replicas are available.

### Task 5 — 8% · namespace `beta`

Create a Pod `web-logs` with:

- an **init container** `setup` (`busybox:1.36`) that writes `started` into `/var/log/web/boot.log`;
- a **native sidecar** container `tail` (`busybox:1.36`) that runs `tail -F /var/log/web/boot.log`;
- a main container `web` (`nginx:1.27`);
- an `emptyDir` volume `logs` mounted at `/var/log/web` in all three.

`kubectl logs web-logs -c tail` must show `started`.

### Task 6 — 6% · namespace `gamma`

1. Create a Secret `db-secret` with keys `DB_USER=app` and `DB_PASS=Mock-Pass-42`.
2. Create a Pod `app` (`busybox:1.36`, command `sleep 3600`) that:
   - loads **all** keys of the existing ConfigMap `app-config` as environment variables,
   - sets env var `PASSWORD` from the key `DB_PASS` of `db-secret`,
   - mounts `db-secret` read-only at `/etc/db`.

### Task 7 — 6% · namespace `gamma`

Create a Pod `secure` (`busybox:1.36`, command `sleep 3600`) such that:

- all containers run as user **1001** and group **1001**;
- volume files are owned by group **2001**;
- the container cannot gain more privileges than its parent process;
- the container's root filesystem is read-only;
- the `NET_ADMIN` capability is **added**, all others dropped.

### Task 8 — 6% · namespace `gamma`

1. Create a ServiceAccount `pipeline`.
2. Allow it to **get, list, create and delete** ConfigMaps in `gamma` — nothing else.
3. Create a Deployment `pipeline-runner` (`busybox:1.36`, `sleep 3600`, 1 replica) that runs as `pipeline`.
4. Write the output of `kubectl auth can-i delete configmaps -n gamma --as=system:serviceaccount:gamma:pipeline` to `~/mock/q8/can-i.txt`.

### Task 9 — 6% · namespace `quota-ns` (create it)

1. Create a ResourceQuota `q` limiting the namespace to **4 pods**, **1 CPU** and **1Gi** memory in total **requests**.
2. Create a Deployment `capped` (`nginx:1.27`, 2 replicas) whose containers request **200m** CPU and **128Mi** memory and are limited to **400m** CPU and **256Mi** memory.
3. Confirm both pods run and the quota shows the usage.

### Task 10 — 7% · namespace `delta`

Service `shop` should expose the pods of Deployment `shop` on port 80, but requests to
`http://shop.delta` fail. Fix the Service (not the Deployment). Then write the IP
addresses of the Service's backend pods, one per line, to `~/mock/q10/endpoints.txt`.

### Task 11 — 7% · namespace `delta`

Pods `frontend` (label `role=frontend`), `api` (label `role=api`, serves on port 80) and `other` (label `role=other`) exist.
Create a NetworkPolicy `api-ingress` so that pods with label `role=api` accept incoming
traffic **only** from pods with `role=frontend` in namespace `delta`, and only on **TCP 80**.
Do not restrict any other traffic.

### Task 12 — 6% · namespace `delta`

Create an Ingress `shop` with IngressClass `nginx` for host `shop.mock.local`:

- `/` (Prefix) → Service `shop` port 80
- `/api` (Prefix) → Service `api-svc` port 8080

(The Service `api-svc` doesn't need to exist for this task.)

### Task 13 — 6% · namespace `epsilon`

Deployment `health` (`nginx:1.27`) has no probes. Add:

- a **readiness** probe: HTTP GET `/` on port 80, every 5 s;
- a **liveness** probe: TCP socket on port 80, starting after 10 s, every 15 s.

All replicas must be ready afterwards.

### Task 14 — 6% · namespace `helm-apps` (create it)

1. Add the Helm repo `podinfo` at `https://stefanprodan.github.io/podinfo`.
2. Install chart `podinfo/podinfo` as release `pi` in `helm-apps` with **2 replicas** and UI message `mock`.
3. Upgrade `pi` to **3 replicas**, keeping the message.
4. Write the release's revision history (`helm history` output) to `~/mock/q14/history.txt`.

### Task 15 — 5% · namespace `epsilon`

A Kustomize base exists at `~/mock/q15/base`. Create an overlay at `~/mock/q15/overlays/prod` that:

- deploys into namespace `epsilon`,
- prefixes all names with `prod-`,
- sets the replica count of Deployment `catalog` to **3**,
- changes image `nginx` to tag `1.27`.

Apply it.

### Task 16 — 5% · local images

In `~/mock/q16` there's a Dockerfile.

1. Build it as image `mock-app:v1`.
2. Save the image as a tarball at `~/mock/q16/mock-app.tar`.

### Task 17 — 4% · namespace `alpha`

`~/mock/q17/cron.yaml` was written for an old Kubernetes version and fails to apply.
Fix the manifest **file** so it applies to the current cluster, then apply it.

---

**Stop the timer.** → [Solutions](ckad-mock-solutions.md)
