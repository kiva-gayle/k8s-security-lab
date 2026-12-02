# Getting Started

## Table of Contents

- [1. Clone the repo](#1-clone-the-repo)
- [2. Create the VMs](#2-create-the-vms)
- [3. Prepare every node](#3-prepare-every-node)
- [4. Initialize the control plane](#4-initialize-the-control-plane)
- [5. Install Calico](#5-install-calico)
- [6. Join the workers](#6-join-the-workers)
- [7. Deploy the demo app](#7-deploy-the-demo-app)
- [8. Run the baseline kube-bench scan](#8-run-the-baseline-kube-bench-scan)
- [9. Snapshot the clean cluster](#9-snapshot-the-clean-cluster)
- [Troubleshooting](#troubleshooting)

<br>

## Prerequisites

Note: This exercise is done using a **macOS** host (tested on Apple Silicon) with **at least 10 GB of free RAM** for the three VMs and about **60 GB of free disk space**. 

<br>

**Software installed by the steps below**

| Tool | Version used | Where |
|---|---|---|
| [Homebrew](https://brew.sh) | latest | macOS host |
| [Git](https://git-scm.com/install/mac) | latest | macOS host |
| Multipass | latest | macOS host |
| Ubuntu Server | 24.04 LTS | each VM |
| containerd | Ubuntu package | each VM |
| kubeadm / kubelet / kubectl | v1.37 | each VM |
| cri-tools (`crictl`) | v1.37 | each VM |
| Calico | v3.33.1 | cluster |
| Helm | latest (snap) | `cp` |
| kube-bench | latest (`main` job manifest) | cluster |

<br>

## Steps

### 1. Clone the repo

```bash
git clone https://github.com/<your-username>/<your-repo>.git ~/k8s-lab
cd ~/k8s-lab
```

### 2. Create the VMs

```bash
brew install --cask multipass

multipass launch 24.04 --name cp      --cpus 2 --memory 4G --disk 20G
multipass launch 24.04 --name worker1 --cpus 2 --memory 3G --disk 20G
multipass launch 24.04 --name worker2 --cpus 2 --memory 3G --disk 20G

multipass list   # note each VM's IP address
```

### 3. Prepare every node

`node-prep.sh` disables swap, loads the required kernel modules, configures containerd, and installs the Kubernetes packages.

```bash
for n in cp worker1 worker2; do
  multipass transfer node-prep.sh $n:/home/ubuntu/
  multipass exec $n -- sudo K8S_VERSION=v1.37 bash /home/ubuntu/node-prep.sh
done

# Verify
for n in cp worker1 worker2; do multipass exec $n -- kubeadm version -o short; done
```

> Use the **minor** version only (`v1.37`, not `v1.37.2`). The package repository is organized by minor version.

### 4. Initialize the control plane

```bash
multipass shell cp

sudo kubeadm init --pod-network-cidr=10.244.0.0/16

mkdir -p $HOME/.kube
sudo cp /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config

kubectl get nodes   # cp shows NotReady until Calico is installed
```

> Save the `kubeadm join ...` command printed at the end. The pod CIDR `10.244.0.0/16` avoids overlapping with the Multipass VM network.

### 5. Install Calico

Run on `cp`:

```bash
kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/v3.33.1/manifests/v3_projectcalico_org.yaml
kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/v3.33.1/manifests/tigera-operator.yaml

curl -O https://raw.githubusercontent.com/projectcalico/calico/v3.33.1/manifests/custom-resources.yaml
sed -i 's#192.168.0.0/16#10.244.0.0/16#' custom-resources.yaml
kubectl create -f custom-resources.yaml

watch kubectl get tigerastatus   # wait until every component is AVAILABLE=True
```

### 6. Join the workers

```bash
# On cp, if you need a fresh join command:
sudo kubeadm token create --print-join-command

# On worker1 and worker2:
sudo kubeadm join <cp-ip>:6443 --token <token> --discovery-token-ca-cert-hash sha256:<hash>

# Back on cp:
kubectl label node worker1 node-role.kubernetes.io/worker=
kubectl label node worker2 node-role.kubernetes.io/worker=
kubectl get nodes   # all three Ready
```

### 7. Deploy the demo app

```bash
sudo snap install helm --classic

kubectl create namespace demo
helm repo add podinfo https://stefanprodan.github.io/podinfo
helm install podinfo podinfo/podinfo -n demo
```

Test from inside the cluster:

```bash
kubectl run curl -n demo --image=curlimages/curl -it --rm -- curl podinfo:9898
```

View in a browser on the host at `http://<cp-ip>:9898`:

```bash
kubectl port-forward -n demo svc/podinfo 9898:9898 --address 0.0.0.0
```


### 8. Run the baseline kube-bench scan

```bash
curl -O https://raw.githubusercontent.com/aquasecurity/kube-bench/main/job.yaml
cp job.yaml job-cp.yaml
cp job.yaml job-worker1.yaml
```

In each copy, rename the Job (`kube-bench-cp` / `kube-bench-worker1`) and add `nodeName: cp` (or `worker1`) directly below `hostPID: true`. Then:

```bash
kubectl apply -f job-cp.yaml -f job-worker1.yaml
kubectl wait --for=condition=complete job/kube-bench-cp job/kube-bench-worker1 --timeout=180s

kubectl logs job/kube-bench-cp      > baseline-cp.txt
kubectl logs job/kube-bench-worker1 > baseline-worker1.txt
grep -A5 "Summary total" baseline-*.txt

kubectl delete job kube-bench-cp kube-bench-worker1
```

Copy the reports to the host (run on macOS):

```bash
multipass transfer cp:/home/ubuntu/baseline-cp.txt cp:/home/ubuntu/baseline-worker1.txt ~/k8s-lab/reports/
```

### 9. Snapshot the clean cluster

```bash
multipass stop --all
for n in cp worker1 worker2; do multipass snapshot $n --name day1-complete; done
multipass start --all

# Roll back later with:
# multipass stop --all
# for n in cp worker1 worker2; do multipass restore $n.day1-complete --destructive; done
```
<br> 

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `curl: (22) ... error: 403` during node prep | Patch version in `K8S_VERSION` | Use the minor version only, e.g. `v1.37` |
| `kubectl` tries `localhost:8080` | No kubeconfig, or `kubectl` run with `sudo` | Copy `admin.conf` to `~/.kube/config`; run `kubectl` without `sudo` |
| `/etc/kubernetes/admin.conf` missing | `kubeadm init` did not finish | `sudo kubeadm reset -f`, then rerun `kubeadm init` |
| `crictl: command not found` | `cri-tools` not installed | `sudo apt-get install -y cri-tools` |
| Browser can't reach a VM IP on macOS | Browser lacks Local Network permission | System Settings → Privacy & Security → Local Network → enable the browser |