#!/usr/bin/env bash
set -euo pipefail
go test -race -count=1 ./cmd/ateapi/internal/functionaltest/...
go test -race -c -o "$RUNNER_TEMP/demo.test" ./internal/e2e/suites/demo
go vet -race ./cmd/ateapi/internal/{functionaltest,controlapi,workerservice} ./cmd/ateworker-gvisor ./cmd/ateworker-microvm ./internal/ateworker/register ./internal/e2e/suites/demo
git diff --exit-code
