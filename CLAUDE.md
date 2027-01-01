# CLAUDE.md — dotfiles-Fedora

Project memory for Claude Code, auto-loaded every session. The rules every dotgibson
repo shares (the system and its layers, `core/` being read-only, the `make` vocabulary,
no tooling attribution, commit conventions) are vendored from Core and pulled in here:

@core/CLAUDE.fleet.md

This file says only what is true of this repo. For the Core rules that are not fleet-wide
(the load order, the manifest contract) see dotfiles-core's
[`README.md`](https://github.com/dotgibson/dotfiles-core/blob/main/README.md) and
[`CONTRIBUTING.md`](https://github.com/dotgibson/dotfiles-core/blob/main/CONTRIBUTING.md).

## What this repo is

`dotfiles-Fedora` is the **OS-native layer for Fedora** in a **twelve-repo dotfiles system** built on a three-layer
model (Core → OS-native → Role). Fedora is the **template** the other Linux repos are stamped from: OS-native structure changes start here, then propagate per `core/PORTING-MATRIX.md`. `dnf` + RPM Fusion.

## The rule that bites

`core/` is vendored Core and read-only here: fix it upstream (see the fleet rules above).

What belongs **here** is only the OS-native layer: the `dnf` package list, clipboard + paths, and the bootstrap.

## Where things are

- `os/fedora.zsh` — clipboard + package-manager aliases for Fedora
- `os/fedora.conf`, `os/fedora.gitconfig` — tmux + git OS overlays
- `install/packages.txt` — Fedora package names
- `install/el-tools.tsv` — the Enterprise Linux tier (RHEL/Rocky/Alma/Oracle/CentOS Stream
  9 and 10): how each tool missing from AppStream + CRB + EPEL is installed. dnf 4 there
  rejects `--skip-unavailable`, so installs go through `dnf_install_available`
- `os/fedora.capabilities`, `os/fedora.atomic.capabilities` — the dnf and the rpm-ostree
  (Silverblue / Kinoite / bootc) declarations; `bootstrap.sh` links the one that matches the
  box, and `test/check-flavors.sh` gates the delta between them
- `os/fedora.amazon.capabilities` — Amazon Linux 2023: the dnf declaration plus
  `--releasever=latest`, because Amazon locks a box to one snapshot. Its tier (`IS_AMZN`) takes
  from dnf what is there, then Core's pinned home-folder list (`_amzn_tools`); `test/amazon/` +
  `.github/workflows/amazon.yml` do a real install
- `bootstrap.sh` — provisions (dnf, or `rpm-ostree` layering on an atomic host) and
  symlinks Core + OS files into place
- `test/` — the repo's own suite (`make suite`): the flavour-pair test + the package resolver
- `core/` — vendored Core (read-only here; edit upstream in dotfiles-core)
