#!/usr/bin/env bash
# Checks that the checkout's config.nims puts RunQuota's `runquota_ladder` on
# the Nim path. `ct_test_interface`, which the adapter imports, imports
# `runquota_ladder`; without the path every library check fails with
# "cannot open file: runquota_ladder", and so does the pre-commit hook.
#
# How: a one-line probe module inside the checkout (so config.nims applies)
# imports `runquota_ladder`, and `nim check` resolves it against a stand-in
# runquota tree that holds only that module. The stand-in is the one
# substitute here: the check is about where config.nims looks, not about
# RunQuota's code, and the real checkout may sit at any revision or be absent.
#   1. RUNQUOTA_SRC names the stand-in: the import must resolve.
#   2. Control: RUNQUOTA_SRC names a tree without the package: the import must
#      fail. Otherwise the probe resolves the module from somewhere else, and
#      step 1 proves nothing.
#   3. RUNQUOTA_SRC unset, with a sibling ../runquota that has the package:
#      the import must resolve from it. Skipped when there is no such sibling.
set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
mkdir -p "$root/build"
work=$(mktemp -d "$root/build/ladder-probe.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/rq/libs/runquota_ladder/src" "$work/empty/libs" "$work/probe"
printf 'proc ladderProbe*(): int = 1\n' >"$work/rq/libs/runquota_ladder/src/runquota_ladder.nim"
# The stand-in's own proc proves which tree the import came from (steps 1-2);
# the sibling step imports only, since the real package has no such proc.
printf 'import runquota_ladder\ndoAssert ladderProbe() == 1\n' >"$work/probe/ladder_probe.nim"
printf 'import runquota_ladder\n' >"$work/probe/import_probe.nim"

fail=0
probe() { # <RUNQUOTA_SRC value, or - to unset> [<probe file>]
  local file=${2:-ladder_probe.nim}
  if [ "$1" = - ]; then
    (unset RUNQUOTA_SRC; cd "$work/probe" && nim check --hints:off --warnings:off "$file") 2>&1
  else
    (cd "$work/probe" && RUNQUOTA_SRC=$1 nim check --hints:off --warnings:off "$file") 2>&1
  fi
}
first_error() { # the compiler's first error, else the end of its output
  local out; out=$(cat)
  printf '%s\n' "$out" | grep -m1 -E 'Error:' || printf '%s\n' "$out" | tail -n 3
}

if out=$(probe "$work/rq"); then
  printf '  [OK]   runquota_ladder resolves from $RUNQUOTA_SRC\n'
else
  printf '  [FAIL] config.nims does not put $RUNQUOTA_SRC/libs/runquota_ladder/src on the path\n' >&2
  printf '         %s\n' "$(printf '%s\n' "$out" | first_error)" >&2
  fail=1
fi

if out=$(probe "$work/empty"); then
  printf '  [FAIL] control: runquota_ladder resolved with no package under $RUNQUOTA_SRC; the probe cannot see a missing path\n' >&2
  fail=1
elif printf '%s\n' "$out" | grep -q 'cannot open file: runquota_ladder'; then
  printf '  [OK]   control: no package under $RUNQUOTA_SRC, the import fails\n'
else
  printf '  [FAIL] control: the probe failed for another reason\n' >&2
  printf '         %s\n' "$(printf '%s\n' "$out" | first_error)" >&2
  fail=1
fi

if [ -d "$root/../runquota/libs/runquota_ladder/src" ]; then
  if out=$(probe - import_probe.nim); then
    printf '  [OK]   runquota_ladder resolves from the sibling ../runquota\n'
  else
    printf '  [FAIL] runquota_ladder does not resolve from the sibling ../runquota (no fallback in config.nims, or the package itself fails to check)\n' >&2
    printf '         %s\n' "$(printf '%s\n' "$out" | first_error)" >&2
    fail=1
  fi
else
  printf '  [SKIP] no sibling ../runquota with runquota_ladder\n'
fi

exit "$fail"
