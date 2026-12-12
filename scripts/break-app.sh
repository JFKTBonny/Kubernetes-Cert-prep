#!/usr/bin/env bash
# Blind troubleshooting practice. Creates a broken app in namespace "trouble".
#   ./scripts/break-app.sh           # new random scenario
#   ./scripts/break-app.sh 6         # a specific scenario (1-9), to drill a weak spot
#   ./scripts/break-app.sh --check   # verify your fix
#   ./scripts/break-app.sh --reveal  # show what was broken (after you've tried!)
#
# Goal for every scenario: Deployment "app" (2 replicas, nginx) is fully available,
# and a pod labelled role=client in "trouble" can fetch http://app.
# Don't delete the guardrails the scenario adds (quotas, policies) — fix around them.
set -euo pipefail

NS=trouble
STATE="${HOME}/.break-app-scenario"
N_SCENARIOS=9

describe() {
  case "$1" in
    1) echo "Image tag typo (nginx:1.277) → ImagePullBackOff." ;;
    2) echo "Service selector doesn't match the pod labels → no endpoints." ;;
    3) echo "Pods reference a ConfigMap that doesn't exist → CreateContainerConfigError." ;;
    4) echo "Readiness probe checks the wrong port → pods never Ready, no endpoints." ;;
    5) echo "ResourceQuota requires CPU/memory requests the pods don't set → no pods created (see ReplicaSet events). Keep the quota." ;;
    6) echo "Default-deny ingress NetworkPolicy → client traffic blocked. Keep default-deny; add an allow rule." ;;
    7) echo "Container command typo (ngnix) → CrashLoopBackOff / StartError." ;;
    8) echo "CPU request larger than any node → Pending (Insufficient cpu)." ;;
    9) echo "nodeSelector requires a label no node has → Pending." ;;
  esac
}

# Start at 0 replicas, break the template, then scale up: that way no healthy pod from an
# earlier revision exists to keep the app "working" while the broken rollout stalls.
base_app() {
  kubectl create ns "$NS" >/dev/null
  kubectl -n "$NS" create deploy app --image=nginx:1.27 --replicas=0 --port=80 >/dev/null
  kubectl -n "$NS" expose deploy app --port=80 >/dev/null
}

# The client sets small requests so it is admitted even under scenario 5's quota.
CLIENT_OVERRIDES='{"spec":{"containers":[{"name":"client","image":"busybox:1.36",
  "command":["wget","-qO-","-T3","http://app"],
  "resources":{"requests":{"cpu":"10m","memory":"16Mi"},"limits":{"cpu":"50m","memory":"32Mi"}}}]}}'

check() {
  local ok=1
  echo "Checking namespace $NS ..."
  local avail
  avail=$(kubectl -n "$NS" get deploy app -o jsonpath='{.status.availableReplicas}' 2>/dev/null || true)
  if [[ "${avail:-0}" -ge 2 ]]; then echo "  ✓ deployment app: ${avail} available"; else echo "  ✗ deployment app: ${avail:-0}/2 available"; ok=0; fi

  local eps
  eps=$(kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=app \
        -o jsonpath='{range .items[*].endpoints[?(@.conditions.ready==true)]}{.addresses[0]} {end}' 2>/dev/null || true)
  if [[ -n "${eps// /}" ]]; then echo "  ✓ service app has ready endpoints"; else echo "  ✗ service app has no ready endpoints"; ok=0; fi

  if kubectl -n "$NS" run "client-$RANDOM" -l role=client --image=busybox:1.36 --rm -i --restart=Never \
       --overrides="$CLIENT_OVERRIDES" >/dev/null 2>&1; then
    echo "  ✓ client pod can reach http://app"
  else
    echo "  ✗ client pod cannot reach http://app"; ok=0
  fi

  local s; s=$(cat "$STATE" 2>/dev/null || echo 0)
  if [[ "$s" == 5 ]] && ! kubectl -n "$NS" get quota guard >/dev/null 2>&1; then
    echo "  ✗ the ResourceQuota 'guard' was removed — fix the pods instead"; ok=0
  fi
  if [[ "$s" == 6 ]] && ! kubectl -n "$NS" get netpol default-deny >/dev/null 2>&1; then
    echo "  ✗ the NetworkPolicy 'default-deny' was removed — add an allow rule instead"; ok=0
  fi

  if (( ok )); then echo "PASS"; else echo "NOT YET"; exit 1; fi
}

case "${1:-}" in
  --check)  check; exit 0 ;;
  --reveal) s=$(cat "$STATE" 2>/dev/null || echo 0); describe "$s"; exit 0 ;;
esac

kubectl delete ns "$NS" --ignore-not-found --wait=true >/dev/null
if [[ "${1:-}" =~ ^[0-9]+$ ]]; then
  if (( $1 < 1 || $1 > N_SCENARIOS )); then echo "Scenario must be 1-${N_SCENARIOS}" >&2; exit 2; fi
  scenario=$1
else
  scenario=$(( RANDOM % N_SCENARIOS + 1 ))
fi
echo "$scenario" > "$STATE"
base_app

case "$scenario" in
  1) kubectl -n "$NS" set image deploy/app nginx=nginx:1.277 >/dev/null ;;
  2) kubectl -n "$NS" patch svc app -p '{"spec":{"selector":{"app":"app-web"}}}' >/dev/null ;;
  3) kubectl -n "$NS" patch deploy app --type=json -p='[{"op":"add","path":"/spec/template/spec/containers/0/envFrom","value":[{"configMapRef":{"name":"app-settings"}}]}]' >/dev/null ;;
  4) kubectl -n "$NS" patch deploy app --type=json -p='[{"op":"add","path":"/spec/template/spec/containers/0/readinessProbe","value":{"httpGet":{"path":"/","port":8080},"periodSeconds":3}}]' >/dev/null ;;
  5) kubectl -n "$NS" delete deploy app >/dev/null
     kubectl -n "$NS" create quota guard --hard=requests.cpu=1,requests.memory=1Gi,pods=5 >/dev/null
     kubectl -n "$NS" create deploy app --image=nginx:1.27 --replicas=2 --port=80 >/dev/null ;;
  6) cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny
  namespace: $NS
spec:
  podSelector: {}
  policyTypes: [Ingress]
EOF
     ;;
  7) kubectl -n "$NS" patch deploy app --type=json -p='[{"op":"add","path":"/spec/template/spec/containers/0/command","value":["ngnix","-g","daemon off;"]}]' >/dev/null ;;
  8) kubectl -n "$NS" set resources deploy app --requests=cpu=200 >/dev/null ;;
  9) kubectl -n "$NS" patch deploy app -p '{"spec":{"template":{"spec":{"nodeSelector":{"hardware":"quantum"}}}}}' >/dev/null ;;
esac

kubectl -n "$NS" scale deploy app --replicas=2 >/dev/null

echo "Something is wrong in namespace '$NS'. The app should serve http://app to pods labelled role=client."
echo "Fix it, then run: $0 --check"
