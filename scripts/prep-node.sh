#!/usr/bin/env bash
# Prepares an Ubuntu/Debian VM to become a kubeadm node (control plane or worker).
# Mirrors the official "Installing kubeadm" + "Container Runtimes" docs.
#
#   sudo K8S_MINOR=v1.37 bash prep-node.sh
#
# Read it before running: each step is something the CKA can ask you to do by hand.
set -euo pipefail

K8S_MINOR="${K8S_MINOR:-v1.37}"   # pkgs.k8s.io has one repository per minor version

if [[ $EUID -ne 0 ]]; then
  echo "Run as root (sudo)." >&2
  exit 1
fi

echo ">> 1. Disable swap (kubelet refuses to start with swap unless configured for it)"
swapoff -a
sed -ri '/\sswap\s/s/^#?/#/' /etc/fstab

echo ">> 2. Kernel modules: overlay (container layers), br_netfilter (bridged traffic seen by iptables)"
cat > /etc/modules-load.d/k8s.conf <<'EOF'
overlay
br_netfilter
EOF
modprobe overlay
modprobe br_netfilter

echo ">> 3. sysctl: enable IPv4 forwarding (and bridge netfilter hooks used by many CNIs)"
cat > /etc/sysctl.d/k8s.conf <<'EOF'
net.ipv4.ip_forward = 1
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
EOF
sysctl --system >/dev/null

echo ">> 4. Container runtime: containerd with the systemd cgroup driver"
apt-get update -q
apt-get install -y -q containerd apt-transport-https ca-certificates curl gpg
mkdir -p /etc/containerd
containerd config default > /etc/containerd/config.toml
# kubeadm configures the kubelet with cgroupDriver: systemd — the runtime must match.
sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
if ! grep -q 'SystemdCgroup = true' /etc/containerd/config.toml; then
  echo "WARNING: could not set SystemdCgroup = true automatically." >&2
  echo "         Set it in /etc/containerd/config.toml under the runc runtime options." >&2
fi
systemctl restart containerd
systemctl enable containerd

echo ">> 5. Kubernetes package repository for ${K8S_MINOR}"
install -d -m 755 /etc/apt/keyrings
curl -fsSL "https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/Release.key" \
  | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/ /" \
  > /etc/apt/sources.list.d/kubernetes.list

echo ">> 6. kubeadm, kubelet, kubectl — installed and held (upgrades are deliberate)"
apt-get update -q
apt-get install -y -q kubelet kubeadm kubectl
apt-mark hold kubelet kubeadm kubectl
systemctl enable kubelet   # it will crash-loop until `kubeadm init/join` — that's expected

echo ">> 7. crictl talks to containerd"
cat > /etc/crictl.yaml <<'EOF'
runtime-endpoint: unix:///run/containerd/containerd.sock
image-endpoint: unix:///run/containerd/containerd.sock
EOF

echo
kubeadm version -o short
echo "Node prepared. Control plane: kubeadm init ...   Worker: kubeadm join ..."
