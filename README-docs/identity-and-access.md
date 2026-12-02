# Identity and Access (RBAC)

### Goal:
Replace "everyone is admin" with least-privilege identities. Every workload and person gets only the permissions its job needs, and every permission (and every denial) is proven with automated tests.

<br>

### Highlights

- Designed **three least-privilege service accounts** modeled on real roles: a monitoring tool, a CI/CD pipeline, and a security auditor.
- Wrote an **automated RBAC test suite** of 25 checks covering both what each identity *can* and *cannot* do. Result: **25/25 passed** (see [`reports/rbac-tests.txt`](../files/identity-and-access/reports/rbac-tests.txt)).
- **Removed automatic API tokens** from application pods, shrinking what an attacker gets from a compromised container.
- Used **short-lived (1-hour) tokens** instead of long-lived secrets for testing service account access.
- Identified a **privilege escalation path that RBAC alone cannot close** and mapped it to the controls that will (Day 3 and Day 5).

### Identities

| Service account | Represents | Scope | Allowed | Explicitly denied |
|---|---|---|---|---|
| `app-reader` | Monitoring tool | `demo` namespace | Read pods, services, configmaps, endpoints | Secrets, pod logs, any write |
| `deployer` | CI/CD pipeline | `demo` namespace | Create/update Deployments, Services, ConfigMaps; scale; read pods and logs | Secrets, delete, `exec`, RBAC changes, other namespaces |
| `auditor` | Security reviewer | Cluster-wide | Read workloads, nodes, NetworkPolicies, and all RBAC objects | Secrets, pod logs, any write, `exec` |

**Mapping to AWS IAM:** a Role is like an IAM policy, a RoleBinding is like attaching that policy, a ServiceAccount is like an IAM role assumed by a workload, and a ClusterRole is like a policy that applies account-wide rather than to one resource group.

<br>

## Steps

### 1. Mount the repo into the control-plane VM
so manifests edited on the host and reports generated in the cluster stay in version control.

```bash
# On the Mac, from the repo root
multipass mount "$(pwd)" cp:/home/ubuntu/k8s-lab
```

<br>

### 2. Record the starting access posture
before making changes.

```bash
kubectl get serviceaccounts -n demo
kubectl auth can-i --list --as=system:serviceaccount:demo:default -n demo
kubectl get clusterrolebindings -o wide | grep cluster-admin

cluster-admin                                                        ClusterRole/cluster-admin                                                           6d3h                                    system:masters
kubeadm:cluster-admins                                               ClusterRole/cluster-admin                                                           6d3h                                    kubeadm:cluster-admins
```

<!-- TODO: note which subjects held cluster-admin in your baseline -->

### 3. Apply the RBAC manifests
Location: [`files/identity-and-access/manifests/rbac/`](../files/identity-and-access/manifests/rbac/).

```bash
kubectl apply -f <path>/manifests/rbac/
```

| File | Contents |
|---|---|
| `01-serviceaccounts.yaml` | The three service accounts, with token automount disabled |
| `02-app-reader.yaml` | Namespaced read-only Role + RoleBinding |
| `03-deployer.yaml` | Namespaced deploy Role + RoleBinding |
| `04-auditor.yaml` | `security-auditor` ClusterRole + ClusterRoleBinding |

<br>

### 4. Test every permission 
with `kubectl auth can-i` using [`scripts/test-rbac.sh`](../files/identity-and-access/scripts/test-rbac.sh), which compares the API server's answer to the expected answer for each check.

```bash
bash scripts/test-rbac.sh | tee reports/rbac-tests.txt
# == Summary: 25 passed, 0 failed ==
```

<br>

### 5. Sign in as each service account 
with a short-lived token ([`scripts/make-sa-kubeconfig.sh`](../files/identity-and-access/scripts/make-sa-kubeconfig.sh)) to confirm real requests are allowed or denied, not just simulated ones.

```bash
bash scripts/make-sa-kubeconfig.sh deployer
export KUBECONFIG=~/deployer.kubeconfig
kubectl auth whoami                               # system:serviceaccount:demo:deployer
kubectl scale deployment podinfo --replicas=3     # allowed
kubectl get secrets                               # Forbidden
kubectl get pods -n kube-system                   # Forbidden
unset KUBECONFIG
```

<br>

### 6. Disable automatic service account tokens
for the application's pods.

```bash
kubectl patch serviceaccount default -n demo -p '{"automountServiceAccountToken": false}'
kubectl rollout restart deployment podinfo -n demo
kubectl get pod -n demo -l app.kubernetes.io/name=podinfo \
  -o jsonpath='{.items[0].spec.volumes[*].name}'   # kube-api-access volume no longer present
```

<br>

### 7. Capture evidence and snapshot all three nodes

