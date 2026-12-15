#!/usr/bin/env bash
set -euo pipefail
git fetch --no-tags https://github.com/agent-substrate/substrate.git refs/tags/v1.1.0:refs/tags/v1.1.0
test "$(git rev-parse 'v1.1.0^{commit}')" = '16a64bfcacc70d0c151d3a4be810fe87632f34a5'
hack/verify-all.sh
git diff --exit-code
