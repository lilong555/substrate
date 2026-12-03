#!/usr/bin/env bash
# Copyright 2026 The Agent Substrate Authors
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
set -euo pipefail
script_dir="$(cd "$(dirname "$0")" && pwd)"
export ARTIFACTS="$PWD/_artifacts"
mkdir -p "$ARTIFACTS"
git rev-parse HEAD^ > "$ARTIFACTS/tested-source.txt"
git rev-parse HEAD^^ > "$ARTIFACTS/base.txt"
git worktree add --detach "$RUNNER_TEMP/rebase-source" HEAD^
cd "$RUNNER_TEMP/rebase-source"
test "$(git rev-parse HEAD)" = "$(cat "$ARTIFACTS/tested-source.txt")"
git diff --check HEAD^ HEAD
if [[ "$1" == race ]]; then
  if [[ "$GITHUB_REF_NAME" == ci/rebase-3736-* ]]; then
    pattern='TestReportActorCrashed|TestCrashActorReportedByWorker|TestWatchSandboxReportsItsExecutionAfterRestart|TestWatchVMReportsItsExecutionAfterRestart|TestReportCrashed'
    packages=(./cmd/ateapi/internal/controlapi ./cmd/ateapi/internal/functionaltest ./cmd/ateapi/internal/workerservice ./cmd/atelet ./cmd/ateworker-gvisor ./cmd/ateworker-microvm ./internal/ateworker/register)
  else
    pattern='TestDeleteActorTemplate|TestReconcileAssignments'
    packages=(./cmd/ateapi/internal/controlapi)
  fi
  go test -race -count=3 -shuffle=on -json -run "$pattern" "${packages[@]}" > "$ARTIFACTS/regressions.jsonl" 2>&1
  python3 "$script_dir/check-rebase-tests.py" regressions.jsonl
  if [[ "$GITHUB_REF_NAME" == ci/rebase-3736-* ]]; then
    python3 "$script_dir/validate-crash-identity.py"
  fi
  go test -race -json ./... > "$ARTIFACTS/all-race.jsonl" 2>&1
  python3 "$script_dir/check-rebase-tests.py" all-race.jsonl
  hack/run-root-tests.sh -race 2>&1 | tee "$ARTIFACTS/root-tests.log"
else
  hack/verify-all.sh 2>&1 | tee "$ARTIFACTS/verify.log"
  hack/verify/postgresql-migrations.sh "$(cat "$ARTIFACTS/base.txt")"
fi
git diff --exit-code
test -z "$(git ls-files --others --exclude-standard)"
