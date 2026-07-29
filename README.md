# Istio Circuit Breaking POC

Self-contained: spins up its own local cluster with `kind`, no shared infra
needed. Two things to demonstrate:

1. **Istio's own circuit breaking** (`DestinationRule` - `connectionPool` +
   `outlierDetection`) against an in-mesh "vendor" - this is Envoy doing
   protection at the network layer, independent of any app code.
2. **The egress visibility question** your senior raised - a live,
   side-by-side comparison of what Envoy can see for external calls with vs
   without TLS origination.

## Prerequisites

- Docker
- [`kind`](https://kind.sigs.k8s.io/)
- `kubectl`
- `istioctl` (the setup script will fetch it if missing)

## Setup

```bash
chmod +x setup.sh teardown.sh
./setup.sh
```

If `istioctl` had to be downloaded, add it to your `PATH` as instructed and
re-run `./setup.sh`.

---

## Part 1 — Istio's circuit breaker, in-mesh

`vendor-mock` is 3 replicas of `go-httpbin` (gives us `/status/{code}` and
`/delay/{n}` for free). `load-generator` hits it continuously. The
`DestinationRule` in `k8s/02-vendor-mock-destinationrule.yaml` is already
applied from setup.

**Watch it healthy:**
```bash
kubectl -n cb-demo logs -f deploy/load-generator
# should be a steady stream of "200 0.01Xs"
```

**Trip the connection-pool limit** (the *active* one - no failures needed,
just concurrency):
```bash
kubectl -n cb-demo exec debug -- sh -c \
  'for i in $(seq 1 20); do curl -s -o /dev/null -w "%{http_code}\n" http://vendor-mock.cb-demo.svc.cluster.local/delay/3 & done; wait'
```
With `http1MaxPendingRequests: 5`, once more than 5 requests are queued
waiting for a connection, Envoy starts returning `503` **itself**, locally,
without ever reaching a pod. This is the literal Envoy circuit breaker -
purely a "are we over the configured limit right now" check, no memory of
past failures, no states, resets the instant concurrency drops.

**Trip outlier detection** (the *passive* one - based on observed failures):
```bash
kubectl -n cb-demo set env deployment/load-generator TARGET_STATUS=503
kubectl -n cb-demo logs -f deploy/load-generator
```
After 3 consecutive 5xxs from a given pod, Envoy ejects *that pod* from the
load-balancing pool for 30s (`baseEjectionTime`), then reconsiders it. Check
which pods are currently ejected:
```bash
kubectl -n cb-demo exec debug -- curl -s \
  localhost:15000/clusters 2>/dev/null || true  # run from inside a sidecar-having pod instead:
kubectl -n cb-demo exec deploy/load-generator -c istio-proxy -- \
  pilot-agent request GET clusters | grep vendor-mock | grep -i outlier
```
Recover it:
```bash
kubectl -n cb-demo set env deployment/load-generator TARGET_STATUS=200
```

### Config reference

| Field | What it does |
|---|---|
| `connectionPool.tcp.maxConnections` | Per-pod cap on simultaneous TCP connections from this caller. |
| `connectionPool.http.http1MaxPendingRequests` | Cap on requests queued waiting for a free connection. Exceed it → instant local `503`, no network call made at all. |
| `connectionPool.http.maxRequestsPerConnection` | Forces connection cycling - limits how much one connection can be reused. |
| `outlierDetection.consecutive5xxErrors` | How many 5xxs in a row from one pod before it's ejected. |
| `outlierDetection.interval` | How often Envoy re-scans for ejection candidates. |
| `outlierDetection.baseEjectionTime` | How long an ejected pod sits out. Doubles on repeat ejections. |
| `outlierDetection.maxEjectionPercent` | Safety cap on how much of the pool can be ejected at once. **Set to 100 here only for demo visibility** - in production this should be well under 100, or a single bad vendor deploy could eject every healthy pod along with the bad ones. |

### Important architectural difference vs Resilience4j

Istio's outlier detection state is **local to each caller's own sidecar**.
If you have 10 pods calling `vendor-mock`, each one's Envoy independently
decides which vendor-mock pods look unhealthy *from its own vantage point* -
there's no shared, mesh-wide "the breaker is open" state the way a single
Resilience4j `CircuitBreaker` object is JVM-wide. Worth knowing before you
assume "the breaker tripped" means the same thing at both layers.

---

## Part 2 — The egress visibility question

This is the part that answers your senior's point directly.

**Step A - default (TLS passthrough):**
```bash
kubectl apply -f k8s/05-egress-passthrough.yaml
kubectl -n cb-demo exec debug -- curl -s -o /dev/null https://httpbin.org/status/503
kubectl -n cb-demo logs debug -c istio-proxy --tail=5
```
Look at the access log line. For passthrough TLS traffic, Envoy logs
connection-level info (bytes, duration, `TCP` flags) - **no HTTP method, no
path, no response code** for the actual `/status/503` call. Envoy never
decrypted it, so it never saw it.

**Step B - TLS origination (fixes it):**
```bash
kubectl apply -f k8s/06-egress-tls-origination.yaml
kubectl -n cb-demo exec debug -- curl -s -o /dev/null http://httpbin.org/status/503
kubectl -n cb-demo logs debug -c istio-proxy --tail=5
```
Note the call is now `http://`, not `https://` - the app (or in this case,
`curl` standing in for it) no longer does TLS at all; Envoy does it. This
time the access log line includes the real response code (`503`), the path
(`/status/503`), and latency - because Envoy is terminating plaintext HTTP
on the inbound side and originating TLS itself on the way out.

**This is the actual answer to "can we get this in prod, and is it easy":**
register the partner host via `ServiceEntry`, add a `DestinationRule` with
`tls.mode: SIMPLE`, and change the client to call `http://` instead of
`https://` for that host. No business logic changes - but every external
client's base URL needs the switch, and it needs testing per-partner since
some vendors are picky about SNI/cert validation during origination.

---

## How this fits with the Resilience4j work

Two different layers, worth running together rather than choosing one:

| | Resilience4j (app) | Istio (mesh) |
|---|---|---|
| Understands business vs infra failure | Yes - `record-exceptions`/`ignore-exceptions` | No - purely status-code/connection based |
| Fallback logic | Yes - custom fallback method, Pulsar nack, deferred queue | No - just fails the call or ejects the pod |
| Scope | Per named client, JVM-wide state | Per destination host, **per calling pod's sidecar** |
| Protects services that haven't adopted it | No | Yes - works even for legacy/unmigrated services |
| Visibility into external partners | Full - your code sees the exception | Only if `ServiceEntry` + TLS origination configured |

Istio-level protects the fleet even where app-level hasn't been rolled out
yet; app-level is where the actual business-aware fallback behavior lives.
Worth pitching as defense in depth, not either/or.

## Teardown

```bash
./teardown.sh
```
