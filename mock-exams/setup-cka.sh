#!/usr/bin/env bash
# Prepares a kubeadm lab cluster for the CKA mock exam. Run on the control-plane node.
#   WORKER=worker1 ./mock-exams/setup-cka.sh
# Take a VM snapshot first: Task 5 breaks the worker, Task 4 upgrades the control plane.
set -euo pipefail

WORKER="${WORKER:-worker1}"
OUT=/opt/mock-cka

echo ">> Output directory ${OUT}"
sudo mkdir -p "$OUT"/{q1,q3,q5,q12,q13,q15,q16}
sudo chown -R "$(id -u):$(id -g)" "$OUT"

echo ">> Namespaces"
for ns in ops sched storage secure-net monitoring web-gw store inventory monitor; do
  kubectl create ns "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
done

echo ">> Task 10: pods in secure-net and monitoring"
kubectl -n secure-net run app --image=nginx:1.27 -l app=app --port=80 >/dev/null 2>&1 || true
kubectl -n monitoring run prom --image=busybox:1.36 -l app=prom -- sleep 36000 >/dev/null 2>&1 || true

echo ">> Task 11: Gateway API CRDs + GatewayClass mock-class"
if ! kubectl get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1; then
  kubectl apply -f https://github.com/kubernetes-sigs/gateway-api/releases/latest/download/standard-install.yaml >/dev/null
  kubectl wait --for=condition=Established crd/gateways.gateway.networking.k8s.io --timeout=60s >/dev/null
fi
cat <<'EOF' | kubectl apply -f - >/dev/null
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: mock-class
spec:
  controllerName: example.com/mock-controller
EOF

echo ">> Task 14: broken deployment 'inventory'"
kubectl -n inventory create cm inventory-cfg --from-literal=DB-HOST=db.inventory.svc \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
cat <<'EOF' | kubectl apply -f - >/dev/null
apiVersion: apps/v1
kind: Deployment
metadata:
  name: inventory
  namespace: inventory
spec:
  replicas: 2
  selector:
    matchLabels: {app: inventory}
  template:
    metadata:
      labels: {app: inventory}
    spec:
      containers:
      - name: nginx
        image: nginx:1.277
        env:
        - name: DB_HOST
          valueFrom:
            configMapKeyRef: {name: inventory-cfg, key: DB_HOST}
EOF

echo ">> Task 15: CRD MockBackup"
cat <<'EOF' | kubectl apply -f - >/dev/null
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: mockbackups.ops.mock.io
spec:
  group: ops.mock.io
  scope: Namespaced
  names: {plural: mockbackups, singular: mockbackup, kind: MockBackup}
  versions:
  - name: v1
    served: true
    storage: true
    schema:
      openAPIV3Schema:
        type: object
        properties:
          spec:
            type: object
            required: [schedule, target]
            properties:
              schedule: {type: string}
              target: {type: string}
EOF

echo ">> Task 16: crashing pod"
kubectl -n monitor delete po crashy --ignore-not-found >/dev/null
# shellcheck disable=SC2016  # $(date) must expand inside the container, not here
kubectl -n monitor run crashy --image=busybox:1.36 -- \
  sh -c 'echo "boot $(date +%T)"; echo "ERROR: cache warmup failed"; sleep 5; exit 2' >/dev/null

echo ">> Task 5: breaking kubelet on ${WORKER}"
BREAK='sudo sed -i "s|:6443|:6444|" /etc/kubernetes/kubelet.conf && sudo systemctl disable kubelet && sudo systemctl restart kubelet'
if ssh -o BatchMode=yes -o ConnectTimeout=5 "$WORKER" "$BREAK" 2>/dev/null; then
  echo "   done via ssh"
else
  echo "   Could not ssh to ${WORKER}. Run this ON ${WORKER} (without reading it too closely):"
  echo "   $BREAK"
fi

echo
echo "Ready. Snapshot taken? Start your 120-minute timer and open mock-exams/cka-mock.md"
