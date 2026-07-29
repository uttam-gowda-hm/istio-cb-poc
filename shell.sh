#!/usr/bin/env bash
set -euo pipefail
docker exec -it -e KUBECONFIG=/workspace/kubeconfig-internal cb-toolbox bash
