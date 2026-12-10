#!/bin/bash
# Puts master's fallback back, so the base build differs from the PR build by exactly these two lines.
set -euo pipefail
f=flutter/lib/common.dart
perl -pi -e 's/lpos\?\.width \?\? pos\.width,/lpos?.width ?? pos.offsetWidth,/; s/lpos\?\.height \?\? pos\.height,/lpos?.height ?? pos.offsetHeight,/' "$f"
git diff --stat -- "$f"
git diff -- "$f"
test "$(git diff --numstat -- "$f" | cut -f1,2)" = "$(printf '2\t2')"
grep -n 'lpos?.width ?? pos.offsetWidth,' "$f"
grep -n 'lpos?.height ?? pos.offsetHeight,' "$f"
