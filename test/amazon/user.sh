#!/usr/bin/env bash
# test/amazon/user.sh — the ordinary-user half of test/amazon/system.sh.
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." || exit 1
rc=0
ok() { printf '  ok   %s\n' "$*"; }
bad() {
  printf '  FAIL %s\n' "$*" >&2
  rc=1
}
section() { printf '\n== %s\n' "$*"; }
export DOTFILES_NO_AUTOTMUX=1 TERM=xterm-256color

section "before"
grep -E '^(ID|ID_LIKE|VERSION_ID|PRETTY_NAME)=' /etc/os-release

section "bootstrap"
./bootstrap.sh --strict || bad "bootstrap exited $?"
section "bootstrap again changes nothing"
if ./bootstrap.sh --strict >/tmp/second.log 2>&1; then ok "second run"; else bad "second run: $(tail -n 30 /tmp/second.log)"; fi
if grep -E '\(cargo|go install\)|pinned download|linked:|relinking' /tmp/second.log | grep -v 'os\.capabilities'; then bad "the second run did something again"; fi
if compgen -G '/etc/yum.repos.d/*rpmfusion*' >/dev/null; then bad "RPM Fusion was added"; fi
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"

section "tools"
for t in zsh tmux eza bat fd rg zoxide fzf delta btop tldr yazi dust duf procs sd glow gum xh yq ouch \
  ast-grep tree-sitter hyperfine watchexec git-absorb uv nvim lazygit jj viddy jnv mise carapace \
  sesh doggo gron shfmt gping starship atuin direnv jq htop git gcc make cargo go op; do
  command -v "$t" >/dev/null || { bad "missing: $t"; continue; }
  # Every download has to start on this glibc (2.34). Two tools spell the flag their own way.
  case "$t" in tmux) v=(-V) ;; go) v=(version) ;; *) v=(--version) ;; esac
  "$t" "${v[@]}" >/tmp/v 2>&1 </dev/null
  st=$?
  # Judge by the exit status: 126 and up is "could not run"; a tool that merely lacks the flag
  # exits low.
  if ((st >= 126)) || { ((st)) && grep -q 'GLIBC_' /tmp/v; }; then bad "$t does not start ($st): $(head -n 2 /tmp/v)"; fi
done
if nvim --headless +'if !has("nvim-0.12") | cquit | endif' +qa >/tmp/nvim.log 2>&1; then
  ok "Neovim is 0.12 or newer"
else
  bad "Neovim: $(tail -n 5 /tmp/nvim.log)"
fi
echo "tree-sitter: $(tree-sitter --version), fzf: $(fzf --version)"

section "the shell"
if [[ "$(awk -F: '$1 == "tester" { print $7 }' /etc/passwd)" == */zsh ]]; then ok "zsh is the login shell"; else bad "zsh is not the login shell"; fi
complaint="$(zsh -lic true </dev/null 2>&1 >/dev/null)"
if [[ -z "$complaint" ]]; then ok "zsh starts without a complaint"; else bad "zsh says: $complaint"; fi
doctor="$(zsh -lic core-doctor </dev/null 2>&1)"
tail -n 40 <<<"$doctor"
# The first line is the legend, which has the mark in it.
if grep -v "expected but missing" <<<"$doctor" | grep "✗"; then bad "core-doctor reports a missing tool"; fi
if [[ "$(readlink ~/.config/zsh/os.capabilities)" == */os/fedora.amazon.capabilities ]]; then ok "Amazon's declaration is linked"; else bad "wrong declaration"; fi
if out="$(zsh -ic 'up -n' </dev/null 2>&1)"; then ok "up -n: $(tail -n 1 <<<"$out")"; else bad "up -n: $(tail -n 20 <<<"$out")"; fi
if zsh -ic 'alias dnfu' </dev/null 2>/dev/null | grep -q -- '--releasever=latest'; then ok "so does dnfu"; else bad "dnfu finds no updates here"; fi
if tmux new-session -d -s t && tmux kill-server; then ok "tmux starts with the configuration"; else bad "tmux"; fi
exit "$rc"
