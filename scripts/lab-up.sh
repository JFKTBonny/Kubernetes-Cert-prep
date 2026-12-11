#!/usr/bin/env bash
# Creates the kind practice cluster and (optionally) installs metrics-server and Gateway API CRDs.
#   ./scripts/lab-up.sh            # interactive prompts for add-ons
#   ADDONS=yes ./scripts/lab-up.sh # install add-ons without asking
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLUSTER="cert-prep"

for bin in kind kubectl docker; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    if [[ "$bin" == docker ]] && command -v podman >/dev/null 2>&1; then
      export KIND_EXPERIMENTAL_PROVIDER=podman
      continue
    fi
    echo "Missing required tool: $bin" >&2
    exit 1
  fi
done

if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  echo "Cluster '$CLUSTER' already exists. Run ./scripts/lab-down.sh first to recreate it."
else
  kind create cluster --config "$SCRIPT_DIR/kind-cluster.yaml"
fi

kubectl cluster-info --context "kind-$CLUSTER"
kubectl wait --for=condition=Ready nodes --all --timeout=120s

ask() {
  [[ "${ADDONS:-}" == "yes" ]] && return 0
  read -r -p "$1 [y/N] " ans
  [[ "$ans" =~ ^[Yy]$ ]]
}

if ask "Install metrics-server (needed for kubectl top and HPA)?"; then
  kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
  # kind kubelets serve self-signed certificates; this flag is for labs only.
  kubectl -n kube-system patch deployment metrics-server --type=json \
    -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
  kubectl -n kube-system rollout status deployment metrics-server --timeout=120s
fi

if ask "Install Gateway API CRDs (standard channel)?"; then
  kubectl apply -f https://github.com/kubernetes-sigs/gateway-api/releases/latest/download/standard-install.yaml
fi

echo
echo "Lab ready. Next: source scripts/exam-shell.sh"
