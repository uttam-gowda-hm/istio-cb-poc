#!/usr/bin/env bash
# One command, run from your host (Mac terminal) - no need to ./shell.sh in
# manually every time. Requires the toolbox container to already be running
# (./start-docker-only.sh).
set -euo pipefail
CONTAINER=cb-toolbox
KC="KUBECONFIG=/workspace/kubeconfig-internal"
CMD="${1:-status}"
shift || true

case "$CMD" in
  status)
    docker exec -e "$KC" "$CONTAINER" bash scripts/status.sh
    ;;
  proof)
    docker exec -e "$KC" "$CONTAINER" bash scripts/prove-no-traffic.sh
    ;;
  burst)
    docker exec -e "$KC" "$CONTAINER" bash scripts/burst.sh "$@"
    ;;
  fail)
    docker exec -e "$KC" "$CONTAINER" bash scripts/fail.sh
    ;;
  recover)
    docker exec -e "$KC" "$CONTAINER" bash scripts/recover.sh
    ;;
  watch)
    docker exec -it -e "$KC" "$CONTAINER" bash scripts/watch.sh
    ;;
  logs)
    docker exec -e "$KC" "$CONTAINER" kubectl -n cb-demo logs -f deploy/load-generator
    ;;
  addons)
    docker exec -e "$KC" "$CONTAINER" bash scripts/addons.sh
    ;;
  kiali)
    docker exec -d -e "$KC" "$CONTAINER" kubectl -n istio-system port-forward --address 0.0.0.0 svc/kiali 20001:20001
    sleep 2
    echo "Open: http://localhost:20001  (Ctrl+C won't stop it - re-run ./start-docker-only.sh or restart the toolbox to kill it)"
    ;;
  shell)
    docker exec -it -e "$KC" "$CONTAINER" bash
    ;;
  *)
    echo "Usage: ./cb.sh [status|proof|burst [N]|fail|recover|watch|logs|addons|kiali|shell]"
    exit 1
    ;;
esac
