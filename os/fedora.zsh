# dotfiles-Fedora/os/fedora.zsh
# ──────────────────────────────────────────────────────────────────────────────
# The Fedora OS-native shell layer. Symlinked to ~/.config/zsh/80-os.zsh and loaded
# AFTER Core (tools/aliases/functions). Fedora-specific only.
# Works on Fedora Workstation (Wayland/X11) AND WSL.
#
# NOTE: clipboard logic no longer lives here — it moved to Core's cross-OS
# `clip`/`clip-paste` scripts, which zsh, tmux, and nvim all share. This layer
# just keeps the pbcopy/pbpaste muscle-memory names pointed at them.
# ──────────────────────────────────────────────────────────────────────────────
[[ $- == *i* ]] || return 0

# ── PATH: user-local bins first (Core's `clip` scripts + cargo tools land here)
[[ -d "$HOME/.local/bin" && ":$PATH:" != *":$HOME/.local/bin:"* ]] && export PATH="$HOME/.local/bin${PATH:+:$PATH}"
[[ -d "$HOME/.cargo/bin" && ":$PATH:" != *":$HOME/.cargo/bin:"* ]] && export PATH="$HOME/.cargo/bin${PATH:+:$PATH}"
# ~/.atuin/bin: where atuin's own installer puts the binary (bootstrap.sh installs it that
# way — atuin is not reliably packaged on Fedora). The link bootstrap drops in ~/.local/bin
# is what Core's 00-tools.zsh actually detects, since THIS file is fragment 80 and tool
# detection already ran at 00; this entry is the belt-and-braces for a box where the link is
# missing (hand-installed atuin, or a bootstrap that predates it) so at least the command works.
[[ -d "$HOME/.atuin/bin" && ":$PATH:" != *":$HOME/.atuin/bin:"* ]] && export PATH="$HOME/.atuin/bin${PATH:+:$PATH}"

# ── Clipboard: delegate to Core's cross-OS scripts (single implementation) ────
command -v clip       >/dev/null && alias pbcopy='clip'
command -v clip-paste >/dev/null && alias pbpaste='clip-paste'

# ── tool completions / shell hooks: Core's, not this layer's ─────────────────
# The direnv hook and the gh/uv/ty completions are set up by core/zsh/00-tools.zsh
# (band 00, so the completion files exist before compinit) with the compdef re-assert in
# 45-plugins.zsh. Nothing here is OS-specific; a copy at band 80 would re-source into
# every shell the very files Core arranged to autoload from fpath instead.

# ── conveniences ──────────────────────────────────────────────────────────────
# This checkout, wherever it was cloned: the layer is sourced through a symlink into the repo.
_fedora_repo="${${(%):-%N}:A:h:h}"
if [[ -d "$_fedora_repo/os" && -f "$_fedora_repo/bootstrap.sh" ]]; then
  alias dotsync="cd ${(q)_fedora_repo}"
else
  alias dotsync='cd "$HOME/dotfiles-Fedora"'   # fallback: the documented clone path
fi
unset _fedora_repo
command -v op >/dev/null 2>&1 && alias opsignin='eval "$(op signin)"'
alias localip='ip -brief -4 addr show scope global'     # iface + LAN IP(s)

# ── WSL-only niceties (interop reach-arounds into Windows) ───────────────────
# The predicate is Core's: _core_is_wsl (core/zsh/00-tools.zsh, band 00, lazily memoised
# — dotfiles-core#449). This layer used to re-derive it; the reusable lint workflow now
# fails any OS layer that grows its own back.
if _core_is_wsl; then
  alias open='explorer.exe'                 # `open .` opens the dir in Explorer
  command -v wslview >/dev/null && alias xdg-open='wslview'
  # jump to your Windows user home: set WINHOME in 99-local.zsh, e.g.
  #   export WINHOME="/mnt/c/Users/<you>"
  [[ -n "${WINHOME:-}" ]] && alias cdwin='cd "$WINHOME"'
fi

# ── Fedora ships fd as `fd` (not fdfind) — 00-tools.zsh already resolved this. ───

# ── dnf quality-of-life (dnf5 default since F41; commands are identical) ──────
# `dnfi` IS EDITION-AWARE. On the atomic edition (Silverblue, Kinoite, any bootc host)
# `dnf install` resolves the whole transaction and then refuses ("configured to be
# read-only" — measured, dotgibson/dotfiles-core NON-MUTABLE-HOST-PROPOSAL.md); the install
# verb there is rpm-ostree, which LAYERS into the next deployment and is live after a
# reboot. Which edition this is was decided once, by bootstrap.sh, and is written in the
# declaration it linked: os/fedora.atomic.capabilities declares PROVISIONER=atomic, the
# dnf one declares no PROVISIONER at all. Band 02 read that file before this fragment, so
# ask it (Core's accessor) rather than re-probe /run/ostree-booted here — the declaration
# is the one place the answer lives. The guard on the function is for a shell whose Core
# predates the accessor; it falls through to the dnf alias, which is what it had before.
# The other aliases stay as they are: search / provides / history are read-only and answer
# on both editions, and the upgrade verb is Core's `up`, which dispatches through the same
# declaration's PKG_UPGRADE (`rpm-ostree upgrade` there — staged, reboot to apply).
if (( $+functions[_core_cap] )) && [[ "$(_core_cap PROVISIONER)" == atomic ]]; then
  alias dnfi='sudo rpm-ostree install --idempotent'   # layers into the next deployment
