#!/usr/bin/env bash
# dotfiles-Fedora/bootstrap.sh
# ──────────────────────────────────────────────────────────────────────────────
# Provision a Fedora box (Workstation or WSL) and wire up dotfiles. Idempotent —
# safe to re-run. This is the OS-NATIVE layer; Core (zsh/tmux/nvim/git) is
# vendored under core/ and symlinked in via the shared core/lib/bootstrap-lib.sh.
#
# THE DRIVER FORM (dotgibson/dotfiles-core#976, #986). The shared half of a bootstrap — the
# flags, the escalator, the sudo keepalive, the Core symlink surface, the OS overlays, the
# managed ~/.zshrc loader, the login shell, the closing report — is core/lib/bootstrap-lib.sh
# :: blib_main, ONE definition instead of a copy per repo. This file declares what it is,
# defines the hooks that are genuinely Fedora's (the OS guard + preflight, the dnf
# provisioning, its dry-run preview, the repo flags), and hands over. `--help` prints both
# halves; the driver's flags are documented once, at the driver.
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Read by blib_main in the sourced lib (shellcheck does not follow into it).
# shellcheck disable=SC2034
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
DO_FLATPAK=1
FORCE_OS=0

# ── core/ subtree present? (inline: can't source a lib out of core/ before this) ─
# Validate the SPECIFIC paths we depend on (zsh modules + the two libs sourced
# next) so a missing/partial subtree fails HERE with a precise message, not later
# with a cryptic `source: No such file`.
for _req in core/zsh/loader.zsh core/lib/ux.sh core/lib/bootstrap-lib.sh; do
  if [[ ! -e "$DOTFILES/$_req" ]]; then
    echo "vendored core/ missing or incomplete (need $_req). To populate it:" >&2
    echo "  make sync          # in dotfiles-core — the fan-out that also stamps core.lock" >&2
    echo "If core/ does not exist AT ALL the fan-out skips this repo; do the one-time" >&2
    echo "vendor first, from a RELEASED TAG (never main, or core-integrity reports the" >&2
    echo "fresh tree as TAMPERED), then sync:" >&2
    echo "  git subtree add --prefix=core <dotfiles-core remote> refs/tags/v7 --squash" >&2
    exit 1
  fi
done
unset _req

# Shared bash UX palette + provisioning scaffold (vendored under core/lib).
# shellcheck source=core/lib/ux.sh
source "$DOTFILES/core/lib/ux.sh"
# shellcheck source=core/lib/bootstrap-lib.sh
source "$DOTFILES/core/lib/bootstrap-lib.sh"

# ── what this repo is (read by blib_main) ─────────────────────────────────────
# shellcheck disable=SC2034
BOOTSTRAP_NAME="Fedora"
# shellcheck disable=SC2034
BOOTSTRAP_OS=fedora # → blib_link_os_layer: os/fedora.{zsh,conf,gitconfig,capabilities}

# ── hooks (called by blib_main, in its order; shellcheck cannot see that) ─────
# shellcheck disable=SC2329
bootstrap_usage() {
  cat <<'EOF'
bootstrap.sh — provision a Fedora box (Workstation, Server, or WSL) and wire up dotfiles.
Also runs on Enterprise Linux 9 and 10 (RHEL, Rocky, AlmaLinux, Oracle Linux, CentOS Stream)
and on Amazon Linux 2023.
Idempotent: safe to re-run.

  ./bootstrap.sh --no-flatpak     skip Flathub/GUI apps (WSL, headless/server boxes)
  ./bootstrap.sh --home-only      everything in your home folder, no admin rights (Bazzite)
  ./bootstrap.sh --force-os       run on another Fedora-LIKE distro (Nobara, EL 8)

Env:
  BLIB_SU   privilege escalator; auto-resolved (empty as root, else sudo, else doas).
            Set explicitly to override, e.g. BLIB_SU=doas or BLIB_SU= to run as root.
EOF
}
# shellcheck disable=SC2329
bootstrap_flag() {
  case "$1" in
  --no-flatpak) DO_FLATPAK=0 ;;
  --force-os) FORCE_OS=1 ;;
  *) return 1 ;;
  esac
  return 0
}

# ── deferred failures ─────────────────────────────────────────────────────────
# ~20 steps below are deliberately best-effort (`|| true` / a warning): a COPR that is
# down, a rate-limited GitHub API, or a crate that fails to build must not strand the
# rest of a fresh box. But the old script then printed "Fedora bootstrap complete" and
# exited 0 regardless — so a machine missing carapace, op, lazygit AND every cargo tool
# reported success, and neither CI nor the operator had a signal. Record each miss and
# report them together at the end (and exit non-zero under --strict).
# note_fail — a thin shim over Core's blib_note_fail, which records into BLIB_FAILED and
# warns exactly as this used to. blib_failures_report prints the tally at the end, so the
# failures the shared lib records ITSELF (the tpm clone, blib_install_system_file) now
# land in the same report instead of being dropped on the floor.
note_fail() { blib_note_fail "$@"; }

# ── nvim-treesitter's two version floors ──────────────────────────────────────
# nvim-treesitter (core/nvim) is pinned to its `main` branch, which hard-requires BOTH a
# recent tree-sitter CLI and a recent Neovim. Only the first was ever written down here,
# and only in prose — so the half that was checked was the DEPENDENCY and the half that
# was not was the thing it is a dependency OF (#192, the same asymmetry as
# dotfiles-Alpine#170).
#
# Each floor is named ONCE here because it is asserted in three places that must agree:
# the helper below, install/packages.txt's `# min:` on the matching line, and
# test/check-packages.sh, which fails if this file and the manifest ever disagree. Bump
# either only when Core's floor actually moves.
TREESITTER_FLOOR="0.26.1"
NEOVIM_FLOOR="0.12.0"

# The Neovim an Enterprise Linux box gets (EPEL ships 0.8 on 9 and 0.10 on 10, and there is no
# newer release to move to). Upstream's tarball needs glibc 2.34, which is exactly EL 9's.
# Bump all three together: sha256sum the two nvim-linux-<arch>.tar.gz release assets.
EL_NVIM_VERSION="0.12.5"
EL_NVIM_SHA256_X86_64="bce0f56eda1f1b1db6eee8f4133d7a38813ea07933837dd1777411ca384c6875"
EL_NVIM_SHA256_AARCH64="1aa5ca085249580ae0f91eb14f27ec0919773ff2d99a163d03f3d6c21ac29725"

