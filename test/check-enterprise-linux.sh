#!/usr/bin/env bash
# test/check-enterprise-linux.sh
# ──────────────────────────────────────────────────────────────────────────────
# The Enterprise Linux tier's offline half: true on any host, needs no dnf.
#
#   1. dnf_install_available picks the flag THIS dnf accepts. dnf 4 rejects
#      --skip-unavailable with exit 2, which used to end the whole bootstrap on every EL
#      box before a single config was linked.
#   2. install/el-tools.tsv is well formed, and every row can really be acted on: a named
#      package is in install/packages.txt, an asset is pinned in Core for both CPUs, and a
#      `self` row's tool has a block in bootstrap.sh.
#   3. The Neovim pin is complete and clears the floor.
#
# Whether names RESOLVE on EL is packages.yml's job (test/check-packages.sh on Rocky and Alma).
# Exit: 0 pass, 1 a file is missing, 2 a check failed.
# ──────────────────────────────────────────────────────────────────────────────
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." || exit 1

table=install/el-tools.tsv
assets=core/lib/tool-assets.tsv
for f in bootstrap.sh install/packages.txt "$table" "$assets"; do
  [[ -r "$f" ]] || { echo "!! missing: $f" >&2; exit 1; }
done
rc=0
ok() { printf '\033[32m✓\033[0m %s\n' "$*"; }
bad() { printf '\033[33m!!\033[0m %s\n' "$*" >&2; rc=2; }
fn() { sed -n "/^$1() {/,/^}/p" bootstrap.sh; } # a flush-left function's source

# ── 1. the dnf flag ───────────────────────────────────────────────────────────
src="$(fn dnf_install_available)"
[[ -n "$src" ]] || bad "bootstrap.sh no longer defines dnf_install_available"
run_with() { # <help text of this dnf> → the argv the real install would get
  # shellcheck disable=SC2329 # called by the function eval'd below
  (
    HELP="$1"
    dnf() { printf '%s\n' "$HELP"; }
    priv() { printf '%s ' "$@"; }
    eval "$src"
    dnf_install_available zsh tmux
  )
}
got="$(run_with '  --skip-unavailable   Allow skipping packages')"
[[ "$got" == "dnf -y install --skip-unavailable zsh tmux " ]] && ok "dnf5 gets --skip-unavailable" || bad "dnf5: got '$got'"
got="$(run_with '  --skip-broken   resolve depsolve problems')"
[[ "$got" == "dnf -y install --setopt=strict=0 zsh tmux " ]] && ok "dnf 4 gets strict=0" || bad "dnf 4: got '$got'"
if grep -v '^ *#' bootstrap.sh | grep -- '--skip-unavailable' | grep -qvE 'priv dnf -y install --skip-unavailable "\$@"|grep -q -- --skip-unavailable'; then
  bad "bootstrap.sh passes --skip-unavailable outside dnf_install_available — dnf 4 exits 2 on it"
fi

# ── 2. the table ──────────────────────────────────────────────────────────────
rows=0
while IFS=$'\t' read -r bin pkg how source extra; do
  case "$bin" in '' | '#'*) continue ;; esac
  rows=$((rows + 1))
  [[ -n "$source" && -z "$extra" ]] || { bad "$bin: needs exactly four TAB-separated columns"; continue; }
  [[ "$pkg" == - ]] || grep -qE "^$pkg([[:space:]]|\$)" install/packages.txt || bad "$bin: '$pkg' is not in install/packages.txt"
  case "$how" in
  asset)
    for arch in x86_64 aarch64; do
      awk -F'\t' -v n="$source" -v a="$arch" '$1==n && $3==a {f=1} END {exit !f}' "$assets" ||
        bad "$bin: Core pins no $arch download for '$source'"
    done
    ;;
  go) [[ "$source" == *@* ]] || bad "$bin: a go source needs an @version" ;;
  self) grep -qE "command -v $bin >|_dotfiles_go_install [^ ]+ $bin\$" bootstrap.sh || bad "$bin: marked self, but bootstrap.sh has no block for it" ;;
  cargo | pip) ;;
  *) bad "$bin: unknown method '$how'" ;;
  esac
done <"$table"
((rows)) || bad "$table has no rows"
ok "$table: $rows rows read"

# A minimal EL has tar but not xz, and tar needs it for a .tar.xz: watchexec was skipped on
# the first real install for exactly that.
eval "$(fn el_pkgs)"
el_list=(zsh)
# shellcheck disable=SC2034 # read by el_pkgs
EL_VER=9
el_pkgs el_list
[[ " ${el_list[*]} " == *" util-linux-user "* ]] && ok "EL 9 gets chsh" ||
  bad "EL 9 has no chsh without util-linux-user, so the login shell is never switched"
for pair in .zip:unzip .tar.xz:xz .tar.gz:tar; do
  cut -f7 "$assets" | grep -q "${pair%%:*}\$" || continue
  [[ " ${el_list[*]} " == *" ${pair#*:} "* ]] && ok "${pair%%:*} downloads can be unpacked" ||
    bad "Core pins a ${pair%%:*} download, but el_pkgs does not install ${pair#*:}"
done

# ── 3. the Neovim pin ─────────────────────────────────────────────────────────
val() { sed -n "s/^$1=\"\([^\"]*\)\".*/\1/p" bootstrap.sh | head -1; }
for v in EL_NVIM_SHA256_X86_64 EL_NVIM_SHA256_AARCH64; do
  [[ "$(val "$v")" =~ ^[0-9a-f]{64}$ ]] || bad "$v is not a SHA-256"
done
eval "$(fn _dotfiles_ver_lt)"
pin="$(val EL_NVIM_VERSION)" floor="$(val NEOVIM_FLOOR)"
if [[ -z "$pin" || -z "$floor" ]] || _dotfiles_ver_lt "$pin" "$floor"; then
  bad "EL_NVIM_VERSION ($pin) is below NEOVIM_FLOOR ($floor)"
else
  ok "neovim pin $pin clears the $floor floor"
fi
exit "$rc"
