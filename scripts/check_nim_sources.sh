#!/usr/bin/env bash
set -euo pipefail

# Bootstrap-stage lint: config.nims resolves every source path the libraries
# need, then every library entry point typechecks. A failing check prints the
# compiler's first errors; the full output is one `nim check <file>` away.
fail=0
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
if ! bash "$root/scripts/check_runquota_ladder_path.sh"; then
  fail=1
fi
for entry in libs/*/src/*.nim; do
  if [[ -f "${entry}" ]]; then
    if ! out=$(nim check --hints:off --warnings:off "${entry}" 2>&1); then
      printf '  [FAIL] nim check %s\n' "${entry}" >&2
      first=$(printf '%s\n' "${out}" | grep -m3 -E 'Error:' || true)
      [[ -n "${first}" ]] || first=$(printf '%s\n' "${out}" | tail -n 5)
      printf '%s\n' "${first}" | sed 's/^/         /' >&2
      fail=1
    else
      printf '  [OK]   nim check %s\n' "${entry}"
    fi
  fi
done

if (( fail != 0 )); then
  exit 1
fi
