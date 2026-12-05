#!/usr/bin/env bash
set -euo pipefail

mkdir -p "$ARTIFACTS"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "$1" in
  source)
    [[ "$(git rev-parse HEAD)" == "$SOURCE_SHA" ]]
    [[ "$(git rev-parse 'HEAD^{tree}')" == "$SOURCE_TREE" ]]
    [[ -z "$(git status --porcelain)" ]]
    git rev-parse HEAD 'HEAD^{tree}' > "$ARTIFACTS/tested-source.txt"
    uname -a > "$ARTIFACTS/host.txt"
    lscpu >> "$ARTIFACTS/host.txt"
    free -h >> "$ARTIFACTS/host.txt"
    ;;
  kvm)
    .github/scripts/upgrade-e2e/enable-kvm.sh
    sudo udevadm settle --timeout=30
    stat /dev/kvm
    [[ -c /dev/kvm && -r /dev/kvm && -w /dev/kvm ]]
    ;;
  nfs)
    sudo modprobe nfs
    sudo modprobe nfsd
    ;;
  demos)
    go run ./cmd/ate-setup --kind deploy demo counter-microvm
    go run ./cmd/ate-setup --kind deploy demo egress-microvm
    ;;
  tests)
    observers=()
    stop_observers() {
      local pid
      for pid in "${observers[@]}"; do
        kill "$pid" 2>/dev/null || true
      done
      for pid in "${observers[@]}"; do
        wait "$pid" 2>/dev/null || true
      done
    }
    trap stop_observers EXIT
    kubectl --context kind-kind exec -i -n ate-system postgres-0 -c postgres -- \
      env PGAPPNAME=lease-ci-observer psql -X -U postgres -d atepg -A -t \
      < "$script_dir/database-watch.sql" > "$ARTIFACTS/postgres-activity.log" 2>&1 &
    observers+=("$!")
    kubectl --context kind-kind logs -n ate-system -l app=ate-api-server \
      --all-containers --prefix --timestamps --tail=-1 --follow --max-log-requests=10 \
      > "$ARTIFACTS/api-stream.log" 2>&1 &
    observers+=("$!")
    export E2E_JUNIT_FILE="$ARTIFACTS/e2e-microvm.xml"
    set +e
    hack/run-e2e-kind.sh -args --no-color --preview="$ATE_PREVIEW"
    result=$?
    set -e
    printf '%s\n' "$result" > "$ARTIFACTS/e2e.exit"
    exit "$result"
    ;;
  diagnostics)
    kubectl --context kind-kind get workerpool,pods -A -o wide > "$ARTIFACTS/resources.txt" 2>&1 || true
    kubectl --context kind-kind get events -A --sort-by=.metadata.creationTimestamp > "$ARTIFACTS/events.txt" 2>&1 || true
    mkdir -p "$ARTIFACTS/pod-logs"
    kubectl --context kind-kind get pods -A \
      -o 'custom-columns=:.metadata.namespace,:.metadata.name' --no-headers \
      | while read -r namespace name; do
          kubectl --context kind-kind logs -n "$namespace" "$name" \
            --all-containers --prefix --timestamps --tail=-1 \
            > "$ARTIFACTS/pod-logs/$namespace-$name.log" 2>&1 || true
        done
    ;;
  verify)
    go -C tools/junittool run . verify -manifest "$ARTIFACTS/expected-junit.txt"
    python3 "$script_dir/verify-result.py" "$ARTIFACTS/e2e-microvm.json"
    ;;
  report)
    go -C tools/junittool run . report "$ARTIFACTS"
    ;;
  *) exit 2 ;;
esac
