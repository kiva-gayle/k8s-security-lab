#!/usr/bin/env bash
# make-sa-kubeconfig.sh — build a kubeconfig that authenticates as a service account,
# so you can run real kubectl commands with only that account's permissions.
# Usage (on cp): bash scripts/make-sa-kubeconfig.sh deployer
#   then:        KUBECONFIG=~/deployer.kubeconfig kubectl get pods
# The token is short-lived (1 hour) and the file is written outside the repo on purpose.
set -euo pipefail

SA=${1:?Usage: $0 <service-account-name>}
NS=demo
OUT="$HOME/${SA}.kubeconfig"

SERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
CA_FILE=$(mktemp)
kubectl config view --raw --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' \
  | base64 -d > "$CA_FILE"
TOKEN=$(kubectl create token "$SA" -n "$NS" --duration=1h)

kubectl config set-cluster lab --server="$SERVER" --certificate-authority="$CA_FILE" \
  --embed-certs=true --kubeconfig="$OUT" >/dev/null
kubectl config set-credentials "$SA" --token="$TOKEN" --kubeconfig="$OUT" >/dev/null
kubectl config set-context "$SA" --cluster=lab --user="$SA" --namespace="$NS" --kubeconfig="$OUT" >/dev/null
kubectl config use-context "$SA" --kubeconfig="$OUT" >/dev/null

rm -f "$CA_FILE"
chmod 600 "$OUT"
echo "Wrote $OUT (token valid for 1 hour)"
echo "Try: KUBECONFIG=$OUT kubectl auth whoami"
