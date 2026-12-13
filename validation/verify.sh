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
cp validation/observe_test.go cmd/ateapi/internal/functionaltest/
go test -race -count=3 -shuffle=on -v ./cmd/ateapi/internal/functionaltest -run '^Test(ObserveResumeAfterReplyLoss|ResumeActor_AlreadyRunning)$' | tee traces/observations.log
test "$(grep -c 'RESUME template=' traces/observations.log)" = 6
git -C ../fidelity diff HEAD^ HEAD -- 'cmd/ateapi/internal/controlapi/*_test.go' | git apply
python3 validation/align.py
if go test -race -count=1 -v ./cmd/ateapi/internal/controlapi -run '^TestSuspendActor_RetryAfterTemplateRecreation$' >traces/control.log 2>&1; then
    echo 'Both directions unexpectedly passed on main.'
    exit 1
fi
cat traces/control.log
test "$(grep -c 'retry changed the checkpoint descriptor' traces/control.log)" = 2
grep 'PASS: TestSuspendActor_RetryAfterTemplateRecreation/same_fidelity' traces/control.log
git -C ../fidelity diff HEAD^ HEAD -- cmd/ateapi/internal/controlapi/workflow_suspend.go | git apply
git diff --abbrev=9 -- cmd/ateapi/internal/controlapi > traces/4076.patch
echo 'e88782eb0399855fc2610788446cbcd704c74e63476f8caa93180017b554d872  traces/4076.patch' | sha256sum -c -
go test -race -count=3 -shuffle=on -v ./cmd/ateapi/internal/controlapi -run '^Test(SuspendActor.*|ResumeActor_AteletWireRequest|ValidateAssignedWorker_RuntimeFallback)$' | tee traces/patched.log
test "$(grep -c 'PASS: TestSuspendActor_RetryAfterTemplateRecreation/' traces/patched.log)" = 9
