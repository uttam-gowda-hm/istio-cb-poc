#!/usr/bin/env bash
set -euo pipefail
POD=$(kubectl -n cb-demo get pod -l app=load-generator -o jsonpath='{.items[0].metadata.name}')
TARGET=$(kubectl -n cb-demo get deployment load-generator -o jsonpath='{.spec.template.spec.containers[0].env[0].value}' 2>/dev/null || echo "?")

echo "Vendor mock currently set to return: $TARGET"
echo
echo "== Connection pool (active circuit breaker - trips instantly on concurrency, no failures needed) =="
kubectl -n cb-demo exec "$POD" -c istio-proxy -- curl -s localhost:15000/stats \
  | grep 'vendor-mock' \
  | grep -E 'circuit_breakers\.default\.(remaining_pending|remaining_cx)|upstream_rq_pending_overflow|upstream_cx_overflow' \
  || echo "  (no data yet - run ./cb.sh burst first)"
echo
echo "== Outlier detection (passive circuit breaker - trips on observed 5xx) =="
kubectl -n cb-demo exec "$POD" -c istio-proxy -- curl -s localhost:15000/stats \
  | grep 'vendor-mock' | grep 'outlier_detection' \
  || echo "  (no data yet)"
echo
echo "== Per-pod health, as seen by this caller's own sidecar =="
kubectl -n cb-demo exec "$POD" -c istio-proxy -- pilot-agent request GET clusters 2>/dev/null \
  | grep 'vendor-mock' | grep 'health_flags' \
  || echo "  (no data yet)"
