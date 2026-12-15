#!/usr/bin/env bash
set -euo pipefail
git log -1 --format='%H %P'
test "$(git rev-parse HEAD)" = '0a49376ac4fa8c868e946bf321118b8d2eff8216'
test "$(git rev-parse HEAD^)" = '7c9072db0fb0c864b2d22be3664fd73a322b49de'
git diff --check HEAD^ HEAD
