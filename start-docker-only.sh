#!/usr/bin/env bash
# Only requirement to run this script: Docker. No kind/kubectl/istioctl on
# the host - they all live and run inside the toolbox container instead,
# which reaches your Docker daemon through the mounted socket.
set -euo pipefail
IMAGE=cb-istio-toolbox
CONTAINER=cb-toolbox
KC="KUBECONFIG=/workspace/kubeconfig-internal"

echo "==> Building toolbox image (one-time, cached after first run)"
docker build -t "$IMAGE" -f Dockerfile.toolbox .

echo "==> Starting toolbox container"
docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
docker run -d --name "$CONTAINER" \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$PWD":/workspace \
  -w /workspace \
  -p 20001:20001 \
  -p 3000:3000 \
  "$IMAGE" sleep infinity

echo "==> Creating kind cluster (runs as a sibling container on your Docker daemon)"
docker exec "$CONTAINER" kind create cluster --config kind-config.yaml --name cb-istio-demo

echo "==> Joining the toolbox to kind's docker network"
docker network connect kind "$CONTAINER"
docker exec "$CONTAINER" sh -c "kind get kubeconfig --name cb-istio-demo --internal > /workspace/kubeconfig-internal"
docker exec "$CONTAINER" sh -c "kind get kubeconfig --name cb-istio-demo > /workspace/kubeconfig-external"
echo "    -> wrote ./kubeconfig-external - use this to run kubectl directly from your Mac terminal (see below)"

echo "==> Installing Istio"
docker exec -e "$KC" "$CONTAINER" istioctl install --set profile=demo -y

echo "==> Applying manifests"
for f in 00-namespace 01-vendor-mock 02-vendor-mock-destinationrule 03-load-generator 04-debug-pod; do
  docker exec -e "$KC" "$CONTAINER" kubectl apply -f "k8s/$f.yaml"
done

echo "==> Waiting for rollout"
docker exec -e "$KC" "$CONTAINER" kubectl -n cb-demo rollout status deployment/vendor-mock
docker exec -e "$KC" "$CONTAINER" kubectl -n cb-demo rollout status deployment/load-generator

echo "==> Done. Run ./shell.sh to get a shell inside the toolbox, then follow README-docker-only.md"
