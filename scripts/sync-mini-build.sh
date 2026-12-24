#!/bin/bash
set -euo pipefail

host="mac-mini"
apply=0
do_build=0
do_install=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) host="$2"; shift 2 ;;
    --apply) apply=1; shift ;;
    --build) do_build=1; shift ;;
    --install) do_build=1; do_install=1; shift ;;
    -h|--help)
      echo "Usage: scripts/sync-mini-build.sh [--host mac-mini] [--apply] [--build] [--install]"
      echo "Default is dry-run. Reuses mac-control/scripts/sync-mini.sh, build.sh, and update-local.py."
      exit 0
      ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

root="$(cd "$(dirname "$0")/.." && pwd)"
sync_script="$root/../mac-control/scripts/sync-mini.sh"

if [[ ! -f "$sync_script" ]]; then
  echo "Missing $sync_script" >&2
  exit 1
fi

sync_args=(--host "$host" --repos status-trio-redmi)
[[ "$apply" -eq 1 ]] && sync_args+=(--apply)
bash "$sync_script" "${sync_args[@]}"

if [[ "$apply" -eq 0 ]]; then
  if [[ "$do_install" -eq 1 ]]; then
    echo "PLAN [$host] would run: bash build.sh && python3 scripts/update-local.py"
  elif [[ "$do_build" -eq 1 ]]; then
    echo "PLAN [$host] would run: bash build.sh"
  fi
  exit 0
fi

local_src="$(python3 "$root/scripts/check-host-release.py" source)"
remote_src="$(ssh -o ConnectTimeout=5 -o BatchMode=yes "$host" 'python3 "$HOME/Projects/status-trio-redmi/scripts/check-host-release.py" source')"
if [[ "$local_src" != "$remote_src" ]]; then
  echo "ABORT: source hash mismatch after sync (Air=${local_src:0:12}, $host=${remote_src:0:12})" >&2
  exit 1
fi
echo "OK   [source] ${local_src:0:12}"

if [[ "$do_build" -eq 1 ]]; then
  ssh -o ConnectTimeout=5 -o BatchMode=yes "$host" 'cd "$HOME/Projects/status-trio-redmi" && bash build.sh'
  echo "DONE [$host] build.sh"
fi

if [[ "$do_install" -eq 1 ]]; then
  ssh -o ConnectTimeout=5 -o BatchMode=yes "$host" 'cd "$HOME/Projects/status-trio-redmi" && python3 scripts/update-local.py'
  echo "DONE [$host] update-local.py"
fi
