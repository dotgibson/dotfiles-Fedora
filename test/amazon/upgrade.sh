#!/bin/bash
# test/amazon/upgrade.sh — on an older Amazon Linux release, do the declared verbs find and
# install the newest one? Root, in a throwaway container only; .github/workflows/amazon.yml.
set -euo pipefail
[[ -e /.dockerenv && "${CI:-}" == true ]] || { echo "throwaway containers only" >&2; exit 1; }
verb() { # <KEY> — the declared command as an array, without its sudo (this is root)
  local v
  v="$(sed -n "s/^$1=//p" /repo/os/fedora.amazon.capabilities)"
  read -ra cmd <<<"${v#sudo }"
  [[ "${cmd[0]}" == dnf ]] || { echo "$1 is '$v', not a dnf command" >&2; exit 1; }
}
before="$(rpm -q system-release)"
verb PKG_COUNT_PENDING
rc=0
"${cmd[@]}" >/tmp/pending || rc=$? # 100 = updates exist
((rc == 100)) || { echo "${cmd[*]}: exit $rc, expected 100" >&2; exit 1; }
echo "ok $(grep -cE '^[a-zA-Z0-9][^ ]*[[:space:]]' /tmp/pending) updates seen from $before"
verb PKG_UPGRADE
"${cmd[@]}" -y >/tmp/upgrade 2>&1 || { tail -n 30 /tmp/upgrade; exit 1; }
after="$(rpm -q system-release)"
[[ "$after" != "$before" ]] || { echo "still on $before after an upgrade" >&2; exit 1; }
verb PKG_COUNT_PENDING
"${cmd[@]}" || { echo "updates are still pending after an upgrade" >&2; exit 1; }
echo "ok upgraded to $after, nothing left"
