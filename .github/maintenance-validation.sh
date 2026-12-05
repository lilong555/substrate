#!/usr/bin/env bash
set -euo pipefail
export ARTIFACTS="$GITHUB_WORKSPACE/_artifacts"
source_dir="$RUNNER_TEMP/maintenance-source"
if [[ "$1" == prepare ]]; then
  mkdir -p "$ARTIFACTS"
  git fetch origin "$SOURCE_REF"
  git worktree add --detach "$source_dir" "$SOURCE_SHA"
  git -C "$source_dir" rev-parse HEAD > "$ARTIFACTS/tested-source.txt"
  exit 0
fi
cd "$source_dir"
test "$(git rev-parse HEAD)" = "$SOURCE_SHA"
case "$1" in
  tests)
    go test -race -json ./... > "$ARTIFACTS/all-race.jsonl" 2>&1
    ;;
  focused)
    if [[ "$CASE" == '3734' ]]; then
      go test -race -count=3 -shuffle=on -json ./cmd/ateapi/internal/store/atepg -run 'Test(AcquireLease|CleanupExpiredLeases)' > "$ARTIFACTS/focused.jsonl" 2>&1
    else
      go test -race -count=3 -shuffle=on -json ./cmd/ateapi/internal/functionaltest/... > "$ARTIFACTS/functional.jsonl" 2>&1
      go test -race -count=20 -shuffle=on -json ./cmd/ateapi/internal/functionaltest -run '^TestCreateActor_GoldenTagDeleting$' > "$ARTIFACTS/golden-tag.jsonl" 2>&1
    fi
    ;;
  root)
    export ROOT_JUNIT_FILE="$ARTIFACTS/root.xml"
    hack/run-root-tests.sh -race > "$ARTIFACTS/root.log" 2>&1
    ;;
  verify)
    hack/verify-all.sh > "$ARTIFACTS/verify.log" 2>&1
    ;;
  *) exit 2 ;;
esac
git diff --exit-code
test -z "$(git ls-files --others --exclude-standard)"
