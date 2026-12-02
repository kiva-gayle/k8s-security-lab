# Securing Kubernetes from the Ground Up

A three-node Kubernetes cluster built from scratch with `kubeadm` on Ubuntu VMs, then hardened step by step against the CIS Kubernetes Benchmark. The project shows how least-privilege RBAC, Pod Security Standards, default-deny NetworkPolicies and Kyverno admission policies reduce a real cluster's attack surface, measured with before-and-after `kube-bench` scans and tested from an attacker's point of view.

<br>

> **Status:** In progress. Updated continuously

<br>

## Architecture

```mermaid
flowchart TB
    subgraph host["macOS host (Apple Silicon) · Multipass / QEMU"]
        browser["Browser / Terminal"]

        subgraph net["VM network · 192.168.252.0/24"]
            subgraph cp["cp · control plane · 2 vCPU / 4 GB"]
                api["kube-apiserver :6443"]
                etcd["etcd"]
                sched["kube-scheduler"]
                cm["controller-manager"]
            end

            subgraph w1["worker1 · 2 vCPU / 3 GB"]
                k1["kubelet + containerd"]
                p1["podinfo pods"]
            end

            subgraph w2["worker2 · 2 vCPU / 3 GB"]
                k2["kubelet + containerd"]
                p2["podinfo pods"]
            end
        end
    end

    calico[["Calico CNI · pod network 10.244.0.0/16 · NetworkPolicy enforcement"]]

    browser -- "kubectl port-forward :9898 / NodePort :30080" --> cp
    api <--> etcd
    sched --> api
    cm --> api
    k1 -- "registers / reports" --> api
    k2 -- "registers / reports" --> api
    p1 <-. "pod-to-pod traffic" .-> calico
    p2 <-. "pod-to-pod traffic" .-> calico
```

<br>

**Key components**

| Component | Role |
|---|---|
| **Multipass** | Creates and snapshots the Ubuntu 24.04 VMs on macOS |
| **kubeadm** | Bootstraps the control plane and joins the worker nodes |
| **containerd** | Container runtime on every node (systemd cgroup driver) |
| **Calico** | Pod networking and NetworkPolicy enforcement |
| **Helm** | Deploys the demo workload ([podinfo](https://github.com/stefanprodan/podinfo)) |
| **kube-bench** | Scores the cluster against the CIS Kubernetes Benchmark |
| **Kyverno** | Admission policies that block insecure workloads *(planned)* |

<br>


## Table of Contents

<details>
<summary><a href="README-docs/getting-started.md">Getting Started</a></summary>

- <summary><a href="README-docs/getting-started.md#prerequisites">Prerequisites</a></summary>

    <details>
    <summary><a href="README-docs/getting-started.md#steps">Steps</a></summary>

    - [1. Clone the repo](README-docs/getting-started.md#1-clone-the-repo)
    - [2. Create the VMs](README-docs/getting-started.md#2-create-the-vms)
    - [3. Prepare every node](README-docs/getting-started.md#3-prepare-every-node)
    - [4. Initialize the control plane](README-docs/getting-started.md#4-initialize-the-control-plane)
    - [5. Install Calico](README-docs/getting-started.md#5-install-calico)
    - [6. Join the workers](README-docs/getting-started.md#6-join-the-workers)
    - [7. Deploy the demo app](README-docs/getting-started.md#7-deploy-the-demo-app)
    - [8. Run the baseline kube-bench scan](README-docs/getting-started.md#8-run-the-baseline-kube-bench-scan)
    - [9. Snapshot the clean cluster](README-docs/getting-started.md#9-snapshot-the-clean-cluster)
    - [Troubleshooting](README-docs/getting-started.md#troubleshooting)

    </details>

</details>

<details>
<summary><a href="README-docs/identity-and-access.md">Identity and Access</a></summary>

- <summary><a href="README-docs/identity-and-access.md#goal">Goal</a></summary>

    <details>
    <summary><a href="README-docs/identity-and-access.md#steps">Steps</a></summary>

    - [1. Mount the repo into the control-plane VM](README-docs/identity-and-access.md#1-mount-the-repo-into-the-control-plane-vm)
    - [2. Record the starting access posture](README-docs/identity-and-access.md#2-record-the-starting-access-posture)
    - [3. Apply the RBAC manifests](README-docs/identity-and-access.md#3-apply-the-rbac-manifests)
    - [4. Test every permission](README-docs/identity-and-access.md#4-test-every-permission)
    - [5. Sign in as each service account](README-docs/identity-and-access.md#5-sign-in-as-each-service-account)
    - [6. Disable automatic service account tokens](README-docs/identity-and-access.md#6-disable-automatic-service-account-tokens)
    - [7. Capture evidence and snapshot all three nodes](README-docs/identity-and-access.md#7-capture-evidence-and-snapshot-all-three-nodes)
    - [Troubleshooting](README-docs/identity-and-access.md#troubleshooting)

    </details>

</details>

- [Highlights](README-docs/identity-and-access.md#highlights)
- [Findings and Remaining Gaps](README-docs/identity-and-access.md#findings-and-remaining-gaps)

<br>

**Sections still to come:**

- Workload Hardening
- Network and Secrets
- Scanning and Policy
- Benchmark Findings


