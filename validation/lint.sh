#!/usr/bin/env bash
set -euo pipefail
bin="$(hack/run-tool.sh --print-bin-path golangci-lint)"
env GOOS=linux "$bin" run --timeout 15m ./...
hack/verify/golangci-lint.sh
git diff --exit-code
