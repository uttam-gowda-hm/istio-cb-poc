#!/usr/bin/env bash
set -euo pipefail
kubectl -n cb-demo set env deployment/load-generator TARGET_STATUS=503
echo "Vendor now returning 503. Watch it trip with: ./cb.sh watch"
