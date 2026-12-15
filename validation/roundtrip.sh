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
git log -1 --format='%H %P'
test "$(git rev-parse HEAD)" = '0a49376ac4fa8c868e946bf321118b8d2eff8216'
test "$(git -C ../old rev-parse HEAD)" = '16a64bfcacc70d0c151d3a4be810fe87632f34a5'
git diff --exit-code
cp -r ../plan/validation ./validation
cp "${ATE_RECORD_DIR}"/installs/*.yaml "$GITHUB_WORKSPACE/old.yaml"
python3 validation/extend.py
gofmt -w internal/e2e/upgrade/upgrade_test.go
.github/scripts/upgrade-e2e/run-suite.sh
go -C tools/junittool run . verify -manifest "${ARTIFACTS}/expected-junit.txt"
