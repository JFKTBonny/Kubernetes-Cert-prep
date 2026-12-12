# 12 · Container Images — Labs

Requires Docker or Podman locally (commands below use `docker`; swap in `podman` freely).
The lab app lives in [`app/`](app): a ~30-line Python HTTP server on port 8080.

---

## Lab 12.1 — Build, run, inspect ⏱ 6 min · ★

1. Build `app/` as `hello:v1`.
2. Run it with `APP_COLOR=blue` mapped to localhost:8080 and curl it. What UID does it run as?
3. Show the image's layers and its `Cmd`.

<details><summary>Solution</summary>

```bash
cd modules/12-container-images/app
docker build -t hello:v1 .
docker run --rm -d --name h -p 8080:8080 -e APP_COLOR=blue hello:v1
curl localhost:8080          # ... color=blue version=dev uid=0  ← root!
docker rm -f h
docker history hello:v1
docker inspect hello:v1 --format '{{json .Config.Cmd}}'   # ["/bin/sh","-c","python server.py"] ← shell form
```
</details>

## Lab 12.2 — Fix the Dockerfile ⏱ 10 min · ★★

Rewrite `app/Dockerfile` so that:

- the base image is pinned to `python:3.12-slim`
- it runs as UID **10001**
- `APP_VERSION` is a build arg baked into an env var of the same name
- `CMD` uses exec form
- a `.dockerignore` excludes `Dockerfile` and `*.md`

Build as `hello:v2` with `APP_VERSION=2.0`. Compare image sizes with v1.

<details><summary>Solution</summary>

```dockerfile
FROM python:3.12-slim
WORKDIR /app
COPY server.py .
ARG APP_VERSION=dev
ENV APP_VERSION=${APP_VERSION}
USER 10001
EXPOSE 8080
CMD ["python", "server.py"]
```

```bash
printf 'Dockerfile\n*.md\n' > .dockerignore
docker build --build-arg APP_VERSION=2.0 -t hello:v2 .
docker images hello                      # v2 is far smaller than v1 (slim vs full)
docker run --rm -d --name h2 -p 8080:8080 hello:v2 && sleep 2
curl localhost:8080          # version=2.0 uid=10001
docker rm -f h2
```

The app has no dependencies, so there's no requirements layer; with dependencies you'd copy and install them before `COPY server.py`.
</details>

## Lab 12.3 — Save and load ⏱ 4 min · ★

Save `hello:v2` to `/tmp/hello-v2.tar`, delete the image, load it back. Then save it as an **OCI archive** with podman (if available).

<details><summary>Solution</summary>

```bash
docker save hello:v2 -o /tmp/hello-v2.tar
docker rmi hello:v2
docker load -i /tmp/hello-v2.tar
podman save --format oci-archive -o /tmp/hello-v2-oci.tar hello:v2    # podman only
```
</details>

## Lab 12.4 — From image to Deployment ⏱ 10 min · ★★

1. Load `hello:v2` into your kind cluster.
2. Deployment `hello` (2 replicas) using it, **never** trying to pull from a registry, with `APP_COLOR=green`, a liveness probe on `/healthz`, and `runAsNonRoot: true`.
3. Expose it and curl through the Service.

<details><summary>Solution</summary>

```bash
kind load docker-image hello:v2 --name <cluster-name>
k create deploy hello --image=hello:v2 --replicas=2 --port=8080 $do > hello.yaml
```

Pod template `spec:` section:

```yaml
      securityContext:
        runAsNonRoot: true
      containers:
      - name: hello
        image: hello:v2
        imagePullPolicy: Never
        ports:
        - containerPort: 8080
        env:
        - {name: APP_COLOR, value: green}
        livenessProbe:
          httpGet: {path: /healthz, port: 8080}
```

```bash
k apply -f hello.yaml && k expose deploy hello --port=80 --target-port=8080
k run t --image=busybox:1.36 --rm -it --restart=Never -- wget -qO- http://hello
```

Try `runAsNonRoot: true` with `hello:v1` (root) — `CreateContainerConfigError: container has runAsNonRoot and image will run as root`.
</details>

## Lab 12.5 — Multi-stage ⏱ 10 min · ★★★

Write a multi-stage Dockerfile that:

1. Stage `build` (`python:3.12-slim`): byte-compiles `server.py` (`python -m py_compile server.py`) and fails the build if it has a syntax error.
2. Final stage (`python:3.12-slim`): copies **only** `server.py` from the build stage, runs as 10001.

Introduce a syntax error and confirm the build fails at stage 1.

<details><summary>Solution</summary>

```dockerfile
FROM python:3.12-slim AS build
WORKDIR /src
COPY server.py .
RUN python -m py_compile server.py

FROM python:3.12-slim
WORKDIR /app
COPY --from=build /src/server.py .
USER 10001
CMD ["python", "server.py"]
```

The real payoff comes with compiled languages (see the Go example in the README), where the final stage drops the whole toolchain.
</details>