# _dotfiles_ver_lt <a> <b> — true when version a sorts BELOW version b.
# Field-wise integer compare, ported from dotfiles-Alpine's bootstrap.sh so the fleet has
# one shape for this: no string compare, which would wrongly rank 0.26.10 below 0.26.9,
# and no `sort -V` dependency. Non-numeric or missing fields read as 0, so a pre-release
# suffix degrades to "below the floor" rather than to a parse error.
#
# This compares what a BINARY reports (`nvim --version`, `tree-sitter --version`) — an
# upstream semver string, never an RPM EVR — which is why the plain field compare is
# sufficient here. Its counterpart in test/check-packages.sh reads RPM versions out of the
# repos, where Fedora's `~`-suffixed pre-releases sort in a way this function does NOT
# model (`0.12.0~rc1` splits into a non-numeric third field, reads as 0, and so compares
# EQUAL to `0.12.0` instead of below it). That script therefore tries `rpm.vercmp` first
# and keeps this shape only as its fallback. Neither form ranks a pre-release of the floor
# version below the floor, which is deliberate: an rc of the exact target is not the
# failure this guard hunts, and warning about it would be noise.
_dotfiles_ver_lt() { # <a> <b>
  local i x y
  local -a A B
  local IFS=.
  # shellcheck disable=SC2206  # deliberate word-splitting on IFS=. — that IS the parse
  A=(${1%%-*})
  # shellcheck disable=SC2206
  B=(${2%%-*})
  unset IFS
  for ((i = 0; i < 4; i++)); do
    x="${A[i]:-0}"
    y="${B[i]:-0}"
    [[ "$x" =~ ^[0-9]+$ ]] || x=0
    [[ "$y" =~ ^[0-9]+$ ]] || y=0
    ((10#$x < 10#$y)) && return 0
    ((10#$x > 10#$y)) && return 1
  done
  return 1 # equal — the floor is >=, so equality is NOT below it
}

# _dotfiles_ts_meets_floor <floor> — true when SOME already-installed tree-sitter clears
# <floor>. Checks the PATH binary AND ~/.cargo/bin explicitly, because the PATH prelude
# adds only directories that already exist — on a box whose first cargo build happens in
# THIS run, ~/.cargo/bin was created after the prelude and is not on this shell's PATH.
# The same two-part guard the yazi and dust blocks below rely on. A binary whose
# `--version` cannot be run or parsed counts as NOT meeting the floor.
_dotfiles_ts_meets_floor() { # <floor>
  local floor="$1" cand out ver
  for cand in "$(command -v tree-sitter 2>/dev/null)" "$HOME/.cargo/bin/tree-sitter"; do
    [[ -n "$cand" && -x "$cand" ]] || continue
    out="$("$cand" --version 2>/dev/null)" || continue
    # `tree-sitter --version` prints "tree-sitter 0.26.11"; take the last field.
    ver="${out##* }"
    [[ "$ver" =~ ^[0-9] ]] || continue
    _dotfiles_ver_lt "$ver" "$floor" || return 0
  done
  return 1
}

# _dotfiles_nvim_meets_floor <floor> — true when the nvim that will actually RUN clears
# <floor>. PATH-only on purpose, unlike its tree-sitter sibling: there is no cargo or
# user-local neovim to also probe here (no crate ships the binary, and the PATH prelude
# already puts mise shims and ~/.local/bin ahead of /usr/bin), so whatever
# `command -v nvim` resolves to IS what Core's config loads. An nvim whose --version
# cannot be run or parsed counts as NOT meeting the floor — same fail-loud default.
_dotfiles_nvim_meets_floor() { # <floor>
  local floor="$1" cand out ver
  cand="$(command -v nvim 2>/dev/null)" || return 1
  [[ -n "$cand" && -x "$cand" ]] || return 1
  out="$("$cand" --version 2>/dev/null)" || return 1
  # `nvim --version` prints "NVIM v0.12.5" on its first line; take that line's last field
  # and drop the leading "v". Dev builds print "NVIM v0.12.0-dev-1234+gabc123", which
  # _dotfiles_ver_lt truncates at the first "-" — 0.12.0-dev reads as 0.12.0.
  out="${out%%$'\n'*}"
  ver="${out##* }"
  ver="${ver#v}"
  [[ "$ver" =~ ^[0-9] ]] || return 1
  _dotfiles_ver_lt "$ver" "$floor" && return 1
  return 0
}

# ── the OS guard + preflight, as ONE hook: refuse the wrong box before anything runs ──
# Parse the ID= / ID_LIKE= KEYS rather than grepping the whole file for "fedora": the old
# `grep -qi fedora /etc/os-release` matched ID_LIKE="fedora" (RHEL, Alma, Rocky, CentOS
# Stream, Nobara) and any incidental substring — e.g. a HOME_URL — so those distros sailed
# past the guard and got RPM Fusion plus a Fedora-only package list. A Fedora-LIKE distro
# is a legitimate but DELIBERATE target: it needs --force-os.
_osr_field() { # <KEY> — the unquoted value of KEY in /etc/os-release ("" when absent)
  [[ -r /etc/os-release ]] || return 0
  sed -n "s/^$1=//p" /etc/os-release | head -1 | tr -d '"'"'"
}
OS_ID="$(_osr_field ID)"
OS_ID_LIKE="$(_osr_field ID_LIKE)"

# ── Enterprise Linux? (RHEL, Rocky, AlmaLinux, Oracle Linux, CentOS Stream) ───
# Matched on ID, never on ID_LIKE: Oracle Linux says only ID_LIKE="fedora", and Amazon Linux
# says the same while being incompatible with EPEL, so ID_LIKE cannot tell them apart.
# EL_VER is the major version. What the tier changes: EPEL + CRB instead of RPM Fusion,
# dnf 4's flags, and install/el-tools.tsv for what those repos lack.
IS_EL=0
EL_VER=0
case "$OS_ID" in
rhel | rocky | almalinux | ol | centos)
  IS_EL=1
  EL_VER="$(_osr_field VERSION_ID)"
  EL_VER="${EL_VER%%.*}"
  [[ "$EL_VER" =~ ^[0-9]+$ ]] || EL_VER=0
  ;;
esac

# ── Amazon Linux 2023? ────────────────────────────────────────────────────────
# Says ID_LIKE="fedora", but has neither RPM Fusion nor EPEL, and its own repositories lack
# half the list. So: dnf for what they have, then _amzn_tools for the rest. The version is
# matched exactly: Amazon Linux 2 has no dnf, and its glibc is too old for current Neovim.
IS_AMZN=0
if [[ "$OS_ID" == amzn && "$(_osr_field VERSION_ID)" == 2023 ]]; then IS_AMZN=1; fi

amzn_guard() {
  if ((${BLIB_DESKTOP:-0})) && ! ((BLIB_LINKS_ONLY)); then
    echo "--desktop is Fedora-only: Amazon Linux does not package i3. Re-run without it." >&2
    exit 1
  fi
}

el_guard() {
  if ((EL_VER < 9)) && ! ((FORCE_OS)); then
    echo "Enterprise Linux 9 and 10 are supported; this box reports ID=$OS_ID, major version $EL_VER." >&2
    echo "Older releases have a glibc that current Neovim will not start on. --force-os proceeds anyway." >&2
    exit 1
  fi
  if ((BLIB_LINKS_ONLY)); then return 0; fi
  if ((IS_ATOMIC)); then
    echo "Image-mode (bootc) Enterprise Linux is not supported: its packages belong in the image." >&2
    echo "./bootstrap.sh --links-only still links the config here." >&2
    exit 1
  fi
  if ((${BLIB_DESKTOP:-0})); then
    echo "--desktop is Fedora-only: Enterprise Linux 10 has no Xorg server for i3 to run on. Re-run without it." >&2
    exit 1
  fi
}

os_guard() {
  if ((IS_EL)); then
    el_guard
    return 0
  fi
  if ((IS_AMZN)); then
    amzn_guard
    return 0
  fi
  if [[ "$OS_ID" != fedora ]]; then
    if [[ " $OS_ID_LIKE " == *" fedora "* ]]; then
      if ((${BLIB_HOME_ONLY:-0})); then
        : # a home-folder install takes nothing from this distro's package lists (Bazzite)
      elif ((FORCE_OS)); then
        blib_warn "ID=$OS_ID is only fedora-LIKE — continuing under --force-os; package names may differ"
      else
        echo "This bootstrap targets Fedora (ID=fedora); this box reports ID=$OS_ID (ID_LIKE=$OS_ID_LIKE)." >&2
        echo "Package names differ there. Re-run with --force-os to proceed anyway," >&2
        echo "or with --home-only to install into your home folder (the way on Bazzite)." >&2
        exit 1
      fi
    else
      echo "This bootstrap targets Fedora. /etc/os-release reports ID=${OS_ID:-<none>}." >&2
      exit 1
    fi
  fi
}


IS_WSL=0
if blib_is_wsl; then IS_WSL=1; fi

# ── atomic edition? (Silverblue / Kinoite / a bootc host) ─────────────────────
# /run/ostree-booted is the marker ostree leaves on a booted image. It is the test — not
# VARIANT_ID: fedora-bootc:42 reports ID=fedora and NO VARIANT_ID (measured), so the guard
# above passes on ID alone and only the marker says the root is read-only. Everything the
# atomic edition changes hangs off this one flag: the declaration it links, how packages
# are installed (layered into the NEXT deployment, live after a reboot), and the closing
# line that says so.
IS_ATOMIC=0
[[ -e /run/ostree-booted ]] && IS_ATOMIC=1
# CI's seam (R6): a container has no /run/ostree-booted, so the stubbed-provision leg could
# never reach the staging path; BOOTSTRAP_PROVISIONER=atomic forces it, with rpm-ostree shimmed.
[[ "${BOOTSTRAP_PROVISIONER:-}" == atomic ]] && IS_ATOMIC=1
ATOMIC_STAGED=0 # packages layered this run — the closing hint says "reboot" only when non-zero

# priv <cmd...> — run CMD under the escalator blib_main resolved (BLIB_SU: an absolute path,
# or empty when root). Never invokes an empty-string command.
priv() {
  if [[ -n "$BLIB_SU" ]]; then "$BLIB_SU" "$@"; else "$@"; fi
}

# dnf_install_available <pkg…> — install what the enabled repos carry, skip what they do not.
# dnf5 (Fedora) spells that --skip-unavailable. dnf 4 (Enterprise Linux, Amazon Linux) rejects
# the flag and exits 2; there it is strict=0. Ask this box's dnf rather than infer from the ID.
dnf_install_available() {
  if dnf install --help 2>/dev/null | grep -q -- --skip-unavailable; then
    priv dnf -y install --skip-unavailable "$@"
  else
    priv dnf -y install --setopt=strict=0 "$@"
  fi
}

# el_pkgs <array-name> — rewrite the package list for Enterprise Linux, in place.
#   out: neovim and tree-sitter-cli (EPEL's are below both floors, so they come from
#        _el_neovim and cargo); curl where a curl already works (a minimal EL 9 has
#        curl-minimal, which conflicts with it).
#   in:  what the fallbacks need and Fedora either has already or gets another way.
el_pkgs() {
  local -n _list="$1"
  local -a out=(golang unzip gnupg2 tar xz)
  local p
  # chsh is its own package on EL 9, and part of util-linux from EL 10.
  if [[ "$EL_VER" == 9 ]]; then out+=(util-linux-user); fi
  for p in "${_list[@]}"; do
    case "$p" in
    neovim | tree-sitter-cli) continue ;;
    curl) if command -v curl >/dev/null 2>&1; then continue; fi ;;
    esac
    out+=("$p")
  done
  _list=("${out[@]}")
}

# amzn_pkgs <array-name> — rewrite the package list for Amazon Linux 2023, in place.
#   out: neovim and tree-sitter-cli (_amzn_tools and cargo supply them; Amazon's extra
#        repository has Neovim 0.8); curl where a curl already works (curl-minimal conflicts
#        with it); the clipboard tools and Flatpak, which are for a screen this box lacks.
#   in:  what the downloads and the go builds need, and chsh, which is a package of its own.
amzn_pkgs() {
  local -n _names="$1"
  local -a out=(golang unzip tar gzip xz util-linux-user)
  local p
  for p in "${_names[@]}"; do
    case "$p" in
    neovim | tree-sitter-cli | wl-clipboard | xclip | flatpak) continue ;;
    curl) if command -v curl >/dev/null 2>&1; then continue; fi ;;
    esac
    out+=("$p")
  done
  _names=("${out[@]}")
}

# _amzn_tools — Core's pinned, SHA-256-checked downloads for every tool dnf left out, into
# ~/.local/bin: the list --home-only uses. Its library turns every admin step into a refusal,
# so it is loaded in a subshell, and what it could not do is carried back into the ledger.
_amzn_tools() {
  local notes line n="${#BLIB_FAILED[@]}"
  notes="$(mktemp)" || return 0
  (
    # shellcheck source=core/lib/home-lib.sh
    source "$DOTFILES/core/lib/home-lib.sh"
    blib_install_home_tools
    printf '%s\n' "${BLIB_FAILED[@]:n}" >"$notes"
  )
  while IFS= read -r line; do
    # Expected: the pinned tree-sitter needs glibc 2.35 and this box has 2.34. The
    # version-floor block below builds it with cargo, and reports it if that fails.
    case "$line" in '' | 'tree-sitter '*'does not start'*) continue ;; esac
    BLIB_FAILED+=("$line")
  done <"$notes"
  rm -f "$notes"
  hash -r
  blib_user_bindirs_on_path
  # Core pins no ARM build of this one.
  if ! command -v git-absorb >/dev/null && command -v cargo >/dev/null; then
    ux_spin "git-absorb (cargo — no pinned download for $(uname -m))" cargo_install --locked git-absorb ||
      note_fail "git-absorb: cargo build failed (log above) — retry later: cargo install --locked git-absorb"
  fi
}

# _amzn_report <name>… — the packages still without a command once everything has run. Not a
# failure: no re-run can fix it, only a repository this box does not have enabled.
_amzn_report() {
  local p bin
  local -a left=()
  for p in "$@"; do
    case "$p" in
    fd-find) bin=fd ;;
    ripgrep) bin=rg ;;
    git-delta) bin="delta" ;;
    tealdeer) bin=tldr ;;
    du-dust) bin=dust ;;
    difftastic) bin=difft ;;
    ShellCheck) bin=shellcheck ;;
    *) bin="$p" ;;
    esac
    command -v "$bin" >/dev/null 2>&1 || rpm -q --whatprovides "$p" >/dev/null 2>&1 || left+=("$p")
  done
  ((${#left[@]})) || return 0
  blib_warn "Amazon Linux's repositories do not have these, so they are not installed: ${left[*]}"
  # Not enabled for the user: AWS gives it no security tracking, and it replaces the system zlib.
  rpm -q spal-release >/dev/null 2>&1 ||
    blib_say "Amazon's extra repository has some of them: ${BLIB_SU:+$BLIB_SU }dnf install spal-release, then re-run"
}

# el_repos — EPEL plus CRB, the build repo EPEL's packages depend on. Each vendor names them
# differently. Best-effort: without them the box still gets the AppStream half.
el_repos() {
  local crb
  blib_say "EPEL + CRB (Enterprise Linux $EL_VER)"
  priv dnf -y install dnf-plugins-core >/dev/null || true
  case "$OS_ID" in
  ol)
    priv dnf -y install "oracle-epel-release-el$EL_VER" >/dev/null ||
      note_fail "EPEL not added — retry later: ${BLIB_SU:+$BLIB_SU }dnf install oracle-epel-release-el$EL_VER"
    crb="ol${EL_VER}_codeready_builder"
    ;;
  rhel)
    priv dnf -y install "https://dl.fedoraproject.org/pub/epel/epel-release-latest-$EL_VER.noarch.rpm" >/dev/null ||
      note_fail "EPEL not added — see docs.fedoraproject.org/en-US/epel/getting-started"
    crb="codeready-builder-for-rhel-$EL_VER-$(uname -m)-rpms"
    ;;
  *)
    priv dnf -y install epel-release >/dev/null ||
      note_fail "EPEL not added — retry later: ${BLIB_SU:+$BLIB_SU }dnf install epel-release"
    crb=crb
    ((EL_VER >= 9)) || crb=powertools
    ;;
  esac
  # On a registered RHEL box subscription-manager owns the repo file and rewrites it, so ask it first.
  if [[ "$OS_ID" == rhel ]] && command -v subscription-manager >/dev/null 2>&1 &&
    priv subscription-manager repos --enable "$crb" >/dev/null 2>&1; then
    return 0
  fi
  priv dnf config-manager --set-enabled "$crb" >/dev/null ||
    note_fail "CRB ($crb) not enabled — some EPEL packages will not install"
}

