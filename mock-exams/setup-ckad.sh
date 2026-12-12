#!/usr/bin/env bash
# Prepares a lab cluster for the CKAD mock exam.
# Safe to re-run: it deletes and recreates the mock namespaces and ~/mock
# (and refuses to touch a ~/mock it didn't create).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MOCK="${HOME}/mock"

echo ">> Resetting namespaces"
for ns in alpha beta gamma delta epsilon quota-ns helm-apps; do
  kubectl delete ns "$ns" --ignore-not-found --wait=true >/dev/null
done
for ns in alpha beta gamma delta epsilon; do
  kubectl create ns "$ns" >/dev/null
done
# Only ever wipe a ~/mock this script created (marked by .setup-ckad) — never your own files.
if [[ -e "$MOCK" && ! -f "$MOCK/.setup-ckad" ]]; then
  echo "$MOCK exists but wasn't created by this script. Move it away and re-run." >&2
  exit 1
fi
rm -rf "$MOCK" && mkdir -p "$MOCK"/{q1,q4,q8,q10,q14,q15/base,q16,q17} && touch "$MOCK/.setup-ckad"

echo ">> Task 4: deployment 'api' with a broken latest revision"
kubectl -n beta create deploy api --image=nginx:1.26 --replicas=3 >/dev/null
kubectl -n beta rollout status deploy api --timeout=300s >/dev/null
kubectl -n beta set image deploy/api nginx=nginx:1.27 >/dev/null
kubectl -n beta rollout status deploy api --timeout=300s >/dev/null
kubectl -n beta set image deploy/api nginx=nginx:1.27-broken >/dev/null

echo ">> Task 6: ConfigMap 'app-config'"
kubectl -n gamma create cm app-config --from-literal=APP_MODE=mock --from-literal=APP_COLOR=teal >/dev/null

echo ">> Task 10: deployment 'shop' with a broken Service"
kubectl -n delta create deploy shop --image=nginx:1.27 --replicas=2 >/dev/null
cat <<'EOF' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Service
metadata:
  name: shop
  namespace: delta
spec:
  selector:
    app: shopp
  ports:
  - port: 80
    targetPort: 8080
EOF

echo ">> Task 11: pods frontend / api / other"
kubectl -n delta run frontend --image=busybox:1.36 -l role=frontend -- sleep 36000 >/dev/null
kubectl -n delta run other    --image=busybox:1.36 -l role=other    -- sleep 36000 >/dev/null
kubectl -n delta run api      --image=nginx:1.27   -l role=api >/dev/null

echo ">> Task 13: deployment 'health'"
kubectl -n epsilon create deploy health --image=nginx:1.27 --replicas=2 >/dev/null

echo ">> Task 15: kustomize base"
cat > "$MOCK/q15/base/deployment.yaml" <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: catalog
spec:
  replicas: 1
  selector:
    matchLabels: {app: catalog}
  template:
    metadata:
      labels: {app: catalog}
    spec:
      containers:
      - name: catalog
        image: nginx:1.26
EOF
cat > "$MOCK/q15/base/service.yaml" <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: catalog
spec:
  selector: {app: catalog}
  ports:
  - port: 80
EOF
cat > "$MOCK/q15/base/kustomization.yaml" <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- deployment.yaml
- service.yaml
EOF

echo ">> Task 16: Dockerfile"
cp "$REPO_ROOT/modules/12-container-images/app/server.py" "$MOCK/q16/"
cat > "$MOCK/q16/Dockerfile" <<'EOF'
FROM python:3.12-slim
WORKDIR /app
COPY server.py .
USER 10001
EXPOSE 8080
CMD ["python", "server.py"]
EOF

echo ">> Task 17: legacy manifest"
cat > "$MOCK/q17/cron.yaml" <<'EOF'
apiVersion: batch/v1beta1
kind: CronJob
metadata:
  name: legacy-report
spec:
  schedule: "0 6 * * *"
  jobTemplate:
    spec:
      template:
        spec:
          restartPolicy: OnFailure
          containers:
          - name: report
            image: busybox:1.36
            command: ["echo", "report"]
EOF

echo
echo "Ready. Start your 120-minute timer and open mock-exams/ckad-mock.md"
