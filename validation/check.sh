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
mkdir -p traces
test "$(git rev-parse HEAD^)" = "$EXPECTED"
git diff --exit-code HEAD^ HEAD -- cmd api internal
git diff --check HEAD^^ HEAD^
test "$(git rev-parse HEAD^^)" = '251fe2677cfb11b9e04b310766555443a7c447b1'
git diff --abbrev=9 HEAD^^ HEAD^ >traces/4076.patch
echo 'e88782eb0399855fc2610788446cbcd704c74e63476f8caa93180017b554d872  traces/4076.patch' | sha256sum -c -
dir=cmd/ateapi/internal/controlapi
go test -race -count=3 -shuffle=on -v "./$dir" -run '^Test(SuspendActor.*|ResumeActor_AteletWireRequest|ValidateAssignedWorker_RuntimeFallback)$' >traces/retries.log 2>&1 || { tail -100 traces/retries.log; exit 1; }
grep -E 'PASS: TestSuspendActor_RetryAfterTemplateRecreation/|^ok\s' traces/retries.log
test "$(grep -c 'PASS: TestSuspendActor_RetryAfterTemplateRecreation/' traces/retries.log)" = 9
go test -race -count=1 -shuffle=on -timeout 20m "./$dir" ./cmd/ateapi/internal/functionaltest ./cmd/atelet/internal/snapshottracker | tee traces/complete.log
go vet "./$dir"
git restore --source=HEAD^^ -- "$dir/workflow_suspend.go"
if go test -race -count=1 -v "./$dir" -run '^TestSuspendActor_RetryAfterTemplateRecreation$' > traces/control.log 2>&1; then
    echo 'Baseline unexpectedly passed.'
    exit 1
fi
cat traces/control.log
test "$(grep -c 'retry changed the checkpoint descriptor' traces/control.log)" = 2
grep 'PASS: TestSuspendActor_RetryAfterTemplateRecreation/same_fidelity' traces/control.log
test "$(grep -c 'FAIL: TestSuspendActor_RetryAfterTemplateRecreation/' traces/control.log)" = 2
git restore -- "$dir/workflow_suspend.go"
git diff --exit-code HEAD^ -- cmd api internal
