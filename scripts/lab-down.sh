#!/usr/bin/env bash
# Deletes the kind practice cluster.
set -euo pipefail
kind delete cluster --name cert-prep
