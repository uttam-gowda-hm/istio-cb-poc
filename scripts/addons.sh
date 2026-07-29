#!/usr/bin/env bash
set -euo pipefail
BRANCH="release-1.23"
for a in prometheus grafana kiali; do
  kubectl apply -f "https://raw.githubusercontent.com/istio/istio/$BRANCH/samples/addons/$a.yaml"
done
echo "Waiting for Kiali..."
kubectl -n istio-system rollout status deployment/kiali
echo "Now run, from your HOST terminal (not inside the toolbox): ./cb.sh kiali"
