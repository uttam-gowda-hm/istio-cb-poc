#!/usr/bin/env bash
# Ground truth check: each vendor-mock pod's OWN sidecar access log. If a pod
# is truly ejected, its inbound log should go flat - not because the caller
# says so, but because nothing is arriving there at all.
set -euo pipefail
echo "Inbound requests logged in the last 15s, per vendor-mock pod:"
for p in $(kubectl -n cb-demo get pods -l app=vendor-mock -o jsonpath='{.items[*].metadata.name}'); do
  ip=$(kubectl -n cb-demo get pod "$p" -o jsonpath='{.status.podIP}')
  count=$(kubectl -n cb-demo logs "$p" -c istio-proxy --since=15s 2>/dev/null | wc -l | tr -d ' ')
  echo "  $p ($ip): $count"
done
echo
echo "A healthy pod's count should be non-zero and climbing each time you re-run this."
echo "An ejected pod's count should sit at (or near) 0 - genuinely receiving nothing."
echo
echo "Cross-check from the CALLER's side - per-endpoint request totals + health:"
CALLER=$(kubectl -n cb-demo get pod -l app=load-generator -o jsonpath='{.items[0].metadata.name}')
kubectl -n cb-demo exec "$CALLER" -c istio-proxy -- pilot-agent request GET clusters 2>/dev/null \
  | grep 'vendor-mock' | grep -E 'rq_total|health_flags'
echo
echo "Re-run this whole script ~15-20s later. A HEALTHY endpoint's rq_total climbs."
echo "An UNHEALTHY (ejected) endpoint's rq_total stays frozen at the same number."
