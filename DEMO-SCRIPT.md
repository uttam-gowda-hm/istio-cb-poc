# Demo script — Istio circuit breaking

Run of show for presenting this live. Total time: ~10-12 minutes including
talk time. Two terminals side by side: one running `./cb.sh watch`, the
other for driving the demo.

---

## 0. Before the meeting

```bash
./start-docker-only.sh
```
Let this finish *before* people join — first run pulls images and takes a
few minutes. Confirm it's healthy:
```bash
./cb.sh status
```
Should show no errors (may say "no data yet" if traffic hasn't started -
that's fine, `load-generator` is already running in the background).

---

## 1. Baseline (30s)

**Terminal A:**
```bash
./cb.sh watch
```
Leave this running for the rest of the demo - it refreshes every 2s.

**Say:** "This is `load-generator` calling a mock vendor, continuously,
through Istio's sidecar. Right now everything's healthy - just a baseline
before we break anything."

---

## 2. Connection-pool circuit breaker (2 min)

This is the *active* one - trips purely on concurrency, no failures needed.

**Terminal B:**
```bash
./cb.sh burst 50
```

**Say, pointing at the output:** "50 concurrent requests, each one asking
the vendor to hang for 3 seconds. The config caps pending requests at 5 -
anything past that gets an instant `503` from Envoy itself, before it ever
reaches a vendor pod." Point out the 200/503 split in the output.

**Then run:**
```bash
./cb.sh status
```
**Point at:** `upstream_rq_pending_overflow` - the exact count of requests
Envoy rejected locally. **Say:** "This is a resource limit, not a health
judgment. It doesn't care if the vendor is fine - it just won't let more
than N requests queue up at once. Think of it as the mesh-level version of
a bulkhead."

---

## 3. Outlier detection - the "real" circuit breaker (3 min)

This is the *passive* one - based on observed failures, with actual
open/recover behavior.

```bash
./cb.sh fail
```

**Say:** "Now the vendor starts actually failing - 503s, same as a real
partner outage." Watch Terminal A (`./cb.sh watch`) - within ~10-20s,
`outlier_detection.ejections_active` should go from 0 to 1 (or more), and
one endpoint's `health_flags` should flip to unhealthy.

**Say:** "Istio just pulled that specific pod out of rotation on its own -
no code change, no app awareness. It happened because 3 requests in a row
came back 5xx from that one instance."

### Prove it's not just a status flag

```bash
./cb.sh proof
```
Run it once now, then again in ~15s.

**Say, pointing at the diff:** "This isn't me telling you it's ejected -
this is that pod's *own* access log. Its request count barely moved between
the two runs, while the healthy pods' counts kept climbing. Nothing is
actually reaching it."

---

## 4. Recovery (1 min)

```bash
./cb.sh recover
```
Wait ~30s (`baseEjectionTime`), then check:
```bash
./cb.sh status
```
`ejections_active` should drop back to 0.

**Say:** "No manual intervention. Once the vendor's healthy again, Istio
puts the pod back in rotation on its own timeline, not because someone ran a
runbook."

---

## 5. The egress visibility question (3 min)

This is the part that answers the "can we even see this for external
partners" question. Run from `./shell.sh` (needs `istioctl`/raw `kubectl
apply`, not wrapped in `cb.sh` yet):

```bash
./shell.sh
```

**Step A - default (opaque):**
```bash
kubectl apply -f k8s/05-egress-passthrough.yaml
kubectl -n cb-demo exec debug -- curl -s -o /dev/null https://httpbin.org/status/503
kubectl -n cb-demo logs debug -c istio-proxy --tail=5
```
**Say, pointing at the log line:** "No response code, no path - Envoy never
decrypted this, it only sees encrypted bytes going out. This is the current
state for every external partner call we make today."

**Step B - fixed (TLS origination):**
```bash
kubectl apply -f k8s/06-egress-tls-origination.yaml
kubectl -n cb-demo exec debug -- curl -s -o /dev/null http://httpbin.org/status/503
kubectl -n cb-demo logs debug -c istio-proxy --tail=5
```
**Say:** "Same call, but now the app talks plain HTTP to the sidecar and
lets Envoy do the TLS. Same log, now shows the real 503 and the path. This
is the actual fix - a `ServiceEntry` + `DestinationRule` per partner, plus
switching each client's base URL from `https://` to `http://`."

---

## 6. Optional - visual close (2 min, if time allows)

```bash
./cb.sh addons   # one-time, skip if already installed
./cb.sh kiali
```
Open `http://localhost:20001` and pull up the traffic graph between
`load-generator` and `vendor-mock`. Trigger `./cb.sh fail` again from
another terminal and watch the graph highlight the failing edge live -
better closing visual than terminal output for a room.

---

## Wrap-up talking points

- This is **network-layer** protection - works even for services that
  haven't adopted Resilience4j, and it's the same mechanism regardless of
  language/framework.
- It does **not** replace app-level circuit breaking - it can't tell a
  business rejection from an infra failure, and it has no fallback logic.
  Both layers together = defense in depth, not either/or.
- Getting this for **external partners** specifically needs the
  `ServiceEntry` + TLS origination pattern from Part 5 - a real but
  well-documented change, not a research project.
- Recommend: pilot this DestinationRule pattern on one non-critical internal
  service first, tune `outlierDetection`/`connectionPool` thresholds off
  real traffic, then extend to partner calls via TLS origination.
