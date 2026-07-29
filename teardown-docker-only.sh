#!/usr/bin/env bash
set -euo pipefail
docker exec cb-toolbox kind delete cluster --name cb-istio-demo || true
docker rm -f cb-toolbox || true
