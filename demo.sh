#!/usr/bin/env bash
# Presenter-friendly walkthrough - pauses between each step so you can talk
# while the audience looks at the terminal. Assumes ./start-docker-only.sh
# has already been run successfully.
set -euo pipefail

pause() { read -rp "   [press enter to continue] "; }
step() { echo; echo "=================================================="; echo "  $1"; echo "=================================================="; echo; }

step "STEP 0 - Baseline: everything healthy"
echo "Vendor is healthy, breaker CLOSED, no ejections. This is steady state."
./cb.sh status
pause

step "STEP 1 - Trip the CONNECTION POOL (active limit, no failures needed)"
echo "Firing 50 concurrent slow requests - watch some come back 503 INSTANTLY,"
echo "rejected by Envoy locally, before ever reaching a vendor-mock pod."
./cb.sh burst 50
pause

step "STEP 2 - Trip OUTLIER DETECTION (passive, based on real failures)"
echo "Flipping the vendor to fail. Watch the load-generator logs error out."
./cb.sh fail
sleep 3
./cb.sh logs &
LOGPID=$!
sleep 8
kill "$LOGPID" 2>/dev/null || true
echo
echo "Now checking which pod(s) got ejected:"
./cb.sh status
pause

step "STEP 3 - PROVE calls actually stopped reaching the ejected pod"
echo "Not trusting the breaker's word for it - checking the vendor pod's OWN"
echo "inbound log, and the caller's per-endpoint request totals."
./cb.sh proof
echo
echo "Wait ~15s, then run './cb.sh proof' again by hand and compare the numbers -"
echo "the ejected pod's counts should not have moved."
pause

step "STEP 4 - Recovery"
echo "Flipping the vendor back to healthy."
./cb.sh recover
echo "Waiting ~30s for baseEjectionTime to elapse..."
sleep 30
./cb.sh status
echo
echo "Ejected pod(s) should be back to HEALTHY, and rq_total should be climbing again."

step "Done"
echo "Optional: ./cb.sh kiali  (after ./cb.sh addons, one-time) for a visual replay of all of this."