else
  alias dnfi='sudo dnf install'
fi
alias dnfs='dnf search'
if (( $+functions[_core_cap] )) && [[ "$(_core_cap PKG_UPGRADE)" == *--releasever=latest* ]]; then
  alias dnfu='sudo dnf upgrade --refresh --releasever=latest'   # Amazon Linux: a plain upgrade finds nothing
else
  alias dnfu='sudo dnf upgrade --refresh'
fi
alias dnfr='sudo dnf remove'
alias dnfh='dnf history'              # transaction history — undo-able installs
alias dnfwhat='dnf provides'         # which package owns a file/command
dnf-undo() { sudo dnf history undo last; }

# ── Flatpak helpers (mostly inert on WSL without WSLg; harmless) ─────────────
alias fpi='flatpak install flathub'
alias fpu='flatpak update'
alias fps='flatpak search'
alias fpl='flatpak list --app'

# ── SELinux helpers ───────────────────────────────────────────────────────────
# NOTE: WSL kernels usually run with SELinux DISABLED, so these are inert there.
# They matter once you also run this repo on bare-metal / VM Fedora (enforcing).
alias se-status='sestatus 2>/dev/null || echo "SELinux not active (expected on WSL)"'
alias se-denials='sudo ausearch -m AVC,USER_AVC -ts recent 2>/dev/null | tail -40'
se-restore() { sudo restorecon -Rv "${1:?usage: se-restore <path>}"; }
alias se-why='sudo journalctl -t setroubleshoot --since "10 min ago" 2>/dev/null'

# ── atuin daemon: the opt-in Core ships OFF (dotfiles-core#335) ───────────────
# Core's atuin/config.toml is vendored identically to eight repos, so the per-machine flip
# is atuin's own env override, set HERE — never by editing that file. The daemon owns the
# SQLite writes so shells stop contending for the DB lock.
#
# Which launcher we point it at depends on whether this box HAS one. Bootstrap installs a
# systemd user unit, but WSL only has a user manager when /etc/wsl.conf sets systemd=true
# (and the distro has been restarted since) — so probe rather than assume, because a daemon
# enabled with nothing to start it is the one state worth avoiding.
#
#   systemd present → the unit owns the lifecycle; enable the daemon and let it connect.
#   no systemd      → hand the lifecycle to atuin itself (autostart), the same path Alpine
#                     and macOS take. NOT compatible with systemd_socket, which we do not use.
#
# Either way Core's guard (00-tools.zsh) probes the socket once before the first prompt and
# forces the daemon off for that shell if nothing is listening — so a broken launcher costs
# the lock relief, never a working shell. `core-doctor` reports the degraded state.
if [[ -n ${HAVE_ATUIN:-} ]]; then
  export ATUIN_DAEMON__ENABLED=true
  [[ -d /run/systemd/system ]] || export ATUIN_DAEMON__AUTOSTART=true
fi

# ── auto-start/attach tmux for interactive terminals ─────────────────────────
# Skip inside an existing tmux, VS Code's integrated terminal, non-TTYs, and when
# DOTFILES_NO_AUTOTMUX is set — the fleet's one opt-out name (MacBook, openSUSE and Gentoo
# read it too). Any harness that drives an interactive zsh and must not land in tmux exports
# it: dotfiles-core's README hero render sources this layer from inside vhs, and without the
# knob it attached here and typed its whole tour into a fresh `main` session
# (dotgibson/dotfiles-core#877). Core's gen-hero-tape.sh refuses to render on a layer that
# does not honour it.
if command -v tmux >/dev/null 2>&1 \
   && [[ -z "$TMUX" && -z "${DOTFILES_NO_AUTOTMUX:-}" && -t 1 && "$TERM_PROGRAM" != "vscode" ]]; then
  # The desktop terminal (core/linux-desktop/i3/term) names its own session, so it does not
  # mirror an ssh login. Core sets detach-on-destroy off globally; turn it back on for this
  # session, or closing it drops you into another one instead of ending the login.
  _fedora_tmux_s="${DOTFILES_TMUX_SESSION:-main}"
  tmux attach -t "$_fedora_tmux_s" \; set-option -t "$_fedora_tmux_s" detach-on-destroy on 2>/dev/null \
    || tmux new-session -s "$_fedora_tmux_s" \; set-option -t "$_fedora_tmux_s" detach-on-destroy on
  unset _fedora_tmux_s
fi
