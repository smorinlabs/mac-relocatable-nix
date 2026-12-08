#!/usr/bin/env bash
set -euo pipefail

PARENT="$(cd "$(dirname "$0")/.." && pwd)"
REPOS=(
  "mac-relocatable-nix-macho-rpath"
  "mac-relocatable-nix-launcher"
  "mac-relocatable-nix-dyld-interpose"
  "mac-relocatable-nix-wrap-buddy"
  "mac-relocatable-nix-xnu-probes"
)

PASS=0
FAIL=0
for repo in "${REPOS[@]}"; do
  dir="$PARENT/$repo"
  if [[ ! -x "$dir/run_all.sh" ]]; then
    echo "[SKIP] $repo not found at $dir"
    continue
  fi
  echo "============================================================"
  echo "RUNNING: $repo"
  echo "============================================================"
  if "$dir/run_all.sh"; then
    echo "[PASS] $repo"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $repo"
    FAIL=$((FAIL + 1))
  fi
done

echo ""
echo "Summary: PASS=$PASS FAIL=$FAIL"
test "$FAIL" -eq 0
