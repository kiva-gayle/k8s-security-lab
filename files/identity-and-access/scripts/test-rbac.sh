#!/usr/bin/env bash
# test-rbac.sh — verify each service account can do exactly what it should, and nothing more.
# Usage (on cp): bash scripts/test-rbac.sh | tee reports/day2-rbac-tests.txt
# Exits non-zero if any check doesn't match the expected result.

PASS=0
FAIL=0

check() {
  local sa=$1 expect=$2 ns=$3; shift 3
  local actual
  actual=$(kubectl auth can-i "$@" -n "$ns" --as="system:serviceaccount:demo:${sa}" 2>/dev/null || true)
  if [[ "$actual" == "$expect" ]]; then
    printf "PASS  %-11s %-4s  %-45s (ns=%s)\n" "$sa" "$expect" "$*" "$ns"
    PASS=$((PASS + 1))
  else
    printf "FAIL  %-11s expected=%s got=%s  %s (ns=%s)\n" "$sa" "$expect" "$actual" "$*" "$ns"
    FAIL=$((FAIL + 1))
  fi
}

echo "== default service account (should have no API access) =="
check default    no  demo        list pods
check default    no  demo        get secrets

echo
echo "== app-reader =="
check app-reader yes demo        get pods
check app-reader yes demo        list services
check app-reader no  demo        get secrets
check app-reader no  demo        get pods --subresource=log
check app-reader no  demo        delete pods
check app-reader no  demo        create deployments.apps
check app-reader no  kube-system list pods

echo
echo "== deployer =="
check deployer   yes demo        create deployments.apps
check deployer   yes demo        patch deployments.apps
check deployer   yes demo        update deployments.apps --subresource=scale
check deployer   yes demo        get pods --subresource=log
check deployer   no  demo        get secrets
check deployer   no  demo        delete deployments.apps
check deployer   no  demo        create pods --subresource=exec
check deployer   no  demo        create rolebindings.rbac.authorization.k8s.io
check deployer   no  kube-system create deployments.apps

echo
echo "== auditor =="
check auditor    yes kube-system list pods
check auditor    yes demo        list deployments.apps
check auditor    yes demo        list clusterrolebindings.rbac.authorization.k8s.io
check auditor    no  kube-system get secrets
check auditor    no  demo        get pods --subresource=log
check auditor    no  demo        delete pods
check auditor    no  demo        create pods --subresource=exec

echo
echo "== Summary: ${PASS} passed, ${FAIL} failed =="
[[ $FAIL -eq 0 ]]