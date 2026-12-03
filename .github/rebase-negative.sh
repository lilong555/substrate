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
git worktree add --detach "$RUNNER_TEMP/negative-source" HEAD^
cd "$RUNNER_TEMP/negative-source"
python3 "$script_dir/validate-crash-identity.py"
git diff --exit-code
