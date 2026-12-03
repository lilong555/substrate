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
export ARTIFACTS="$GITHUB_WORKSPACE/_artifacts"
source_dir="$RUNNER_TEMP/rebase-source"
if [[ "$1" == prepare ]]; then
  mkdir -p "$ARTIFACTS"
  git worktree add --detach "$source_dir" "$SOURCE_SHA"
  git -C "$source_dir" rev-parse HEAD > "$ARTIFACTS/tested-source.txt"
  git -C "$source_dir" rev-parse HEAD^ > "$ARTIFACTS/base.txt"
  exit 0
fi
cd "$source_dir"
test "$(git rev-parse HEAD)" = "$SOURCE_SHA"
case "$1" in
  lint)
    lint_bin="$(hack/run-tool.sh --print-bin-path golangci-lint)"
    GOOS=linux "$lint_bin" run --timeout=15m ./... 2>&1 | tee "$ARTIFACTS/lint.log"
    hack/verify/postgresql-migrations.sh "$(cat "$ARTIFACTS/base.txt")"
    ;;
  root)
    export ROOT_JUNIT_FILE="$ARTIFACTS/root.xml"
    hack/run-root-tests.sh -race 2>&1 | tee "$ARTIFACTS/root.log"
    ;;
  functional)
    go test -race -count=3 -shuffle=on -json ./cmd/ateapi/internal/functionaltest/... > "$ARTIFACTS/functional.jsonl" 2>&1
    go vet ./cmd/ateapi/internal/functionaltest/...
    ;;
  *) exit 2 ;;
esac
git diff --exit-code
test -z "$(git ls-files --others --exclude-standard)"
