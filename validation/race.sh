#!/usr/bin/env bash
set -euo pipefail
log="$RUNNER_TEMP/cases.json"
if ! go test -race -count=3 -shuffle=on -json ./cmd/ateapi/internal/functionaltest/... ./cmd/ateapi/internal/controlapi ./cmd/ateapi/internal/workerservice ./cmd/ateworker-gvisor ./cmd/ateworker-microvm ./internal/ateworker/register -run 'Test(.*[Cc]rash|WatchSandbox|WatchVM|SweepAfterDeath|ReadDeadFinal|EndActivation|.*[Rr]estore|.*[Cc]heckpoint|SuspendAndResumeActor_RequiredCapabilities)' > "$log"; then
  jq -r 'select(.Action=="build-output" or .Action=="fail" or .Action=="build-fail")' "$log"
  jq -r 'select(.Action=="output") | .Output' "$log" | grep -C 10 -e 'FAIL' -e 'panic:' -e 'WARNING: DATA RACE' || true
  exit 1
fi
python3 ../plan/validation/count.py "$log"
