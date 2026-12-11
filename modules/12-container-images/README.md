# 12 · Container Images — Define, Build, Modify

> **Exam relevance**
> CKAD — *Application Design & Build* (20%): define, build and modify container images.
> CKA — not directly tested; useful background for `ImagePullBackOff` troubleshooting.

## What you'll learn

1. Images, layers, tags and digests
2. Writing a good Dockerfile (Containerfile)
3. Building, tagging, saving and pushing with Docker or Podman
4. Multi-stage builds and small images
5. Using your image in Kubernetes

---

## 1. Images, layers, tags, digests

### Mental model: a stack of read-only diffs plus a manifest

- Each Dockerfile instruction that changes the filesystem (`RUN`, `COPY`, `ADD`) creates a
  **layer**. Layers are cached and shared between images.
- A container adds a thin **writable layer** on top; it vanishes with the container.
- **Reference format:** `[registry/][namespace/]name[:tag][@sha256:digest]`
  - `nginx` → `docker.io/library/nginx:latest`
  - `registry.k8s.io/pause:3.10`
  - `nginx@sha256:…` → **immutable** — a tag can be moved, a digest can't.

**Kubernetes pull policy** (`imagePullPolicy`): `Always`, `IfNotPresent`, `Never`.
Default: `Always` if the tag is `:latest` or omitted, else `IfNotPresent`.

## 2. A good Dockerfile

```dockerfile
# Pin the base image — never rely on :latest
FROM python:3.12-slim

# Metadata
LABEL org.opencontainers.image.source="https://example.com/app"

# Working directory for following instructions
WORKDIR /app

# Copy dependency list first: this layer stays cached until requirements change
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Then the source (changes often → last)
COPY . .

# Build-time vs run-time configuration
ARG APP_VERSION=dev                 # only during build
ENV APP_ENV=production              # in the running container (overridable by pod env)

# Run as non-root
RUN useradd --uid 10001 --no-create-home appuser
USER 10001

# Documentation only — Kubernetes ignores EXPOSE
EXPOSE 8080

# ENTRYPOINT = the executable; CMD = default args (→ pod `command` / `args`)
ENTRYPOINT ["python", "app.py"]
CMD ["--port", "8080"]
```

| Instruction | Purpose | Note |
|---|---|---|
| `FROM` | Base image | Can appear multiple times (multi-stage) |
| `RUN` | Execute at build time → new layer | Chain with `&&`, clean caches in the same layer |
| `COPY` / `ADD` | Add files | Prefer `COPY`; `ADD` also extracts tarballs and fetches URLs |
| `WORKDIR` | Set cwd | Creates the dir |
| `ENV` / `ARG` | Run-time / build-time variables | Don't put secrets in either — they're visible in image history |
| `USER` | User for following instructions and runtime | Numeric UID plays well with `runAsNonRoot` |
| `ENTRYPOINT` / `CMD` | What runs | Use the **exec form** (`["a","b"]`) so signals reach your process |
| `.dockerignore` | Exclude files from the build context | `.git`, `node_modules`, secrets |

## 3. Build, tag, run, save, push

Docker and Podman have nearly identical CLIs — the exam environment may give you either.

```bash
docker build -t myapp:1.0 .                         # or: podman build -t myapp:1.0 .
docker build -t myapp:1.0 -f build/Containerfile .  # different file
docker build --build-arg APP_VERSION=1.0 -t myapp:1.0 .
docker images                                        # podman images
docker run --rm -p 8080:8080 myapp:1.0               # test locally
docker tag myapp:1.0 registry.example.com/team/myapp:1.0
docker push registry.example.com/team/myapp:1.0      # after docker login
docker save myapp:1.0 -o /opt/myapp.tar              # export to a tarball (a frequent task!)
docker load -i /opt/myapp.tar
docker history myapp:1.0                             # layers and sizes
docker inspect myapp:1.0 | less                      # Entrypoint, Cmd, Env, User…
```

Podman extras: `podman save --format oci-archive -o myapp.tar myapp:1.0`.
Get an image into a **kind** cluster without a registry: `kind load docker-image myapp:1.0`.

## 4. Multi-stage builds

Build with a full toolchain, ship only the result:

```dockerfile
FROM golang:1.23 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -o /out/server ./cmd/server

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/server /server
USER nonroot
ENTRYPOINT ["/server"]
```

The final image has no compiler, no shell, no package manager: smaller, fewer
vulnerabilities. (Debug it with `kubectl debug` — module 08.)

Ways to shrink images: slim/alpine/distroless bases, multi-stage, combine `RUN`
steps, remove caches in the same layer, `.dockerignore`.

## 5. Using your image in Kubernetes

```bash
k create deploy myapp --image=registry.example.com/team/myapp:1.0
k set image deploy/myapp myapp=registry.example.com/team/myapp:1.1
```

- Private registry → `imagePullSecrets` (module 04).
- Locally built image on a node (no registry) → `imagePullPolicy: Never` or `IfNotPresent` with a non-`latest` tag.

---

## Commands you must know

```bash
docker|podman build -t name:tag [-f file] [--build-arg K=V] <context>
docker|podman images ; tag ; push ; save -o x.tar ; load -i x.tar ; history ; inspect
docker|podman run --rm [-p h:c] [-e K=V] image [cmd]
```

## Exam tips

- "Build the image from `/opt/app/Dockerfile` and save it as `/opt/app/app.tar` in OCI format" → `podman build -t app:v1 /opt/app && podman save --format oci-archive -o /opt/app/app.tar app:v1`. Match the requested **tag** and **format**.
- If asked to "modify the Dockerfile so the container runs as user X / uses base Y / sets ENV Z", edit just that line and rebuild.
- `sudo` may be needed for docker in some environments; podman usually runs rootless.

## Common pitfalls

- `:latest` + `imagePullPolicy: Always` for a locally built image → `ImagePullBackOff`.
- Shell form `CMD npm start` → PID 1 is `sh`, signals don't reach the app, slow shutdowns.
- Building in the wrong context directory → `COPY failed: file not found`.
- Saving without the tag (`docker save myapp`) → you may export every tag.

## Check yourself

1. Which Dockerfile instruction corresponds to the pod's `command`? To `args`?
2. Why copy `requirements.txt` before the rest of the source?
3. What's the default `imagePullPolicy` for `myapp:1.0`? For `myapp`?
4. How do you export an image to a tarball?
5. What's the benefit of a multi-stage build?

<details><summary>Answers</summary>

1. `ENTRYPOINT` → `command`; `CMD` → `args`.
2. Layer caching: dependencies are reinstalled only when the requirements file changes.
3. `IfNotPresent`; `Always` (implicit `:latest`).
4. `docker save -o file.tar image:tag` (or `podman save`).
5. The final image contains only runtime artifacts — smaller and with a smaller attack surface.
</details>

## Docs to bookmark

- Concepts → Containers → Images (pull policy, private registries)
- Dockerfile reference and Podman docs are **not** on the allowed list — know the basics by heart.

→ **Now do the [labs](labs.md).**
