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
cp validation/lifecycle_test.go internal/e2e/suites/networking/
base="$ARTIFACTS"
for phase in 5s off 2s; do
    export PHASE="$phase"
    export ARTIFACTS="$base/$phase"
    mkdir -p "$ARTIFACTS"
    export E2E_JUNIT_FILE="$ARTIFACTS/routes.xml"
    export ATE_PREVIEW=IngressCache
    if [[ $phase == off ]]; then export ATE_PREVIEW=''; fi
    python3 validation/router.py "$phase"
    hack/run-e2e-kind.sh ./internal/e2e/suites/networking -parallel 1 -run '^TestRouteLifecycleProbe$' -args --no-color --preview="$ATE_PREVIEW"
    go -C tools/junittool run . verify -manifest "$ARTIFACTS/expected-junit.txt"
    [[ $(wc -l < "$ARTIFACTS/samples.jsonl") == 10 ]]
done
