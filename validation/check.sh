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
git diff --abbrev=9 HEAD^^ HEAD^ >traces/3737.patch
echo '8a256fe5e6b17a1d3d22e6986bc160b2ab77beea44351f29193ca719930d2dcb  traces/3737.patch' | sha256sum -c -
dir=cmd/ateapi/internal/controlapi
suite='^Test(DeleteActorTemplate.*|DeleteTag_GoldenTag|ReconcileOne_Golden.*|ReconcileAssignments_.*)$'
go test -race -count=3 -shuffle=on -v "./$dir" -run "$suite" >traces/cleanup.log 2>&1 || { tail -90 traces/cleanup.log; exit 1; }
grep -E 'PASS: TestDeleteActorTemplate[^/ ]* \(|^ok[[:space:]]' traces/cleanup.log
test "$(grep -c 'PASS: TestDeleteActorTemplatePreservesUnrelatedResources/' traces/cleanup.log)" = 15
test "$(grep -c 'PASS: TestDeleteActorTemplateResourcesChangedBeforeCleanup (' traces/cleanup.log)" = 3
git restore --source=HEAD^^ -- "$dir/workflow_template_delete.go"
if go test -race -count=1 -v "./$dir" -run '^TestDeleteActorTemplatePreservesUnrelatedResources$' >traces/baseline.log 2>&1; then
  echo 'Baseline unexpectedly passed.'
  exit 1
fi
grep -E 'FAIL: TestDeleteActorTemplatePreservesUnrelatedResources/|unrelated (actor|tag) changed|while (deleting|getting)' traces/baseline.log |sed -n '1,18p'
grep -q 'FAIL: TestDeleteActorTemplatePreservesUnrelatedResources/' traces/baseline.log
git restore -- "$dir/workflow_template_delete.go"
git -C checked-fidelity diff --abbrev=9 HEAD^ HEAD >traces/4076.patch
echo 'e88782eb0399855fc2610788446cbcd704c74e63476f8caa93180017b554d872  traces/4076.patch' | sha256sum -c -
git apply traces/4076.patch
go test -race -count=1 -shuffle=on -v "./$dir" -run '^Test(DeleteActorTemplate.*|SuspendActor_RetryAfterTemplateRecreation|ReconcileOne_.*|DeleteTag.*|DeleteActor_.*)$' >traces/combined.log 2>&1 || { tail -90 traces/combined.log; exit 1; }
grep -E 'PASS: Test(DeleteActorTemplate|SuspendActor_RetryAfterTemplateRecreation)|^ok[[:space:]]' traces/combined.log
test "$(grep -c 'PASS: TestSuspendActor_RetryAfterTemplateRecreation/' traces/combined.log)" = 3
