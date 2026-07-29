#!/usr/bin/env bash
# Runs the full circuit-breaker test end to end, with clear pass/fail-style
# output at each step. Run this from inside the toolbox (./shell.sh), or via:
#   docker exec -it -e KUBECONFIG=/workspace/kubeconfig-internal cb-toolbox \
#     bash test-circuit-breaker.sh
set -euo pipefail

section() { echo; echo "=========================================="; echo "$1"; echo "=========================================="; }

section "1. Baseline check"
kubectl -n cb-demo exec deploy/load-generator -- sh -c \
  'for i in 1 2 3; do curl -s -o /dev/null -w "%{http_code} "  http://vendor-mock.cb-demo.svc.cluster.local/status/200; done; echo'
echo "-> expect: 200 200 200"

section "2. Connection-pool limit (active circuit breaking, no failures needed)"
RESULTS=$(kubectl -n cb-demo exec debug -- sh -c \
  'for i in $(seq 1 30); do curl -s -o /dev/null -w "%{http_code}\n" http://vendor-mock.cb-demo.svc.cluster.local/delay/3 & done; wait')
COUNT_503=$(echo "$RESULTS" | grep -c 503 || true)
COUNT_200=$(echo "$RESULTS" | grep -c 200 || true)
echo "30 concurrent requests -> $COUNT_200 succeeded (200), $COUNT_503 rejected locally (503)"
if [ "$COUNT_503" -gt 0 ]; then
  echo "PASS: Envoy's connectionPool limit rejected excess requests without hitting a pod."
else
  echo "NOTE: no 503s seen - try raising the burst size or lowering http1MaxPendingRequests in the DestinationRule."
fi

section "3. Outlier detection (passive circuit breaking, based on observed failures)"
kubectl -n cb-demo set env deployment/load-generator TARGET_STATUS=503
echo "Vendor now failing. Polling endpoint health every 5s for up to 40s..."
for i in 1 2 3 4 5 6 7 8; do
  sleep 5
  UNHEALTHY=$(istioctl proxy-config endpoint deploy/load-generator \
    --cluster "outbound|80||vendor-mock.cb-demo.svc.cluster.local" -o json 2>/dev/null \
    | grep -c '"health_status": "UNHEALTHY"' || true)
  echo "  [$(($i*5))s] unhealthy endpoints: $UNHEALTHY / 3"
  if [ "$UNHEALTHY" -gt 0 ]; then
    echo "PASS: at least one vendor-mock pod was ejected from the load-balancing pool."
    break
  fi
done

section "4. Recovery"
kubectl -n cb-demo set env deployment/load-generator TARGET_STATUS=200
echo "Vendor healthy again. Waiting for baseEjectionTime (30s) then re-checking..."
sleep 32
UNHEALTHY=$(istioctl proxy-config endpoint deploy/load-generator \
  --cluster "outbound|80||vendor-mock.cb-demo.svc.cluster.local" -o json 2>/dev/null \
  | grep -c '"health_status": "UNHEALTHY"' || true)
echo "unhealthy endpoints now: $UNHEALTHY / 3"
if [ "$UNHEALTHY" -eq 0 ]; then
  echo "PASS: all pods reinstated - breaker recovered on its own, no manual intervention."
else
  echo "Still recovering - re-run: istioctl proxy-config endpoint deploy/load-generator --cluster \"outbound|80||vendor-mock.cb-demo.svc.cluster.local\""
fi

section "Done"
