#!/usr/bin/env bash
# test/check-amazon-linux.sh — who bootstrap.sh takes for Amazon Linux 2023, and what it asks
# dnf for there. The lines are lifted out of bootstrap.sh, so the shipped ones are what runs.
# .github/workflows/amazon.yml does the real install; this runs anywhere in a second.
# Exit codes: 0 pass · 2 a finding
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
fn() { sed -n "/^$1() {/,/^}/p" bootstrap.sh; } # a flush-left function's source
{
  fn _osr_field | sed "s|/etc/os-release|$tmp/os-release|g"
  # shellcheck disable=SC2016 # the child shell expands it
  printf '%s\n' 'OS_ID="$(_osr_field ID)"' 'OS_ID_LIKE="$(_osr_field ID_LIKE)"' 'IS_EL=0'
  sed -n '/^IS_AMZN=0$/,/^if /p' bootstrap.sh
  fn amzn_guard
  fn os_guard
} >"$tmp/guard.sh"
fails=0
ok() { printf '  ✓ %s\n' "$*"; }
bad() {
  printf '  ✗ %s\n' "$*" >&2
  fails=$((fails + 1))
}
# guard_says <amazon|other|out> <label> <desktop 0|1> <os-release line>…
guard_says() {
  local want="$1" label="$2" desktop="$3" got=out
  shift 3
  printf '%s\n' "$@" >"$tmp/os-release"
  # shellcheck disable=SC2016 # the child shell expands it
  BLIB_DESKTOP="$desktop" BLIB_LINKS_ONLY=0 FORCE_OS=0 \
    bash -c 'set -eu; . "$1"; os_guard; ((IS_AMZN)) && echo amazon || echo other' _ "$tmp/guard.sh" >"$tmp/out" 2>&1 &&
    got="$(tail -n 1 "$tmp/out")"
  # A guard that was not found also "refuses": ask for the refusal's own words.
  if [[ "$got" == out ]] && ! grep -qE 'bootstrap targets|Fedora-only' "$tmp/out"; then got="broken: $(cat "$tmp/out")"; fi
  if [[ "$got" == "$want" ]]; then ok "$label: $want"; else bad "$label: $got, expected $want"; fi
}
guard_says amazon "Amazon Linux 2023" 0 'ID="amzn"' 'ID_LIKE="fedora"' 'VERSION_ID="2023"'
guard_says out "Amazon Linux 2023 with --desktop" 1 'ID="amzn"' 'ID_LIKE="fedora"' 'VERSION_ID="2023"'
guard_says out "Amazon Linux 2" 0 'ID="amzn"' 'ID_LIKE="centos rhel fedora"' 'VERSION_ID="2"'
guard_says other "Fedora" 0 'ID=fedora' 'VERSION_ID=45'
guard_says out "Nobara" 0 'ID=nobara' 'ID_LIKE="fedora"' 'VERSION_ID="43"'

# The list dnf is asked for, on a box that has a curl already, as every one of these does.
eval "$(fn amzn_pkgs)"
curl() { :; }
# shellcheck source=core/lib/bootstrap-lib.sh
mapfile -t list < <(source core/lib/bootstrap-lib.sh && blib_read_pkgs install/packages.txt)
((${#list[@]} > 20)) || bad "install/packages.txt read as ${#list[@]} names"
amzn_pkgs list
has() { [[ " ${list[*]} " == *" $1 "* ]]; }
for p in curl neovim tree-sitter-cli; do if has "$p"; then bad "dnf is asked for $p"; else ok "dnf is not asked for $p"; fi; done
for p in zsh util-linux-user golang cargo unzip xz; do if has "$p"; then ok "dnf is asked for $p"; else bad "dnf is not asked for $p"; fi; done
((fails == 0)) || exit 2
