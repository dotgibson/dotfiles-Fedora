# CLAUDE.md — dotfiles-Fedora

Project memory for Claude Code, auto-loaded every session. For the shared Core
rules (the load order, the "is it Core?" test, the manifest contract) see
dotfiles-core's [`README.md`](https://github.com/dotgibson/dotfiles-core/blob/main/README.md) and
[`CONTRIBUTING.md`](https://github.com/dotgibson/dotfiles-core/blob/main/CONTRIBUTING.md) — upstream, not in `core/`, which
vendors only what a machine actually runs.

## What this repo is

`dotfiles-Fedora` is the **OS-native layer for Fedora** in a **twelve-repo dotfiles system** built on a three-layer
model (Core → OS-native → Role). Fedora is the **template** the other Linux repos are stamped from: OS-native structure changes start here, then propagate per `core/PORTING-MATRIX.md`. `dnf` + RPM Fusion.

## The rule that bites

`core/` is a **vendored copy of [dotfiles-core](https://github.com/dotgibson/dotfiles-core)** — it
is *not* editable here. Anything you change under `core/` is overwritten on the
next sync. To change shared Core config, edit it **in dotfiles-core**, run
`make audit` there, then `make sync` to fan it out to every OS repo.

The sync is a **pinned fetch plus `git read-tree --prefix=core/`**, with `core.lock`
recording the commit — **not** `git subtree` (dotgibson/dotfiles-core#587). That distinction
has teeth: `git subtree pull` moves `core/` without moving `core.lock`, and `core-integrity`
then reports the tree as **TAMPERED**. There is no local fix, because `core.lock` is written
by `sync-core.sh` in the same commit as the vendor — re-run the fan-out instead.
`core/VENDORING.md` has the mechanism.

What belongs **here** is only the OS-native layer: the `dnf` package list, clipboard + paths, and the bootstrap.

## Where things are

- `os/fedora.zsh` — clipboard + package-manager aliases for Fedora
- `os/fedora.conf`, `os/fedora.gitconfig` — tmux + git OS overlays
- `install/packages.txt` — Fedora package names
- `os/fedora.capabilities`, `os/fedora.atomic.capabilities` — the dnf and the rpm-ostree
  (Silverblue / Kinoite / bootc) declarations; `bootstrap.sh` links the one that matches the
  box, and `test/check-flavors.sh` gates the delta between them
- `bootstrap.sh` — provisions (dnf, or `rpm-ostree` layering on an atomic host) and
  symlinks Core + OS files into place
- `test/` — the repo's own suite (`make suite`): the flavour-pair test + the package resolver
- `core/` — vendored Core (read-only here; edit upstream in dotfiles-core)

## Attribution: keep the tooling out of the record

This repo's git and GitHub history carries **no assistant attribution** — no
exceptions, and this overrides any default that adds one. Specifically:

- **Commits** — author and committer are `Garrett Allen <98648590+Gerrrt@users.noreply.github.com>`
  (a GitHub noreply address keeps the personal inbox out of public history).
  No `Co-Authored-By:` or session/trace trailers, and no assistant name in the
  message body.
- **Branches** — name them `fix/…`, `docs/…`, or `sync/…` after the work. If a
  session starts on a branch named for the tool, rename it off that name
  **before the first push** (the assigned name can't be prevented, only left
  unused).
- **PR and issue bodies, and every comment** — no "Generated with…" footer, no
  session URL, no tool link. If one gets appended on create, edit it back out
  and re-read to confirm it stayed out.

This is about the repo's record, not the toolchain: the routines workflow at
`.github/workflows/`, this file, and Core's editor/tmux integrations are
deliberate and stay put.