# ── preflight: the commands this script assumes ───────────────────────────────
# Fail HERE with the whole list, instead of dying halfway through provisioning with a
# cryptic error from whichever one happened to be reached first.
preflight_cmds() {
  local -a need=() missing=()
  # --links-only has NO hard requirements: wiring is pure shell plus coreutils. Notably it
  # must not demand git — the reusable CI test provisions only `bash zsh` and pre-seeds the
  # tpm dir precisely so the wiring path stays offline and deterministic.
  ((BLIB_LINKS_ONLY)) || need=(dnf rpm curl sed awk)
  ((IS_ATOMIC)) && ((!BLIB_LINKS_ONLY)) && need+=(rpm-ostree)
  local c
  for c in "${need[@]}"; do
    command -v "$c" >/dev/null 2>&1 || missing+=("$c")
  done
  if ((${#missing[@]})); then
    echo "Missing required command(s): ${missing[*]}" >&2
    echo "On Fedora: ${BLIB_SU:+$BLIB_SU }dnf install -y ${missing[*]}" >&2
    exit 1
  fi
  # git is a SOFT requirement, and only for the one-time tpm clone in blib_link_core —
  # which already degrades gracefully on failure. On a full run dnf installs git from
  # install/packages.txt anyway, well before the wiring step. So warn, never abort.
  if ! command -v git >/dev/null 2>&1 && [[ ! -d "$CONFIG/tmux/plugins/tpm" ]]; then
    blib_warn "git is not installed — the one-time tpm clone will be skipped; install git, then re-run with --links-only (or clone tpm by hand and press prefix + I)"
  fi
}
# shellcheck disable=SC2329
bootstrap_guard() {
  os_guard
  preflight_cmds
}

# A dry run must preview provisioning too, not silently skip half the script. The driver
# never fakes bootstrap_provision under --dry-run; this report-only hook (it runs unless
# --links-only) prints the plan instead — what dnf would be asked for, which extras are
# missing — and does nothing on a real run.
# shellcheck disable=SC2329
bootstrap_check() {
  [[ "${BLIB_DRY:-0}" != 0 ]] || return 0 # unset on a real run under set -u; the lib reads it the same way
  if ((IS_EL)); then
    blib_say "would refresh dnf metadata and enable EPEL + CRB (Enterprise Linux $EL_VER)"
  elif ((IS_AMZN)); then
    blib_say "would refresh dnf metadata (Amazon Linux 2023: no extra repositories)"
  elif ((IS_ATOMIC)); then
    blib_say "atomic edition: would layer RPM Fusion (free + nonfree) with rpm-ostree"
  else
    blib_say "would refresh dnf metadata and install RPM Fusion (free + nonfree)"
  fi
  if [[ -f "$DOTFILES/install/packages.txt" ]]; then
    _dry_pkgs=()
    mapfile -t _dry_pkgs < <(blib_read_pkgs "$DOTFILES/install/packages.txt")
    if ((IS_EL)); then el_pkgs _dry_pkgs; fi
    if ((IS_AMZN)); then amzn_pkgs _dry_pkgs; fi
    if ((IS_ATOMIC)); then
      blib_say "would rpm-ostree install --idempotent ${#_dry_pkgs[@]} packages into the NEXT deployment (live after a reboot): ${_dry_pkgs[*]}"
    else
      blib_say "would dnf install ${#_dry_pkgs[@]} packages: ${_dry_pkgs[*]}"
    fi
  else
    blib_warn "install/packages.txt is missing — a real run would abort here"
  fi
  for _t in starship atuin mise lazygit yazi dust xh sd viddy tldr procs doggo sesh gron shfmt carapace op ast-grep jj ouch jnv gping watchexec; do
    command -v "$_t" >/dev/null 2>&1 || blib_say "would install: $_t"
  done
  unset _t
  if ((IS_AMZN)); then
    blib_say "would download each tool dnf does not have from Core's pinned list (sha256-checked → ~/.local/bin)"
  fi
  if ((IS_EL)); then
    while IFS=$'\t' read -r _t _ _how _; do
      case "$_t" in '' | '#'*) continue ;; esac
      # A self row, or a tool the loop above already printed, would only repeat itself.
      case "$_how:$_t" in self:* | *:lazygit | *:yazi | *:viddy | *:ast-grep | *:jj | *:ouch | *:jnv | *:watchexec) continue ;; esac
      command -v "$_t" >/dev/null 2>&1 || blib_say "would install where EPEL lacks it: $_t ($_how)"
    done <"$DOTFILES/install/el-tools.tsv"
    unset _t _how
  fi
  # The two floored tools are not in the loop above: presence is not the question for
  # them, VERSION is. dnf resolves both on every lane and F43 clears neither, so a
  # `command -v` line here would print nothing on exactly the box that has the problem.
  _dotfiles_ts_meets_floor "$TREESITTER_FLOOR" ||
    blib_say "would install: tree-sitter-cli >=$TREESITTER_FLOOR (cargo — the packaged CLI is below the floor, or absent)"
  if _dotfiles_nvim_meets_floor "$NEOVIM_FLOOR"; then
    :
  elif ((IS_EL)); then
    blib_say "would install: neovim $EL_NVIM_VERSION (upstream's build, sha256-checked → ~/.local/opt/nvim)"
  elif ((IS_AMZN)); then
    blib_say "would install: neovim (upstream's build, from the same pinned list)"
  else
    blib_say "would warn: neovim is below the >=$NEOVIM_FLOOR floor nvim-treesitter needs (no automatic fix — see the warning at the end of a real run)"
  fi
}

# ── the desktop (--desktop) ───────────────────────────────────────────────────
# Declaring this is what turns Core's --desktop on: the packages here, then Core installs the
# bar's font, enables xrdp and links the configs (core/linux-desktop/README.md).
# shellcheck disable=SC2329
bootstrap_desktop() {
  blib_say "desktop packages (from install/desktop-packages.txt)"
  local -a pkgs=()
  blib_read_pkgs_into pkgs "$DOTFILES/install/desktop-packages.txt" || {
    note_fail "desktop: install/desktop-packages.txt is not readable — no desktop packages installed"
    return 0
  }
  local p
  if ((IS_ATOMIC)); then
    # Same rule as the main list: rpm-ostree refuses a name the base image already has.
    local -a todo=()
    for p in "${pkgs[@]}"; do rpm -q "$p" >/dev/null 2>&1 || todo+=("$p"); done
    ((${#todo[@]})) || return 0
    if priv rpm-ostree install --idempotent "${todo[@]}"; then
      ATOMIC_STAGED=$((ATOMIC_STAGED + ${#todo[@]}))
      blib_warn "desktop: layered into the next deployment — reboot, then re-run with --desktop to enable xrdp"
    else
      note_fail "desktop: rpm-ostree install failed — retry later: ${BLIB_SU:+$BLIB_SU }rpm-ostree install --idempotent ${todo[*]}"
    fi
    return 0
  fi
  dnf_install_available "${pkgs[@]}" || note_fail "desktop: dnf install did not complete"
  # dnf_install_available drops a missing name without a word, so ask rpm afterwards.
  for p in "${pkgs[@]}"; do
    rpm -q --whatprovides "$p" >/dev/null 2>&1 || note_fail "desktop package '$p' — did not install"
  done
}

bootstrap_provision() {
  # ── PATH: make the presence guards below tell the TRUTH ─────────────────────
  # Every `command -v <tool>` guard in this function decides whether to spend MINUTES
  # building from source. But cargo installs into ~/.cargo/bin and GOBIN is ~/.local/bin,
  # and NEITHER is on the PATH of the bash running this script — ~/.cargo/bin is added
  # only by os/fedora.zsh, i.e. only inside a Core *zsh*. Run ./bootstrap.sh from bash (a
  # fresh box, before `exec zsh`; or CI) and every guard reported "missing", so all six
  # Rust crates plus yazi rebuilt from source on EVERY run — minutes of work thrown away,
  # and under the old >/dev/null 2>&1 it looked like a hang. The atuin block below already
  # documents this exact trap ("Gate on the DESTINATION, never on `command -v atuin`");
  # this makes the same truth available to every other guard at once.
  #
  # Core's helper, NOT the hand-rolled `export PATH=` this used to be. The literal four-dir
  # list was a fork of core/lib/bootstrap-lib.sh :: blib_user_bindirs_on_path, which does
  # the same job and does two things the fork could not: it resolves CARGO_HOME and
  # GOBIN/GOPATH instead of hard-coding ~/.cargo and ~/.local, so a box with either set
  # elsewhere stops silently rebuilding its tools every run; and it adds only directories
  # that EXIST, so a bogus entry can never be injected. Two repos had grown their own copy
  # of this and a third had none at all, which is how the same defect shipped live to
  # openSUSE (dotgibson/dotfiles-core#748).
  #
  # `mkdir -p` FIRST, and that line is load-bearing rather than tidy. The helper adds only
  # directories that EXIST — deliberately, so it cannot inject a bogus PATH entry — but the
  # `export PATH=` this replaces added ~/.local/bin unconditionally. On a fresh box that
  # directory does not exist yet, so a straight swap would silently DROP it for the whole
  # first run: the starship installer writes into it at that point, the atuin block links
  # atuin into it, and then `command -v atuin` for the systemd user unit below would miss
  # the binary this script had just put there and skip the unit. Creating the directory we
  # are about to install into is a statement of intent, not a guess.
  mkdir -p "$HOME/.local/bin" 2>/dev/null || true
  # It adds only what exists, so it is called AGAIN below once mise.run has run and the
  # cargo builds may have created ~/.cargo/bin. Idempotent by construction.
  blib_user_bindirs_on_path

  # ── cargo builds go to DISK, not /tmp ───────────────────────────────────────
  # `cargo install` builds in $TMPDIR (default /tmp), and yazi-build nests a second build
  # there too. Fedora's /tmp is a tmpfs with a per-user quota; on a 4 GB box that quota is
  # ~1.5 GB, and yazi alone fills ~900 MB of it. Every later cargo block then dies with
  # EDQUOT, each failure reported only as a note_fail, so the box ends with no
  # ~/.cargo/bin at all. Exported for the rest of provisioning so every cargo block below
  # (and anything it spawns) inherits it. cargo removes its own temp dir on success;
  # cargo_install below sweeps what a FAILED build leaves, and bootstrap_closing removes
  # the whole dir and puts the caller's TMPDIR back (#208). The dir is unique PER RUN
  # (mktemp -d), never a fixed path: both of those deletes would otherwise reach into a
  # second bootstrap running at the same time and pull its builds out from under it.
  _BOOT_TMPDIR_ORIG="${TMPDIR-}"
  _BOOT_TMPDIR_WAS_SET="${TMPDIR+1}"
  _BOOT_TMP=""
  local _boot_tmp_base="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-bootstrap"
  if mkdir -p "$_boot_tmp_base" 2>/dev/null &&
    _BOOT_TMP="$(mktemp -d "$_boot_tmp_base/run.XXXXXX" 2>/dev/null)"; then
    export TMPDIR="$_BOOT_TMP"
  else
    _BOOT_TMP=""
  fi

  # cargo_install <args…> — `cargo install`, then sweep its build dirs even on FAILURE:
  # cargo keeps cargo-install* when a build dies, and yazi-build keeps its nested
  # yazi-build-*, so one failed crate used to strand GBs for the rest of the run. Targeted
  # globs, not the whole dir: ux_spin's own capture file lives in it while this runs.
  cargo_install() {
    local rc=0
    cargo install "$@" || rc=$?
    if [[ -n "${_BOOT_TMP:-}" ]]; then
      rm -rf -- "$_BOOT_TMP"/cargo-install* "$_BOOT_TMP"/yazi-build-*
    fi
    return "$rc"
  }

  # _dl_why <curl-rc> — the parenthetical for a failed download. curl's 23 is "failure
  # writing output": the network was fine and the DISK under $TMPDIR was not — a full
  # tmpfs or its per-user quota (#208). Blaming that on the network sent readers astray.
  _dl_why() {
    if (($1 == 23)); then
      printf 'could not write to %s — disk full or quota?' "${TMPDIR:-/tmp}"
    else
      printf 'offline?'
    fi
  }

  # _el_tools — Enterprise Linux: everything install/el-tools.tsv lists and dnf did not
  # supply. Runs straight after the dnf transaction, so the shared blocks further down find
  # these on PATH and skip.
  _el_tools() {
    local bin how src
    local -a assets=()
    while IFS=$'\t' read -r bin _ how src <&4; do
      case "$bin" in '' | '#'*) continue ;; esac
      if command -v "$bin" >/dev/null 2>&1; then continue; fi
      case "$how" in
      asset) assets+=("$src") ;;
      cargo)
        ux_spin "$bin (cargo — not in EPEL $EL_VER)" cargo_install --locked "$src" ||
          note_fail "$bin: cargo build failed (log above) — retry later: cargo install --locked $src"
        ;;
      go)
        GOBIN="$HOME/.local/bin" ux_spin "$bin (go install — not in EPEL $EL_VER)" go install "$src" ||
          note_fail "$bin: go install failed — retry later: GOBIN=$HOME/.local/bin go install $src"
        ;;
      pip)
        ux_spin "$bin (pip --user — not in EPEL $EL_VER)" python3 -m pip install --user --quiet "$src" ||
          note_fail "$bin: pip install failed — retry later: python3 -m pip install --user $src"
        ;;
      esac
    done 4<"$DOTFILES/install/el-tools.tsv"
    if ((${#assets[@]})); then blib_install_tool_assets "${assets[@]}"; fi
    blib_user_bindirs_on_path
  }

  # _el_neovim — upstream's release tarball, SHA-256-checked, when the nvim here is below the
  # floor. The whole tree goes to ~/.local/opt/nvim: bin/nvim without its share/ starts and
  # then fails on every built-in.
  _el_neovim() {
    if _dotfiles_nvim_meets_floor "$NEOVIM_FLOOR"; then return 0; fi
    local arch want tmp got rc=0 url dest="$HOME/.local/opt/nvim"
    case "$(uname -m)" in
    x86_64) arch=x86_64 want="$EL_NVIM_SHA256_X86_64" ;;
    aarch64) arch=arm64 want="$EL_NVIM_SHA256_AARCH64" ;;
    *)
      note_fail "neovim: no upstream build for $(uname -m), and EPEL's is below $NEOVIM_FLOOR"
      return 0
      ;;
    esac
    url="https://github.com/neovim/neovim/releases/download/v$EL_NVIM_VERSION/nvim-linux-$arch.tar.gz"
    blib_say "neovim $EL_NVIM_VERSION (upstream build, sha256-checked → ~/.local/opt/nvim)"
    tmp="$(mktemp -d)" || {
      note_fail "neovim: could not create a temp dir — skipped"
      return 0
    }
    curl -fsSL --retry 3 --max-time 300 "$url" -o "$tmp/nvim.tgz" || rc=$?
    got="$(sha256sum "$tmp/nvim.tgz" 2>/dev/null | cut -d' ' -f1)" || true
    if ((rc != 0)); then
      note_fail "neovim: download failed ($(_dl_why "$rc")) — $url"
    elif [[ "$got" != "$want" ]]; then
      note_fail "neovim: SHA-256 mismatch (expected $want, got ${got:-nothing}) — refused to install"
    elif mkdir "$tmp/x" && tar -xzf "$tmp/nvim.tgz" -C "$tmp/x" --strip-components=1 && [[ -x "$tmp/x/bin/nvim" ]]; then
      mkdir -p "${dest%/*}"
      rm -rf -- "$dest"
      if mv "$tmp/x" "$dest" && ln -sfn "$dest/bin/nvim" "$HOME/.local/bin/nvim"; then
        blib_ok "nvim → ~/.local/opt/nvim (linked into ~/.local/bin)"
      else
        note_fail "neovim: could not install into $dest"
      fi
    else
      note_fail "neovim: could not unpack the release tarball"
    fi
    rm -rf -- "$tmp"
    return 0
  }

  trap 'blib_sudo_keepalive_stop; _boot_tmp_cleanup' EXIT
  blib_sudo_keepalive_start || {
    echo "sudo authentication failed — cannot provision packages." >&2
    exit 1
  }

  local rel
  rel="$(rpm -E %fedora)"
  if ((IS_ATOMIC)); then
    # ── atomic: everything below LAYERS into the next deployment ──────────────
    # `dnf install` on a booted ostree/bootc host resolves the whole transaction and then
    # refuses ("this bootc system is configured to be read-only" — measured). The honest
    # verb is rpm-ostree: it layers into a NEW deployment that is live after a reboot, so
    # nothing installed here is on PATH during this run. --idempotent makes a re-run over
    # already-layered packages a no-op instead of an error.
    blib_say "RPM Fusion (free + nonfree) — layered"
    priv rpm-ostree install --idempotent \
      "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${rel}.noarch.rpm" \
      "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${rel}.noarch.rpm" \
      >/dev/null || note_fail "RPM Fusion release RPMs not layered (already in the base image, or the release RPM 404'd for F${rel})"
  else
    blib_say "dnf metadata refresh (makecache)"
    priv dnf -y makecache >/dev/null
  fi
  # RPM Fusion is Fedora's here. Nothing in install/packages.txt comes from it, so an
  # Enterprise Linux box is not given a third-party repo it does not need. Amazon Linux must
  # be named: %fedora expands there, to 34, the release it was branched from.
  if ((IS_EL)); then
    el_repos
  elif ! ((IS_ATOMIC || IS_AMZN)) && [[ "$rel" =~ ^[0-9]+$ ]]; then
    blib_say "RPM Fusion (free + nonfree)"
    priv dnf -y install \
      "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${rel}.noarch.rpm" \
      "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${rel}.noarch.rpm" \
      >/dev/null || note_fail "RPM Fusion repos not added (already present, or the release RPM 404'd for F${rel})"
  fi

  blib_say "dnf packages (from install/packages.txt)"
  local -a pkgs=()
  # Distinguish MISSING from EMPTY: a missing file made the process substitution fail
  # silently and the operator was told the file "lists no packages" — which is a very
  # different problem from the one they actually had.
  if [[ ! -f "$DOTFILES/install/packages.txt" ]]; then
    echo "install/packages.txt is missing from $DOTFILES — is this a complete clone?" >&2
    exit 1
  fi
  mapfile -t pkgs < <(blib_read_pkgs "$DOTFILES/install/packages.txt")
  if ((IS_EL)); then el_pkgs pkgs; fi
  if ((IS_AMZN)); then amzn_pkgs pkgs; fi
  # dnf5 fails the WHOLE transaction if any single requested pkg is unavailable
  # (and is fussy about already-installed ones) — dnf_install_available makes the
  # bulk install resilient: missing names are skipped instead of aborting.
  # Guard the empty case: an all-comment/blank packages.txt yields a zero-length
  # array, and `dnf install` with no args errors out — aborting the whole bootstrap
  # under `set -e`. Skip the install instead and carry on with the rest.
  if ((${#pkgs[@]})) && ((IS_ATOMIC)); then
    # rpm-ostree has no --skip-unavailable: one unknown name fails the whole layering.
    # dnf's metadata is readable on the host (only its transaction is refused), so ask it
    # which of the requested names resolve, and layer exactly those. Already-in-base names
    # are fine under --idempotent.
    local -a avail=() todo=() p
    mapfile -t avail < <(dnf -q repoquery --qf '%{name}\n' "${pkgs[@]}" 2>/dev/null | sort -u)
    ((${#avail[@]})) || avail=("${pkgs[@]}") # metadata unreadable: let rpm-ostree be the judge
    if ((${#avail[@]} < ${#pkgs[@]})); then
      blib_warn "$((${#pkgs[@]} - ${#avail[@]})) of ${#pkgs[@]} requested names are not in the enabled repos and are skipped"
    fi
    # Names the BASE IMAGE already provides must not be requested either: rpm-ostree
    # refuses them outright ("curl is already provided by … Use --allow-inactive") and
    # --idempotent only forgives packages already LAYERED (measured: one base-provided
    # name failed the whole 38-package layer). rpm -q reads the booted deployment's db.
    for p in "${avail[@]}"; do rpm -q "$p" >/dev/null 2>&1 || todo+=("$p"); done
    avail=("${todo[@]}")
    ((${#avail[@]})) || { blib_ok "rpm-ostree: every requested package is already in the base image or layered"; }
    if ((${#avail[@]})); then
      if priv rpm-ostree install --idempotent "${avail[@]}"; then
        ATOMIC_STAGED=$((ATOMIC_STAGED + ${#avail[@]}))
        blib_ok "rpm-ostree: ${#avail[@]} packages layered into the next deployment (${#pkgs[@]} requested)"
      else
        note_fail "rpm-ostree install failed — retry later: ${BLIB_SU:+$BLIB_SU }rpm-ostree install --idempotent ${avail[*]}"
      fi
    fi
  elif ((${#pkgs[@]})); then
    dnf_install_available "${pkgs[@]}"
    blib_ok "dnf packages installed (${#pkgs[@]} requested)"
  else
    blib_warn "install/packages.txt lists no packages — skipping dnf install"
  fi
  if ((IS_EL)); then
    _el_tools
    _el_neovim
  fi
  # First among the fallbacks: each block below skips a tool that is already on PATH.
  if ((IS_AMZN)); then _amzn_tools; fi

  # ── upstream installers: tools not reliably packaged on Fedora ──────────────
  # These three are a deliberate, documented trust decision (see SECURITY.md): we execute
  # code fetched at run time from starship.rs / setup.atuin.sh / mise.run. Two mitigations
  # apply to all of them; neither pretends to be full supply-chain verification.
  #
  #  1. DOWNLOAD THEN RUN, never `curl … | sh`. Piping straight into a shell executes each
  #     byte as it arrives, so a connection cut halfway through runs a TRUNCATED script —
  #     and a half-applied installer is exactly the state nobody tests. Landing the file
  #     first makes the fetch atomic: a failed/short download runs nothing at all.
  #  2. Install USER-LOCAL (~/.local/bin) where the installer allows it, so none of them
  #     needs root at all. starship defaults to /usr/local/bin and escalates on its own;
  #     -b puts it alongside everything else and drops that escalation entirely.
  #
  # run_installer <label> <url> [args...] — fetch to a temp file, sanity-check it, run it.
  run_installer() {
    local label="$1" url="$2"
    shift 2
    local tmp rc=0
    tmp="$(mktemp)" || {
      note_fail "$label: could not create a temp file — skipped"
      return 0
    }
    curl -fsSL --max-time 60 "$url" -o "$tmp" || rc=$?
    if ((rc != 0)); then
      rm -f "$tmp"
      note_fail "$label: download failed ($(_dl_why "$rc")) — retry later: curl -fsSL $url -o /tmp/$label.sh && sh /tmp/$label.sh"
      return 0
    fi
    # A proxy/captive portal that answers with an HTML error page is still a 200; refuse to
    # execute anything that is not recognisably a shell script.
    if [[ ! -s "$tmp" ]] || ! head -c 200 "$tmp" | grep -qE '^#!|^#'; then
      rm -f "$tmp"
      note_fail "$label: downloaded installer does not look like a shell script — refusing to run it (captive portal or proxy error page?)"
      return 0
    fi
    sh "$tmp" "$@" >/dev/null || rc=$?
    rm -f "$tmp"
    ((rc == 0)) || note_fail "$label: installer exited $rc — retry later: curl -fsSL $url -o /tmp/$label.sh && sh /tmp/$label.sh"
    return 0
  }

  if ! command -v starship >/dev/null; then
    blib_say "starship (official installer → ~/.local/bin)"
    mkdir -p "$HOME/.local/bin"
    run_installer starship https://starship.rs/install.sh -y -b "$HOME/.local/bin"
  fi
  if ! command -v atuin >/dev/null; then
    blib_say "atuin (official installer)"
    # --non-interactive is REQUIRED, not a preference. Without it setup.atuin.sh probes for
    # a terminal with `{ exec 3</dev/tty; } 2>/dev/null` under `set -eu`, and in POSIX sh a
    # failed redirection on the special builtin `exec` EXITS the shell, even inside an
    # `if`. So with no controlling tty (CI, a detached or agent-driven run) the installer
    # dies with status 1 on its fourth line, having printed nothing. With a tty it instead
    # asks its import/register/setup prompts, which run_installer's >/dev/null would hide,
    # leaving an invisible prompt waiting on /dev/tty. Neither belongs in bootstrap.
    #
    # The installer also edits shell rc files, and none of it is wanted here: Core runs
    # `atuin init zsh` itself (00-tools.zsh), and the ~/.local/bin link below puts atuin on
    # PATH. So: ATUIN_NO_MODIFY_PATH=1 stops the inner release installer's `. ~/.atuin/bin/env`
    # lines (.profile, .bashrc, .bash_profile, .bash_login, .zshrc, .zshenv), and the outer
    # script's unconditional `eval "$(atuin init zsh|bash)"` appends are undone by putting
    # ~/.zshrc and ~/.bashrc back exactly as they were. Restore, not a sed: a line the user
    # wrote themselves before this run must survive. A file the installer CREATED is removed
    # only if nothing but its init line is in it.
    local -a _atuin_rcs=("${ZDOTDIR:-$HOME}/.zshrc" "$HOME/.bashrc")
    local _atuin_bak _i
    _atuin_bak="$(mktemp -d)" || _atuin_bak=""
    if [[ -n "$_atuin_bak" ]]; then
      for _i in "${!_atuin_rcs[@]}"; do
        [[ -f "${_atuin_rcs[_i]}" ]] && cp -p -- "${_atuin_rcs[_i]}" "$_atuin_bak/$_i"
      done
    fi
    ATUIN_NO_MODIFY_PATH=1 run_installer atuin https://setup.atuin.sh --non-interactive
    if [[ -n "$_atuin_bak" ]]; then
      for _i in "${!_atuin_rcs[@]}"; do
        if [[ -f "$_atuin_bak/$_i" ]]; then
          # `cat >` rather than cp/mv: keeps the file's inode, and writes THROUGH a symlink.
          cmp -s -- "$_atuin_bak/$_i" "${_atuin_rcs[_i]}" ||
            cat -- "$_atuin_bak/$_i" >"${_atuin_rcs[_i]}" ||
            note_fail "atuin: could not undo the installer's edit to ${_atuin_rcs[_i]} — remove its 'atuin init' line by hand"
        elif [[ -f "${_atuin_rcs[_i]}" ]] &&
          ! grep -qvE '^[[:space:]]*$|^eval "\$\(atuin init (zsh|bash)\)"$' -- "${_atuin_rcs[_i]}"; then
          rm -f -- "${_atuin_rcs[_i]}"
        fi
      done
      rm -rf -- "$_atuin_bak"
    fi
  fi
  # atuin's installer hard-codes ~/.atuin/bin (install.sh: ATUIN_BIN="$HOME/.atuin/bin/atuin")
  # and appends its own init line to ~/.zshrc — but wire_links() below REPLACES that file with
  # the managed loader, and core/zsh/00-tools.zsh prepends only ~/.local/bin before it probes
  # for tools. Without this link `atuin` is off PATH in a Core shell, so HAVE_ATUIN never gets
  # set and the whole integration (cached init, Ctrl+E, the daemon config) is silently absent
  # on a freshly bootstrapped box. Link it into the dir Core already prepends rather than
  # teaching the 00 band a new PATH entry.
  # Best-effort like the installers above: this script runs under `set -euo pipefail`, and a
  # convenience symlink must not abort a bootstrap because ~/.local/bin is read-only, HOME is
  # mounted oddly, or something already occupies the target.
  # Gate on the DESTINATION, never on `command -v atuin`. That probe reads the PATH of the
  # bash running THIS script, not the PATH a Core zsh will build — and atuin's installer
  # appends `. ~/.atuin/bin/env` to ~/.bashrc, so bootstrapping from a bash that has already
  # sourced it makes the probe succeed and silently skips the very link this block exists to
  # create. The failure is invisible until a login zsh (which never reads ~/.bashrc) starts
  # with ~/.atuin/bin off PATH and HAVE_ATUIN unset.
  if [[ -x "$HOME/.atuin/bin/atuin" ]] &&
    [[ "$(readlink -f "$HOME/.local/bin/atuin" 2>/dev/null)" != "$(readlink -f "$HOME/.atuin/bin/atuin" 2>/dev/null)" ]]; then
    # -n avoids dereferencing a symlink-to-directory destination (so we don't create ~/.local/bin/atuin/atuin).
    # If a real directory occupies the target path, ln will fail and we warn.
    if mkdir -p "$HOME/.local/bin" 2>/dev/null &&
      ln -sfn "$HOME/.atuin/bin/atuin" "$HOME/.local/bin/atuin" 2>/dev/null; then
      blib_ok "linked ~/.atuin/bin/atuin -> ~/.local/bin/atuin (so 00-tools.zsh can see it)"
    else
      note_fail "could not link ~/.atuin/bin/atuin into ~/.local/bin — atuin stays invisible to Core's tool detection; add ~/.atuin/bin to PATH by hand"
    fi
  fi

  # ── atuin daemon: the systemd half of the opt-in (dotfiles-core#335) ─────────
  # Core ships atuin/config.toml with [daemon] OFF and the unit as an EXAMPLE, because the
  # launcher is OS-native. This is Fedora's: install the user unit and enable it. Guarded on
  # a real user manager — on WSL without `systemd=true` in /etc/wsl.conf there is none, and
  # os/fedora.zsh falls back to atuin's own autostart there instead.
  if command -v atuin >/dev/null 2>&1 && [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null 2>&1; then
    local unit_src="$DOTFILES/core/examples/atuin-daemon.service"
    local unit_dst="$HOME/.config/systemd/user/atuin-daemon.service"
    # Capability probe, not a version parse: an atuin too old to know `daemon` would let the
    # unit start and fail on repeat, and the unit is Restart=on-failure/RestartSec=3 — i.e. a
    # restart loop for as long as the box is up. Ask the binary instead of trusting a number.
    if ! atuin daemon --help >/dev/null 2>&1; then
      blib_warn "installed atuin has no 'daemon' subcommand (too old) — skipping the unit; upgrade atuin to use daemon mode"
      unit_src=""
    fi
    if [[ -n "$unit_src" && -f "$unit_src" ]]; then
      blib_say "atuin daemon (systemd user unit)"
      # Also best-effort: an unwritable ~/.config or a read-only HOME must not take the whole
      # bootstrap down over an opt-in daemon. Only enable a unit we actually wrote.
      if (mkdir -p "${unit_dst%/*}" 2>/dev/null && install -m 0644 "$unit_src" "$unit_dst" 2>/dev/null); then
        systemctl --user daemon-reload >/dev/null 2>&1 || true
        if systemctl --user enable --now atuin-daemon >/dev/null 2>&1; then
          blib_ok "atuin-daemon enabled — 'loginctl enable-linger \"\$USER\"' keeps it up outside a login session"
        else
          # Never fatal: 00-tools.zsh probes the socket and forces the daemon off for that
          # shell when nothing is listening, so a failed enable costs the lock relief, not a
          # working shell.
          blib_warn "atuin-daemon not enabled (no user systemd session?) — shells fall back to direct SQLite writes"
        fi
      else
        blib_warn "could not install the atuin-daemon unit into ~/.config/systemd/user — skipping; shells fall back to direct SQLite writes"
      fi
    fi
  fi
  # `yazi-build` is the ONLY crate that installs yazi from crates.io. This block previously
  # asked for `yazi-fs`, which is a library crate (no [[bin]]) and can never produce the
  # `yazi` binary the guard tests for — so the guard was permanently false and every single
  # bootstrap rebuilt the whole yazi workspace (a hundred-plus crates, many minutes) only to
  # discard it. Under the old `>/dev/null 2>&1` that is indistinguishable from a hang, and it
  # is why `./bootstrap.sh` "never completed" here.
  #
  # `yazi-fm` (which does declare [[bin]] name = "yazi") is NOT the fix either — verified by
  # building it: yazi-cli's build.rs panics on purpose with "Due to Cargo's limitations, the
  # `yazi-fm` and `yazi-cli` crates on crates.io must be built with
  # `cargo install --force yazi-build`". --force is upstream's own instruction, and harmless
  # here because the guard above already skips the block once `yazi` exists.
  #
  # Note ux_spin does its own output handling (it captures the build log and replays it only
  # on failure), so it must NOT be wrapped in >/dev/null 2>&1 — that would silence the
  # spinner itself and discard the log that explains a failed build. Same for every ux_spin
  # call below.
  if ! command -v yazi >/dev/null && command -v cargo >/dev/null; then
    ux_spin "yazi (cargo — builds from source)" \
      cargo_install --force --locked yazi-build || note_fail "yazi: cargo build failed (log above) — retry later: cargo install --force --locked yazi-build"
  fi
  # mise — polyglot runtime manager (node/python/go/...). Portable; activated in
  # core/zsh/00-tools.zsh. Install the binary here; runtimes are fetched separately
  # with `mise install` (kept out of bootstrap so it stays fast/predictable), with ONE
  # exception: when no system Go exists, _dotfiles_go_install runs `mise install go@latest`
  # so doggo/sesh/gron have a toolchain to build with. Nothing else installs a runtime here.
  if ! command -v mise >/dev/null && [[ ! -x "$HOME/.local/bin/mise" ]]; then
    blib_say "mise (official installer)"
    run_installer mise https://mise.run
  fi
  # Re-run the PATH prelude: the helper adds only directories that already EXIST, and
  # ~/.local/bin is the one mise.run may have just created. Without this the
  # `command -v mise` arm of _dotfiles_go_install below is blind to the mise this script
  # just installed — the exact probe that shipped a broken bootstrap to openSUSE
  # (dotgibson/dotfiles-core#748). Same for ~/.cargo/bin after the crate builds above.
  blib_user_bindirs_on_path
  # lazygit isn't in Fedora's base repos — pull it from the well-known COPR. (Enterprise
  # Linux never gets here for it: _el_tools builds it, and a miss there is already recorded.
  # Nor does Amazon Linux, where _amzn_tools downloads it.)
  if ! ((IS_EL || IS_AMZN)) && ! command -v lazygit >/dev/null; then
    blib_say "lazygit (COPR atim/lazygit)"
    # stderr stays VISIBLE on every privileged call from here down (only stdout is
    # silenced). Hiding it is what made a mid-run sudo prompt invisible; it also hid the
    # reason a COPR install failed.
    if ((IS_ATOMIC)); then
      # `dnf copr enable` needs the dnf5-plugins layer, which is not live until a reboot;
      # the COPR repo file is one curl into the writable /etc, then lazygit layers.
      priv sh -c "curl -fsSL 'https://copr.fedorainfracloud.org/coprs/atim/lazygit/repo/fedora-${rel}/atim-lazygit-fedora-${rel}.repo' -o /etc/yum.repos.d/_copr:copr.fedorainfracloud.org:atim:lazygit.repo" >/dev/null 2>&1 || true
      if priv rpm-ostree install --idempotent lazygit >/dev/null; then
        ATOMIC_STAGED=$((ATOMIC_STAGED + 1))
      else
        note_fail "lazygit: COPR layer failed — retry later: ${BLIB_SU:+$BLIB_SU }rpm-ostree install lazygit"
      fi
    else
    priv dnf -y install dnf5-plugins >/dev/null || true
    priv dnf -y copr enable atim/lazygit >/dev/null || true
    priv dnf -y install lazygit >/dev/null ||
      note_fail "lazygit: COPR install failed — retry later: ${BLIB_SU:+$BLIB_SU }dnf copr enable atim/lazygit && ${BLIB_SU:+$BLIB_SU }dnf install lazygit"
    fi
  fi

  # ── doctor-probed tools not (reliably) in Fedora repos ─────────────────────
  # Round out core-doctor's modern-CLI set. All best-effort (|| true) + presence-
  # guarded — same discipline as starship/atuin/yazi above; a failure here never
  # aborts bootstrap. xh via cargo (not in Fedora repos);
  # doggo/carapace/sesh via go install (using an ephemeral mise-provided go when the
  # toolchain isn't already present); op via 1Password's official dnf repo.
  # GOBIN → ~/.local/bin so go-installed binaries land on PATH (the Fedora shell
  # layer prefixes ~/.local/bin + ~/.cargo/bin, but NOT go's default ~/go/bin).
  _dotfiles_go_install() { # <import-path@version> <binary-name>
    [ "$#" -ge 2 ] || return 0
    if command -v "$2" >/dev/null 2>&1; then return 0; fi
    local gobin="$HOME/.local/bin"
    mkdir -p "$gobin" 2>/dev/null || true
    if command -v go >/dev/null 2>&1; then
      # GOTOOLCHAIN=auto: a distro's Go is set to refuse a module that asks for a newer one
      # (doggo wants 1.27.5, Amazon Linux has 1.26). With auto, go fetches that toolchain
      # itself, and will only do so checked against Go's public checksum database, which
      # Amazon's build also turns off.
      GOTOOLCHAIN=auto GOSUMDB=sum.golang.org GOBIN="$gobin" ux_spin "$2 (go install)" go install "$1" ||
        note_fail "$2: go install failed — retry later: GOTOOLCHAIN=auto GOSUMDB=sum.golang.org GOBIN=$gobin go install $1"
    elif command -v mise >/dev/null 2>&1; then
      # The toolchain is installed EXPLICITLY first; `mise exec go@latest` does not fetch it.
      # Core's mise/config.toml sets `auto_install = false` (explicit installs only), and
      # current mise (verified 2026.10.7) inherits that into `exec_auto_install` too, so a
      # bare `mise exec` on a box with no Go fails in ~2s with "go couldn't exec process".
      # `mise install` is a no-op once Go is present, so only the first of the three
      # callers pays for the download.
      ux_spin "go toolchain (mise install go@latest)" mise install go@latest &&
        GOBIN="$gobin" ux_spin "$2 (go install via mise)" mise exec go@latest -- go install "$1" ||
        note_fail "$2: go install failed — retry later: mise install go@latest && GOBIN=$gobin mise exec go@latest -- go install $1"
    else
      note_fail "$2: needs Go — install later with: GOBIN=$gobin go install $1"
    fi
    return 0
  }
  # Each of these is a from-source Rust build costing minutes. Run them under ux_spin (which
  # keeps a live elapsed-time readout and replays the log only on failure) instead of
  # >/dev/null 2>&1, so a slow build reads as progress rather than as a wedged script.
  # dust IS packaged (`du-dust`, F43→rawhide, binary /usr/bin/dust) and is in
  # install/packages.txt, so on a normal box the guard below sees it and this block is a
  # no-op. It stays as the safety net for the one case the RPM can't cover: the dnf
  # install runs with --skip-unavailable, so if du-dust ever follows sd/gron out of the
  # repos the name is dropped SILENTLY and cargo picks it up here instead.
  if ! command -v dust >/dev/null && command -v cargo >/dev/null; then
    ux_spin "dust (cargo fallback — RPM du-dust preferred; crate du-dust)" \
      cargo_install --locked du-dust || note_fail "dust: cargo build failed (log above) — retry later: cargo install --locked du-dust"
  fi
  if ! command -v xh >/dev/null && command -v cargo >/dev/null; then
    ux_spin "xh (cargo; not in Fedora repos)" \
      cargo_install --locked xh || note_fail "xh: cargo build failed (log above) — retry later: cargo install --locked xh"
  fi
  # sd (sed replacement) was retired from Fedora after F41 — rust-sd's `sd` subpackage
  # last built 1.0.0-4.fc41, so `dnf install sd` fails on current releases. Same story
  # as gron below, just Rust instead of Go.
  if ! command -v sd >/dev/null && command -v cargo >/dev/null; then
    ux_spin "sd (cargo — retired from Fedora repos after F41)" \
      cargo_install --locked sd || note_fail "sd: cargo build failed (log above) — retry later: cargo install --locked sd"
  fi
  # viddy (watch replacement; Core aliases watch->viddy, HAVE_VIDDY-guarded) is a Rust
  # CLI, not in Fedora repos — build from source via cargo like xh/sd above.
  if ! command -v viddy >/dev/null && command -v cargo >/dev/null; then
    ux_spin "viddy (cargo — watch replacement; not in Fedora repos)" \
      cargo_install --locked viddy || note_fail "viddy: cargo build failed (log above) — retry later: cargo install --locked viddy"
  fi
  # core-doctor's dev/repo + opt-in rows that dnf does not carry on any current release
  # (ast-grep, jj, ouch, jnv, gping, watchexec). The dnf-packaged half of that set
  # (difftastic, uv, ShellCheck, shfmt, hyperfine, lnav, git-absorb) is in packages.txt.
  # Same presence-guarded cargo pattern as xh/sd/viddy above. Two crate names differ from
  # the binary: jj ships as `jj-cli` (the `jujutsu` crate is a redirect stub, see
  # PORTING-MATRIX.md footnote 8) and watchexec as `watchexec-cli`.
  local _bin _crate
  for _bin in ast-grep:ast-grep jj:jj-cli jnv:jnv gping:gping watchexec:watchexec-cli; do
    _crate="${_bin#*:}" _bin="${_bin%%:*}"
    if ! command -v "$_bin" >/dev/null && command -v cargo >/dev/null; then
      ux_spin "$_bin (cargo — not in Fedora repos)" \
        cargo_install --locked "$_crate" || note_fail "$_bin: cargo build failed (log above) — retry later: cargo install --locked $_crate"
    fi
  done
  unset _bin _crate
  # ouch is NOT in the loop above: a default `cargo install ouch` cannot build here at all.
  # Its default `unrar` feature pulls unrar-ng-sys, whose build.rs unconditionally passes
  # `-stdlib=libc++`, and this box has GCC + libstdc++ (PORTING-MATRIX.md, the GURU ouch
  # note). `bzip3` is dropped too: libbzip3-sys runs bindgen, which needs libclang, and
  # nothing here installs clang. Verified on F44: ouch 0.8.3 builds with exactly this set.
  # The cost is RAR and .bz3 support; every other format ouch handles is kept.
  local _ouch_feat="use_zlib,use_zstd_thin"
  if ! command -v ouch >/dev/null && command -v cargo >/dev/null; then
    ux_spin "ouch (cargo, without RAR/bz3 — not in Fedora repos)" \
      cargo_install --locked ouch --no-default-features --features "$_ouch_feat" ||
      note_fail "ouch: cargo build failed (log above) — retry later: cargo install --locked ouch --no-default-features --features $_ouch_feat"
  fi

  # ── nvim-treesitter's two version floors (#192) ────────────────────────────
  # TREESITTER_FLOOR and NEOVIM_FLOOR are declared at the top of this file; the helpers
  # that read them are beside the declarations. These are the two call sites, and they
  # sit HERE — after the dnf/rpm-ostree transaction — on purpose: the probe must measure
  # what will actually run, not what the repo index claims.
  #
  # ATOMIC_STAGED, not IS_ATOMIC: on a Silverblue / Kinoite / bootc host the packages above were
  # LAYERED INTO THE NEXT DEPLOYMENT and are not live in this run, so `nvim --version`
  # would read the base image and warn about a box that is already fixed, and the
  # tree-sitter guard would spend minutes building a crate whose ~/.cargo/bin result would
  # then permanently shadow the layered RPM. Gate on the STAGED COUNT rather than on
  # IS_ATOMIC so an atomic box that is already fully layered — counter zero, packages live
  # — still gets probed. (The counter is also bumped by the lazygit COPR layer above, so
  # an otherwise-current atomic box that layered only lazygit skips these too. That is a
  # conservative false-skip on a box with a reboot pending anyway; the next run probes.)
  if ((ATOMIC_STAGED)); then
    blib_say "nvim/tree-sitter floors: skipped — packages are staged for the next deployment, not live yet (re-run after the reboot)"
  else
    # tree-sitter is VERSION-guarded, not presence-guarded, and that is the whole point.
    # `tree-sitter-cli` IS in install/packages.txt and resolves on every lane, but F43
    # ships 0.25.10 — BELOW the floor. dnf's binary satisfies `command -v tree-sitter`, so
    # a presence guard like its neighbours above would skip the build and leave the box
    # below the floor in silence, with nvim-treesitter quietly broken and nothing said.
    # The fix works because blib_user_bindirs_on_path PREPENDS ~/.cargo/bin ahead of
    # /usr/bin, so a cargo-built 0.26.x SHADOWS the older RPM rather than losing to it.
    if ! _dotfiles_ts_meets_floor "$TREESITTER_FLOOR"; then
      if command -v cargo >/dev/null; then
        ux_spin "tree-sitter-cli (cargo — dnf's build is below the >=$TREESITTER_FLOOR floor, or absent)" \
          cargo_install --locked tree-sitter-cli ||
          note_fail "tree-sitter-cli: cargo build failed (log above) — retry later: cargo install --locked tree-sitter-cli"
      else
        # Do NOT let this one go quiet. A box below the floor with nvim-treesitter broken
        # and nothing said is the exact bug this guard exists to fix.
        blib_warn "tree-sitter-cli is absent or below nvim-treesitter's >=$TREESITTER_FLOOR floor and cargo is not installed — install it (${BLIB_SU:+$BLIB_SU }dnf install cargo) then: cargo install --locked tree-sitter-cli (or: mise use -g tree-sitter)"
      fi
    fi
    # neovim: the OTHER half of the same requirement, and the half that had no guard at
    # all until #192 — packages.txt installed a `neovim` that nvim-treesitter will not
    # load on at all on F43 (0.11.6), while the block above carefully version-checked its
    # DEPENDENCY.
    #
    # WARN-ONLY, deliberately, and the reason is not Alpine's. Alpine cannot offer a
    # fallback (upstream's releases are glibc-linked AppImages that will not run on musl);
    # glibc Fedora could. It is declined anyway: swapping the system editor mid-bootstrap
    # is a far larger intervention than adding a missing CLI, a mise shim silently changes
    # what `nvim` means on the box, and F43 — the only affected lane — goes EOL about four
    # weeks after F45's GA. Name the two real fixes and let the operator choose. blib_warn
    # and NOT note_fail: this must not fail the run, even under --strict.
    # Not on Enterprise Linux or Amazon Linux: _el_neovim and _amzn_tools install one there,
    # and record it if they could not.
    if ! ((IS_EL || IS_AMZN)) && ! _dotfiles_nvim_meets_floor "$NEOVIM_FLOOR"; then
      blib_warn "neovim is absent or below nvim-treesitter's >=$NEOVIM_FLOOR floor (F43 ships 0.11.6; F44/F45/rawhide ship 0.12.5) — nvim-treesitter will not load. Fix: move this box to F44+, or install a newer nvim (mise use -g neovim@0.12)"
    fi
  fi
  # tealdeer + procs are still in install/packages.txt and still install cleanly on
  # F43/F44, but both went orphan and neither was rebuilt for rawhide/F45 — the same
  # orphan→dropped path sd already finished. These two blocks are what makes that
  # transition a non-event: on F43/F44 dnf supplies the binary and the presence guard
  # skips the build; from F45 on, `--skip-unavailable` drops the name from the dnf
  # transaction and cargo picks it up here. Note the tealdeer guard probes `tldr` —
  # that's the binary the crate installs, `tealdeer` is only the package name.
  if ! command -v tldr >/dev/null && command -v cargo >/dev/null; then
    ux_spin "tealdeer (cargo — orphaned; last Fedora build F44)" \
      cargo_install --locked tealdeer || note_fail "tealdeer: cargo build failed (log above) — retry later: cargo install --locked tealdeer"
  fi
  if ! command -v procs >/dev/null && command -v cargo >/dev/null; then
    ux_spin "procs (cargo — orphaned; last Fedora build F44)" \
      cargo_install --locked procs || note_fail "procs: cargo build failed (log above) — retry later: cargo install --locked procs"
  fi
  blib_say "doggo / sesh / gron (go install where absent)"
  _dotfiles_go_install github.com/mr-karan/doggo/cmd/doggo@latest doggo
  _dotfiles_go_install github.com/joshmedeski/sesh/v2@latest sesh
  # gron was orphaned + dropped from Fedora (last in F41/42), so `dnf install gron`
  # fails on current releases — install it from source like the others above.
  _dotfiles_go_install github.com/tomnomnom/gron@latest gron
  # shfmt is packaged through F44 only (F45/rawhide carry neither shfmt nor
  # golang-mvdan-sh). On F43/F44 dnf supplies it and _dotfiles_go_install's presence guard
  # skips the build; on F45+ `--skip-unavailable` drops the name and it is built here.
  _dotfiles_go_install mvdan.cc/sh/v3/cmd/shfmt@latest shfmt

  # carapace: upstream's official RPM, NOT `go install`.
  #
  # `go install github.com/carapace-sh/carapace-bin/cmd/carapace@latest` cannot ever work,
  # and this is a permanent property of the module rather than a transient break. Its go.mod
  # carries two `replace` directives (spf13/pflag → carapace-pflag, kevinburke/ssh_config →
  # carapace-sh/ssh_config), and `go install pkg@version` refuses any module that does,
  # because a replace would make the build differ from building it as the main module:
  #   "The go.mod file for the module providing named packages contains one or more replace
  #    directives. It must not contain directives that would cause it to be interpreted
  #    differently than if it were the main module."
  # The old call therefore failed on EVERY bootstrap, and until the cargo/go steps moved onto
  # ux_spin it failed invisibly — `>/dev/null 2>&1` swallowed the explanation and the run just
  # never produced a `carapace`.
  #
  # Upstream publishes an official .rpm per release, which lands in /usr/bin. Be exact about
  # what that does and does not buy, because an earlier revision of this comment claimed the
  # opposite: installing from a release URL does NOT add a repo, so NOTHING upgrades carapace
  # afterwards. Not `dnf upgrade`, not `up`, and not a later bootstrap either — the
  # `command -v carapace` guard below skips the whole block once the binary exists. Upstream
  # ships no yum/dnf repo and Fedora does not package it, so there is no upgrade source to
  # point at; updating is a deliberate manual step, and `carapace --version` is how you'd know
  # you are behind:
  #   sudo dnf -y install "$(curl -fsSL https://api.github.com/repos/carapace-sh/carapace-bin/releases/latest \
  #     | grep -o '"browser_download_url": *"[^"]*linux_amd64\.rpm"' | cut -d'"' -f4 | head -1)"
  # That is the real cost of this route. It is still the right one: `go install` cannot work
  # at all (see above), so the choice is a manually-updated binary or no carapace.
  # Resolve the newest asset for THIS arch with grep/cut (no jq dependency) rather than pinning a version that would rot.
  if ! command -v carapace >/dev/null; then
    blib_say "carapace (upstream RPM — go install is impossible, see above)"
    local _cara_arch=""
    case "$(uname -m)" in
    x86_64) _cara_arch=amd64 ;;
    aarch64) _cara_arch=arm64 ;;
    esac
    if [[ -z "$_cara_arch" ]]; then
      note_fail "carapace: no upstream RPM for $(uname -m) — skipping; see github.com/carapace-sh/carapace-bin/releases"
    else
      local _cara_url=""
      _cara_url="$(curl -fsSL --max-time 30 \
        https://api.github.com/repos/carapace-sh/carapace-bin/releases/latest 2>/dev/null |
        grep -o "\"browser_download_url\": *\"[^\"]*linux_${_cara_arch}\.rpm\"" |
        cut -d'"' -f4 | head -1)" || true
      if [[ -n "$_cara_url" ]]; then
        if ((IS_ATOMIC)); then
          if priv rpm-ostree install --idempotent "$_cara_url" >/dev/null; then
            ATOMIC_STAGED=$((ATOMIC_STAGED + 1))
          else
            note_fail "carapace: RPM layer failed — retry later: ${BLIB_SU:+$BLIB_SU }rpm-ostree install $_cara_url"
          fi
        else
          priv dnf -y install "$_cara_url" >/dev/null ||
            note_fail "carapace: RPM install failed — retry later: ${BLIB_SU:+$BLIB_SU }dnf install $_cara_url"
        fi
      else
        note_fail "carapace: could not resolve the latest linux_${_cara_arch} RPM (offline? API rate-limited?) — see github.com/carapace-sh/carapace-bin/releases"
      fi
    fi
  fi
  # op — 1Password CLI, via 1Password's official signed dnf repo.
  if ! command -v op >/dev/null; then
    blib_say "op (1Password CLI — official repo)"
    # This repo needs the signing key in TWO places, and they are not the same place.
    #
    #   gpgcheck=1      → PACKAGE signatures, checked against the rpm keyring
    #                     (`rpm --import`, below). Global, one copy, root-owned.
    #   repo_gpgcheck=1 → REPOSITORY METADATA signatures, which dnf5 checks against a
    #                     PER-REPO, PER-USER keyring at <cachedir>/<repo>/pubring —
    #                     /var/cache/libdnf5/... for root, ~/.cache/libdnf5/... for you.
    #
    # Seeding only the rpm keyring is what broke this box: root's dnf picked the key up on
    # its first transaction, the invoking user's never did, and so every NON-ROOT
    # `dnf --refresh` stopped to ask permission to import it. Those callers (`up`'s
    # post-upgrade refresh, the maintenance runner's upgradable count, the shell nudge) all
    # capture stdout and discard stderr, so the question was invisible — and because a
    # declined import is never persisted, it came back every single time. `up` and
    # `maint-run` both hung forever with no output.
    #
    # So: import to the rpm keyring, then warm the USER's dnf cache too. -y accepts the
    # key non-interactively and </dev/null guarantees this can never be the thing that
    # blocks a bootstrap, belt and braces.
    #
    # Writing the repo file after a FAILED import (the old `|| true`) leaves a repo that is
    # enabled but unverifiable, and every later dnf transaction — including ones that have
    # nothing to do with op — errors with "repomd.xml GPG signature verification error:
    # Signing key not found". Gate the repo file on the import so a transient network failure
    # costs us op, not the package manager.
    #
    # FINGERPRINT-VERIFIED. `rpm --import <https-url>` trusts whatever the TLS connection
    # returns: it establishes that *something at that host* served a key, not that it is
    # 1Password's key, and from then on that key validates every package the repo ships.
    # Fetch it, check the fingerprint against the published value, and only then import.
    # If 1Password rotates the key this check FAILS CLOSED (no op, loud warning) rather
    # than silently trusting the replacement — which is the entire point.
    local _op_fpr_want="3FEF9748469ADBE15DA7CA80AC2D62742012EA22"
    local _op_key="" _op_fpr_got="" _op_rc=0
    # A failed mktemp is a local write failure too (a full disk or quota) — rc 23 makes
    # _dl_why say so, instead of blaming the network for a fetch that never ran.
    _op_key="$(mktemp)" || { _op_key=""; _op_rc=23; }
    if [[ -n "$_op_key" ]]; then
      curl -fsSL --max-time 30 \
        https://downloads.1password.com/linux/keys/1password.asc -o "$_op_key" 2>/dev/null || _op_rc=$?
    fi
    if [[ -n "$_op_key" ]] && ((_op_rc == 0)); then
      # gpg prints the fingerprint without needing a keyring (--with-colons field 10 of the fpr row).
      if command -v gpg >/dev/null 2>&1; then
        _op_fpr_got="$(gpg --show-keys --with-colons "$_op_key" 2>/dev/null |
          awk -F: '$1=="fpr"{print $10; exit}')"
      else
        note_fail "op: gpg is not installed — cannot verify 1Password's key fingerprint; skipping the repo"
        _op_fpr_got="SKIP"
      fi
    else
      note_fail "op: could not download 1Password's signing key ($(_dl_why "$_op_rc")) — skipping the repo"
      _op_fpr_got="SKIP"
    fi
    if [[ "$_op_fpr_got" != "$_op_fpr_want" ]]; then
      [[ "$_op_fpr_got" == "SKIP" ]] ||
        note_fail "op: 1Password key fingerprint MISMATCH (got ${_op_fpr_got:-<none>}, want $_op_fpr_want) — refusing to import; verify at developer.1password.com/docs/cli/get-started"
      rm -f "$_op_key"
      _op_key=""
    fi
    # The rpmdb is read-only on an atomic host ("can't create transaction lock on
    # /usr/share/rpm/.rpm.lock" — measured), so `rpm --import` cannot run there. The
    # VERIFIED key file goes to /etc/pki/rpm-gpg instead and the repo points at it;
    # rpm-ostree imports a repo's gpgkey itself when it layers from it.
    local _op_gpgkey="https://downloads.1password.com/linux/keys/1password.asc"
    if ((IS_ATOMIC)); then
      _op_gpgkey="file:///etc/pki/rpm-gpg/RPM-GPG-KEY-1password"
      [[ -n "$_op_key" ]] && { priv install -D -m 0644 "$_op_key" /etc/pki/rpm-gpg/RPM-GPG-KEY-1password >/dev/null || { rm -f "$_op_key"; _op_key=""; }; }
    elif [[ -n "$_op_key" ]] && ! priv rpm --import "$_op_key" >/dev/null; then
      rm -f "$_op_key"; _op_key=""
    fi
    if [[ -n "$_op_key" ]]; then
      rm -f "$_op_key"
      priv sh -c "cat >/etc/yum.repos.d/1password.repo" <<REPO || true
[1password]
name=1Password Stable Channel
baseurl=https://downloads.1password.com/linux/rpm/stable/\$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=$_op_gpgkey
REPO
      if ((IS_ATOMIC)); then
        if priv rpm-ostree install --idempotent 1password-cli >/dev/null; then
          ATOMIC_STAGED=$((ATOMIC_STAGED + 1))
        else
          note_fail "op: layer failed; see developer.1password.com/docs/cli/get-started"
        fi
      else
        priv dnf -y install 1password-cli >/dev/null ||
          note_fail "op: install failed; see developer.1password.com/docs/cli/get-started"
      fi
    else
      rm -f "$_op_key"
      note_fail "op: signing key not imported — skipping the repo (an unverifiable repo breaks every later dnf transaction); see developer.1password.com/docs/cli/get-started"
    fi
  fi
  # Warm the INVOKING USER's dnf keyring (no sudo — that is the entire point; see the
  # two-keyrings note above). Deliberately OUTSIDE the `command -v op` guard: the boxes that
  # need this most are the ones where op installed fine and only root ever got the key, so
  # gating it on a missing op would skip exactly the machines that are already broken.
  # Idempotent and cheap once the cache is warm, so it is safe on every run.
  if [[ -f /etc/yum.repos.d/1password.repo ]] && command -v dnf >/dev/null; then
    dnf -y makecache --repo=1password </dev/null >/dev/null 2>&1 ||
      note_fail "could not warm the user dnf cache for the 1Password repo — if \`up\` or \`maint-run\` ever appear to hang, run: dnf -y --refresh makecache --repo=1password"
  fi

  # ── WSL: install /etc/wsl.conf (systemd + default user + interop) ───────────
  if ((IS_WSL)); then
    blib_say "installing /etc/wsl.conf (systemd + default user)"
    local user
    user="$(id -un)"
    # BACK UP FIRST. This was the one destructive write in the whole system with no backup:
    # a hand-tuned /etc/wsl.conf (custom mount options, a different default user, networking
    # tweaks) was silently overwritten. Everything else — ~/.zshrc, every symlink target —
    # goes to <file>.pre-dotfiles.<epoch> via blib_link; match that convention here.
    local wsl_write=1
    if [[ -f /etc/wsl.conf ]] && ! cmp -s <(sed "s/__WSL_USER__/$user/" "$DOTFILES/wsl/wsl.conf") /etc/wsl.conf; then
      local wsl_bak
      wsl_bak="/etc/wsl.conf.pre-dotfiles.$(date +%s)"
      if priv cp -p /etc/wsl.conf "$wsl_bak"; then
        blib_ok "backed up the existing /etc/wsl.conf → $wsl_bak"
      else
        note_fail "could not back up /etc/wsl.conf — leaving it untouched rather than overwriting it"
        wsl_write=0
      fi
    fi
    if ((wsl_write)); then
      sed "s/__WSL_USER__/$user/" "$DOTFILES/wsl/wsl.conf" | priv tee /etc/wsl.conf >/dev/null
      blib_ok "wsl.conf written — run 'wsl.exe --shutdown' from Windows, then reopen, to apply"
    fi
  fi

  if ((IS_AMZN)); then _amzn_report "${pkgs[@]}"; fi

  if ((DO_FLATPAK)) && ! ((IS_WSL || IS_AMZN)); then
    blib_say "Flathub"
    # Under priv, like dnf above (dotfiles-Arch#199). Without --user this is a SYSTEM
    # remote, which flatpak authorizes through polkit — and a headless/SSH box has no
    # polkit agent to prompt, so as the plain user it fails with "EnsureRepo not allowed
    # for user". The old `2>&1 || true` hid that completely: the box simply had no
    # Flathub. Running it as root sidesteps polkit; a miss is now recorded, not swallowed.
    priv flatpak remote-add --if-not-exists flathub \
      https://flathub.org/repo/flathub.flatpakrepo >/dev/null ||
      note_fail "Flathub remote — could not be added; retry: ${BLIB_SU:+$BLIB_SU }flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo"
  fi
}

# ── the atomic edition's declaration ──────────────────────────────────────────
# blib_link_os_layer has just linked os/fedora.capabilities — the dnf one. On an atomic
# host the install and upgrade verbs stage and a reboot applies, which is a different
# declaration (os/fedora.atomic.capabilities); relink it here, the way dotfiles-openSUSE
# selects its Leap declaration. A declaration is data and cannot probe; this hook can.
# shellcheck disable=SC2329
bootstrap_wire_pre_loader() {
  if ((IS_ATOMIC)); then
    blib_say "atomic edition detected — using the rpm-ostree capability declaration (staged install/upgrade, reboot applies)"
    blib_link "$DOTFILES/os/fedora.atomic.capabilities" "$CONFIG/zsh/os.capabilities"
  elif ((IS_AMZN)) && blib_want zsh; then
    blib_say "Amazon Linux — using its capability declaration (upgrades follow the latest release)"
    blib_link "$DOTFILES/os/fedora.amazon.capabilities" "$CONFIG/zsh/os.capabilities"
  fi
}

# What only this repo knows at the end: on an atomic host the packages are layered, not
# live, and the cargo/go tools that need the layered toolchain were skipped by their
# presence guards. The driver prints the tally; this says what to do next.
# Script scope, so cleanup only ever consumes a dir THIS invocation's mktemp made: a
# --links-only or --dry-run run never calls _boot_tmp_setup but still reaches
# bootstrap_closing, and must not act on a _BOOT_TMP inherited from the environment.
_BOOT_TMP=""
export -n _BOOT_TMP 2>/dev/null || true

# _boot_tmp_cleanup — drop the on-disk build scratch (see "cargo builds go to DISK") and
# hand the caller's TMPDIR back. Called from bootstrap_closing AND from provisioning's EXIT
# trap, so an aborted run (a hard exit, or set -e) does not strand a multi-GB run dir that
# no later run would ever remove. The path guard keeps this rm from aiming anywhere else.
_boot_tmp_cleanup() {
  if [[ "${_BOOT_TMP:-}" == */dotfiles-bootstrap/run.* ]]; then
    rm -rf -- "$_BOOT_TMP"
    if [[ -n "${_BOOT_TMPDIR_WAS_SET:-}" ]]; then
      export TMPDIR="$_BOOT_TMPDIR_ORIG"
    else
      unset TMPDIR
    fi
    _BOOT_TMP="" # once only: the EXIT trap calls this again after bootstrap_closing
  fi
  return 0
}

# shellcheck disable=SC2329
bootstrap_closing() {
  _boot_tmp_cleanup
  if ((ATOMIC_STAGED)); then
    blib_warn "$ATOMIC_STAGED package(s) layered into the next deployment — reboot to apply (${BLIB_SU:+$BLIB_SU }systemctl reboot), then re-run ./bootstrap.sh once so the cargo/go tools build against the layered toolchain"
  fi
  return 0
}

blib_main "$@"
