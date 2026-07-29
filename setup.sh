#!/usr/bin/env bash
set -euo pipefail

echo "==> Creating kind cluster"
kind create cluster --config kind-config.yaml --name cb-istio-demo

if ! command -v istioctl &> /dev/null; then
  echo "==> Downloading istioctl"
  curl -L https://istio.io/downloadIstio | sh -
  echo "Add the printed istio-*/bin directory to your PATH, then re-run this script."
  exit 0
fi

echo "==> Installing Istio (demo profile - includes access logging + all CRDs)"
istioctl install --set profile=demo -y

echo "==> Applying base manifests (namespace, vendor-mock, circuit breaker, load generator, debug pod)"
kubectl apply -f k8s/00-namespace.yaml
kubectl apply -f k8s/01-vendor-mock.yaml
kubectl apply -f k8s/02-vendor-mock-destinationrule.yaml
kubectl apply -f k8s/03-load-generator.yaml
kubectl apply -f k8s/04-debug-pod.yaml

echo "==> Waiting for rollout"
kubectl -n cb-demo rollout status deployment/vendor-mock
kubectl -n cb-demo rollout status deployment/load-generator
kubectl -n cb-demo wait --for=condition=Ready pod/debug --timeout=60s

echo "==> Done. See README.md for the demo walkthrough."
