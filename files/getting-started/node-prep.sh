#!/usr/bin/env bash
# node-prep.sh — prepare an Ubuntu 24.04 node for kubeadm (run on EVERY node)
# Usage: sudo K8S_VERSION=v1.xx ./node-prep.sh
#   Set K8S_VERSION to the current minor release from https://kubernetes.io/releases/
set -euo pipefail

if [[ -z "${K8S_VERSION:-}" ]]; then
  echo "Set K8S_VERSION, e.g. sudo K8S_VERSION=v1.xx ./node-prep.sh" >&2
  exit 1
fi

echo ">> Disabling swap"
swapoff -a
sed -i '/ swap / s/^/#/' /etc/fstab

echo ">> Loading kernel modules"
cat <<EOF >/etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF
modprobe overlay
modprobe br_netfilter

echo ">> Setting sysctl params for Kubernetes networking"
cat <<EOF >/etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sysctl --system >/dev/null

echo ">> Installing containerd"
apt-get update -y
apt-get install -y containerd apt-transport-https ca-certificates curl gpg
mkdir -p /etc/containerd
containerd config default > /etc/containerd/config.toml
# kubelet uses the systemd cgroup driver; containerd must match
sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
systemctl restart containerd
systemctl enable containerd

echo ">> Installing kubeadm, kubelet, kubectl, crictl (${K8S_VERSION})"
mkdir -p /etc/apt/keyrings
curl -fsSL "https://pkgs.k8s.io/core:/stable:/${K8S_VERSION}/deb/Release.key" \
  | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${K8S_VERSION}/deb/ /" \
  > /etc/apt/sources.list.d/kubernetes.list
apt-get update -y
apt-get install -y kubelet kubeadm kubectl cri-tools
apt-mark hold kubelet kubeadm kubectl
echo 'runtime-endpoint: unix:///run/containerd/containerd.sock' > /etc/crictl.yaml
systemctl enable --now kubelet

echo ">> Done. Node is ready for 'kubeadm init' (control plane) or 'kubeadm join' (worker)."