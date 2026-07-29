#!/usr/bin/env bash
set -euo pipefail
kubectl -n cb-demo set env deployment/load-generator TARGET_STATUS=200
echo "Vendor set back to healthy. Ejected pods should recover within ~30s (baseEjectionTime)."
