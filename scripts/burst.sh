#!/usr/bin/env bash
set -euo pipefail
N="${1:-30}"
echo "Firing $N concurrent requests (3s delay each, to pile up against the connection pool)..."
RESULTS=$(kubectl -n cb-demo exec debug -- sh -c \
  "for i in \$(seq 1 $N); do curl -s -o /dev/null -w '%{http_code}\n' http://vendor-mock.cb-demo.svc.cluster.local/delay/3 & done; wait")
echo "$RESULTS" | sort | uniq -c | sort -rn
echo
echo "200 = reached a pod and succeeded."
echo "503 = Envoy rejected it LOCALLY - the connection pool circuit breaker tripping, before ever reaching the vendor."
