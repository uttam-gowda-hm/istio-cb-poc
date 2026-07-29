# Docker-only setup (no admin permissions needed)

Same POC, same manifests, same demo steps as `README.md` — the only
difference is *how* the cluster gets created. Nothing gets installed on your
host except what's already there: Docker.

## How it works

One "toolbox" container has `kind`, `kubectl`, and `istioctl` baked in, and
gets your Docker socket mounted (`-v /var/run/docker.sock:/var/run/docker.sock`).
That's what lets a `kind` command running *inside* a container create and
manage other containers (the kind cluster nodes) on your same Docker daemon —
they end up as sibling containers, not nested. This is a standard, documented
pattern (not a hack) for exactly your situation: Docker access, no ability to
install CLI tools on the host.

## Run it

```bash
chmod +x start-docker-only.sh shell.sh teardown-docker-only.sh
./start-docker-only.sh
```

This builds the toolbox image (one-time), starts the cluster, installs
Istio, and applies the base manifests — all via `docker exec` calls from your
host, so your host only ever needs to run `docker` itself.

## Running the demo

Use `README.md` Part 1 and Part 2 for the full walkthrough - but for routine
testing, use `./cb.sh` (see below) instead of typing each command by hand
inside `./shell.sh`.

## Simplified testing

Once `./start-docker-only.sh` has finished, don't enter the toolbox manually
for routine checks — use `./cb.sh` from your host instead:

```bash
./cb.sh status      # exact circuit breaker counters from Envoy, not guesswork
./cb.sh burst 50    # fires 50 concurrent requests, shows the 200/503 split
./cb.sh fail        # vendor starts failing
./cb.sh watch       # live-refreshing dashboard (updates every 2s)
./cb.sh recover     # vendor healthy again
./cb.sh logs        # tail the load generator
./cb.sh shell       # drop into the toolbox manually, if you need to
```

`./cb.sh status` reads Envoy's actual counters instead of eyeballing curl
output:
- `upstream_rq_pending_overflow` — exact count of requests the connection
  pool circuit breaker rejected
- `outlier_detection.ejections_active` — how many vendor-mock pods are
  currently ejected
- per-pod `health_flags` — which specific pod(s) are unhealthy right now

**Typical test sequence:**
```bash
./cb.sh watch          # leave this running in one terminal
# in another terminal:
./cb.sh burst 50       # trip the connection pool
./cb.sh fail           # trip outlier detection
# watch the dashboard: ejections_active should go from 0 -> 1+ within ~10-20s
./cb.sh recover        # wait ~30s, watch ejections_active drop back to 0
```

**Optional - a real GUI dashboard (Kiali):**
```bash
./cb.sh addons   # installs Prometheus/Grafana/Kiali into the cluster (one-time)
./cb.sh kiali    # port-forwards it to your Mac
```
Then open `http://localhost:20001` — Kiali shows a live traffic graph
between `load-generator` and `vendor-mock`, with ejected pods and error
rates visually highlighted. Much easier to put in front of your team than
terminal output.

## Teardown

```bash
./teardown-docker-only.sh
```

## If something's off

- `docker network connect kind cb-toolbox` failing → the `kind` network
  doesn't exist yet, meaning cluster creation itself failed. Check
  `docker exec cb-toolbox kind create cluster ...` output above it.
- Slow first run → the toolbox image build downloads kubectl/kind/istioctl,
  and `kind create cluster` pulls the Kubernetes node image. Both are cached
  after the first run.
- If your org's Docker Desktop also restricts mounting `/var/run/docker.sock`,
  this approach won't work either — at that point the constraint is Docker
  itself, not admin rights, and is worth flagging to whoever manages your
  laptop policy rather than working around further.
