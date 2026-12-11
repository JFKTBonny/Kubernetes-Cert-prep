# Source this file to make your lab shell behave like a well-prepared exam shell:
#   source scripts/exam-shell.sh
# Add the same line to ~/.bashrc to make it permanent.
# shellcheck shell=bash

alias k=kubectl

# Completion for kubectl and the `k` alias (bash)
if [ -n "${BASH_VERSION:-}" ] && command -v kubectl >/dev/null 2>&1; then
  # shellcheck disable=SC1090
  source <(kubectl completion bash)
  complete -o default -F __start_kubectl k
fi

# Generate YAML:      k run web --image=nginx $do > web.yaml
export do="--dry-run=client -o yaml"
# Delete instantly:   k delete po web $now
export now="--force --grace-period=0"

# Quick namespace switch:  kn dev
kn() { kubectl config set-context --current --namespace="$1"; }

# Throwaway client pod:     ktmp wget -qO- -T2 http://web
ktmp() { kubectl run "tmp-$RANDOM" --image=busybox:1.36 --rm -it --restart=Never -- "$@"; }

# Vim settings for YAML (only add once)
if ! grep -q 'expandtab' ~/.vimrc 2>/dev/null; then
  echo 'set expandtab tabstop=2 shiftwidth=2 autoindent' >> ~/.vimrc
fi

echo "exam shell ready: k, \$do, \$now, kn <ns>, ktmp <cmd>"
echo "note: kn and ktmp are lab conveniences — they won't exist in the exam."
