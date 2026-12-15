#!/usr/bin/env bash
set -euo pipefail
file=cmd/ateworker-gvisor/crash_test.go
sed -i '/s.terminateDead = func(ctx context.Context, _ resources.ActorRef/s/Container) error/Container, _ bool) error/' "$file"
test "$(git hash-object "$file")" = 'af4f8bbd0755066552f7c446861ae12368395e2f'
if go test -race -run '^$' ./cmd/ateworker-gvisor > "$RUNNER_TEMP/baseline.log" 2>&1; then
  exit 1
fi
tail -15 "$RUNNER_TEMP/baseline.log"
grep -E 'crash_test.go:123:.*cannot use .*bool.*as func' "$RUNNER_TEMP/baseline.log"
git restore -- "$file"
git diff --exit-code