```bash
multipass stop --all
for n in cp worker1 worker2; do multipass snapshot $n --name day2-complete; done
multipass list --snapshots      # confirm all three have day2-complete
```

<br>

### Findings and Remaining Gaps

| # | Finding | Risk | Status |
|---|---|---|---|
| 1 | **Creating workloads = indirect privilege escalation.** `deployer` cannot read Secrets, but it *can* create Deployments, and a Deployment can launch a pod that mounts any Secret in the namespace, runs as root, or mounts the host filesystem. | High | **Open.** RBAC cannot express "create pods, but only safe ones." Mitigated on Day 3 (Pod Security Standards) and Day 5 (Kyverno admission policies). |
| 2 | **Every pod received an API token by default.** A compromised container could use it to query the API server. | Medium | **Fixed** for `demo`: automount disabled on the default and custom service accounts. |
| 3 | **Pod logs can leak sensitive data** (tokens, connection strings, PII printed by apps). | Medium | **Mitigated by design:** `pods/log` excluded from `app-reader` and `auditor`. |
| 4 | **Long-lived credentials.** Static service account token Secrets never expire. | Medium | **Mitigated:** testing used the TokenRequest API (`kubectl create token`, 1-hour expiry); generated kubeconfigs are stored outside the repo with `600` permissions. |
| 5 | **No API audit logging.** kubeadm does not enable an audit policy by default, so there is no record of *who* did *what*. | Medium | **Open.** Candidate for Day 6 (also a CIS Benchmark finding). |
| 6 | **ConfigMaps are readable by `auditor` and writable by `deployer`.** Fine for this app, but ConfigMaps are often misused to store secrets, and write access can change another app's behavior. | Low | **Accepted.** Documented; would be restricted with `resourceNames` in a multi-app namespace. |
| 7 | **`auth can-i` only evaluates RBAC.** A "yes" does not mean the request will succeed; admission controllers can still reject it. | Info | Noted for Day 3 and Day 5 testing, which validate admission separately. |

<br>

**Design decisions worth noting**

- The deployer has **no `delete` verb**. Rollbacks happen by re-applying a known-good version, which keeps the pipeline from destroying resources.
- No identity has the **`escalate`, `bind`, or `impersonate` verbs**, or any access to RBAC objects except the auditor's read-only view. These verbs let an identity grant itself more access.
- The auditor uses a **ClusterRole** (needs every namespace), while the app identities use namespaced **Roles**, which limits damage if one is compromised.

<br>

### Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Source path ... does not exist` on `multipass mount` | First argument must be the **host** path; second is the path inside the VM | `multipass mount "$(pwd)" cp:/home/ubuntu/k8s-lab` from the repo root |
| `rollout status` hangs on `old replicas are pending termination`; pods stuck `Pending` / `Terminating` | Worker VMs were stopped. The control plane still answers `kubectl`, which hides the problem | `multipass start --all`, wait for `kubectl get nodes` to show `Ready`; pods recover automatically |
| `kubectl` as a service account returns `Unauthorized` | The 1-hour token expired | Rerun `scripts/make-sa-kubeconfig.sh <name>` |
| `test-rbac.sh` stops early | `kubectl auth can-i` exits non-zero on "no," which aborts scripts run with `set -e` | The script captures each answer and never uses `set -e` |
| Mount missing after a restart | Stopping a VM disconnects its mounts | Rerun the `multipass mount` command after `multipass start --all` |

**Operational lessons**

- Always start and stop **all three VMs together** (`multipass start --all` / `stop --all`).
- **Snapshot all nodes at once.** etcd on the control plane and the kubelets on the workers must match; restoring one node alone leaves the cluster inconsistent.
- **VM snapshots are not committed to this repo.** The disk images are several GB and contain the cluster CA private key, the admin kubeconfig, and every Secret in etcd. The repo instead keeps text evidence of each snapshot's state in [`files/identity-and-access/snapshots/`](../files/identity-and-access/snapshots/).

<br>

### Artifacts

| Path | Description |
|---|---|
| [`manifests/rbac/`](../files/identity-and-access/manifests/rbac/) | Service accounts, Roles, RoleBindings, ClusterRole |
| [`scripts/test-rbac.sh`](../files/identity-and-access/scripts/test-rbac.sh) | Automated allow/deny test suite (25 checks) |
| [`scripts/make-sa-kubeconfig.sh`](../files/identity-and-access/scripts/make-sa-kubeconfig.sh) | Builds a short-lived kubeconfig for any service account |
| [`reports/rbac-tests.txt`](../files/identity-and-access/reports/rbac-tests.txt) | Test results |
| [`files/identity-and-access/snapshots/`](../files/identity-and-access/snapshots/) | Snapshot list and cluster state at the end of this section |