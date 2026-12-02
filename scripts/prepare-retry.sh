#!/bin/bash
# kiwi-ng system prepare with retries. snapshot.ubuntu.com returned bursts of 503s on
# 2026-12-02 and debootstrap gives up on its own; a fresh attempt a few minutes later works.
# Usage: scripts/prepare-retry.sh <description dir> <root dir> [extra kiwi-ng global args]
set -uo pipefail
desc=$1 root=$2; shift 2
for attempt in 1 2 3; do
  echo "== kiwi-ng system prepare, attempt $attempt"
  rm -rf "$root"
  kiwi-ng "$@" system prepare --description "$desc" --root "$root" 2>&1 | tee -a prepare.log
  rc=${PIPESTATUS[0]}
  [ "$rc" = 0 ] && exit 0
  [ "$attempt" = 3 ] && break
  echo "== prepare failed (rc=$rc); waiting $((attempt * 180)) s before retrying"
  sleep $((attempt * 180))
done
exit "$rc"
