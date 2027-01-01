<!-- Back to top link -->
<a id="readme-top"></a>

<!-- Project Shields -->
<div align="center"><nobr>

[![dotgibson][dotgibson-shield]][dotgibson-url]<!--
-->[![CI][ci-shield]][ci-url]<!--
-->![Last Commit][lastcommit-shield]<!--
-->[![Contributors][contributors-shield]][contributors-url]<!--
-->[![Forks][forks-shield]][forks-url]<!--
-->[![Stargazers][stars-shield]][stars-url]<!--
-->[![Issues][issues-shield]][issues-url]<!--
-->[![MIT License][license-shield]][license-url]

</nobr></div>

> [!NOTE]
> **Community-maintained.** This repo still gets every Core release, and its CI still
> runs, but new tools and features land first on the three fully maintained OS repos:
> [dotfiles-MacBook](https://github.com/dotgibson/dotfiles-MacBook),
> [dotfiles-Windows](https://github.com/dotgibson/dotfiles-Windows) and
> [dotfiles-Debian](https://github.com/dotgibson/dotfiles-Debian). Issues and pull
> requests are welcome; fixes here are best-effort.

<!-- PROJECT LOGO -->
<br />
<div align="center">
  <a href="https://github.com/dotgibson/">
    <img src="https://raw.githubusercontent.com/dotgibson/.github/main/profile/logo.png" alt="Logo" width="80" height="80">
  </a>

  <h3 align="center">🎩 dotfiles-Fedora</h3>

  <p align="center">
    The Fedora OS-native layer — and the template every other Linux repo is stamped from.
    <br />
    <a href="https://dotgibson.g3rt.com/docs"><strong>Explore the docs »</strong></a>
    <br />
    <br />
    <a href="https://dotgibson.g3rt.com/playground/">View Demo</a>
    &middot;
    <a href="https://github.com/dotgibson/dotfiles-Fedora/issues/new?labels=bug">Report Bug</a>
    &middot;
    <a href="https://github.com/dotgibson/dotfiles-Fedora/issues/new?labels=enhancement">Request Feature</a>
  </p>
</div>

<!-- TABLE OF CONTENTS -->
<details>
  <summary>Table of Contents</summary>
  <ol>
    <li>
      <a href="#about-the-project">About The Project</a>
      <ul>
        <li><a href="#languages">Languages</a></li>
        <li><a href="#tools">Tools</a></li>
      </ul>
    </li>
    <li><a href="#getting-started">Getting Started</a></li>
    <li><a href="#whats-in-this-layer">What's In This Layer</a></li>
    <li><a href="#contributing">Contributing</a></li>
    <li><a href="#license">License</a></li>
    <li><a href="#contact">Contact</a></li>
  </ol>
</details>

<!-- ABOUT THE PROJECT -->
## About The Project

[![dotfiles-Fedora — terminal demo][product-screenshot]](https://dotgibson.g3rt.com)

**`dotfiles-Fedora` is the OS-native layer for Fedora** — one node in a
cross-platform dotfiles system. The shared **Core** (zsh, tmux, Neovim, git,
starship, mise) is authored once in
[`dotfiles-core`](https://github.com/dotgibson/dotfiles-core) and vendored under
`core/` via `git subtree`, so a clone is self-contained. This repo adds only what
is genuinely Fedora: `dnf` + RPM Fusion, Flathub, the Wayland clipboard shim, and
SELinux helpers.

It is also the **template** the other Linux repos are stamped from — swap the
package manager and clipboard backend, keep the structure. The full docs live on
the [documentation site][docs].

The system is three layers, each building on the one below:

| Layer         | Lives in                                                                                              | Owns                                                  |
| ------------- | ----------------------------------------------------------------------------------------------------- | ----------------------------------------------------- |
| **Core**      | [`dotfiles-core`](https://github.com/dotgibson/dotfiles-core) → vendored into every OS repo's `core/` | zsh, tmux, nvim, git, starship — identical everywhere |
| **OS-native** | **this repo** + `dotfiles-{MacBook,Windows,Arch,Debian,openSUSE,Alpine,Gentoo}`                       | package manager, clipboard, paths                     |
| **Role**      | `dotfiles-Offense`, `dotfiles-Defense`                                                                | offensive / defensive tooling                         |

### Languages

No new languages — this layer is shell and package config over
[Core's language stack](https://github.com/dotgibson/dotfiles-core#languages).

### Tools

- [![Fedora][fedora-shield]][fedora-url]
- [![DNF][dnf-shield]][dnf-url]
- [![RPM Fusion][rpmfusion-shield]][rpmfusion-url]
- [![Flatpak][flatpak-shield]][flatpak-url]
- [![Wayland][wayland-shield]][wayland-url]

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- GETTING STARTED -->
## Getting Started

### Prerequisites

A Fedora box (Workstation, Server, or a WSL image) and **Git**. Everything else —
zsh, tmux, nvim, starship, and the modern-CLI stack — is provisioned by
`bootstrap.sh`.

**The atomic edition** — Silverblue, Kinoite, or any `bootc` host — is the same
bootstrap as a variant: it detects `/run/ostree-booted` and *layers* the same package
list with `rpm-ostree` instead of installing it live. Nothing layered is on `PATH` until
you reboot, so a fresh atomic box takes **two runs**: `./bootstrap.sh`, reboot when it
tells you to, then `./bootstrap.sh` once more so the cargo/go tools build against the
layered toolchain. That second run is the measured cost of the edition — a full second
deployment plus the from-source builds on top of it.

### Installation

```bash
git clone https://github.com/dotgibson/dotfiles-Fedora ~/dotfiles-Fedora
cd ~/dotfiles-Fedora
./bootstrap.sh
exec zsh
```

`core/` is a vendored copy and is **already present** in a clone — there is no
submodule step. `bootstrap.sh` is idempotent: it provisions `dnf` packages and
symlinks Core + the Fedora layer into place.

Not sure what it will do to a machine that already has dotfiles? Preview it — this
changes nothing:

```bash
./bootstrap.sh --dry-run
```

| Flag                | Effect                                                             |
| ------------------- | ------------------------------------------------------------------ |
| `--dry-run`         | Print the full plan (packages *and* symlinks); mutate nothing      |
| `--links-only`      | Re-link only — no `dnf`, no downloads                              |
| `--home-only`       | Everything in your home folder, no admin rights (Bazzite)          |
| `--no-flatpak`      | Skip Flathub (WSL, headless/server boxes)                          |
| `--desktop`         | Also install the i3 desktop, reached over RDP                      |
| `--only` / `--skip` | Restrict wiring to module groups: `zsh nvim tmux git prompt tools` |
| `--strict`          | Exit non-zero if any best-effort step failed                       |
| `--force-os`        | Allow another Fedora-*like* distro (Nobara, EL 8)                  |

**On Bazzite**, or any Fedora or Enterprise Linux box where you have no admin rights, run
`./bootstrap.sh --home-only`. It downloads the tools into `~/.local`, checks each one's
SHA-256, and never asks for a password. Open a new terminal afterwards. Later runs remember
the choice.

**Enterprise Linux 9 and 10** (RHEL, Rocky, AlmaLinux, Oracle Linux, CentOS Stream) work
with no flag. There the bootstrap enables EPEL and CRB instead of RPM Fusion, and gets what
they lack from the sources in `install/el-tools.tsv`. Neovim comes from upstream's own
release, checksum-verified, because EPEL's is too old. `--desktop` is Fedora-only, and an
image-mode (bootc) RHEL gets `--links-only`.

**Amazon Linux 2023** works with no flag too. Its own repositories have about half the tools;
the rest are downloaded into `~/.local/bin`, each checked against a pinned SHA-256. At the end
the bootstrap names the few it could not get. Amazon locks a machine to the package snapshot it
was installed from, so there `up` asks for the latest one. `--desktop` is not offered.

It needs root only to install packages, and resolves that once — running as root
(a container, a WSL first boot) works with no `sudo` installed at all. Existing files
are always backed up to `<file>.pre-dotfiles.<epoch>` before being replaced.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- WHAT'S IN THIS LAYER -->
## What's In This Layer

Only what changes with the OS. The heavy lifting — the shell modules, editor, and
prompt — comes from vendored Core; this repo owns the Fedora specifics:

- `bootstrap.sh` — `dnf` provision (`rpm-ostree` layering on the atomic edition) +
  Core/OS symlink wiring (idempotent)
- `install/packages.txt` — the `dnf` package list (modern CLI stack), verified against
  every supported Fedora release by the `packages` workflow
- `install/el-tools.tsv` — where an Enterprise Linux box gets each tool its repos lack
- `os/fedora.zsh` — clipboard + package-manager aliases → `~/.config/zsh/80-os.zsh`
- `os/fedora.capabilities` / `os/fedora.atomic.capabilities` — the dnf and rpm-ostree
  declarations Core's `up`, update nudge and maint runner dispatch through; `bootstrap.sh`
  links whichever matches the box, and `test/check-flavors.sh` gates the delta between them
- `os/fedora.amazon.capabilities` — the same for Amazon Linux, where upgrades must name the
  latest release
- `os/fedora.conf` / `os/fedora.gitconfig` — the tmux + git OS overlays
- `wsl/wsl.conf` — the WSL boot config (systemd, default user, interop)
- `aliases.md` — the Fedora alias cheat sheet (dotfiles-core's
  [`aliases.md`](https://github.com/dotgibson/dotfiles-core/blob/main/aliases.md) covers the universal ones)
- `test/` — the repo's own suite (`make suite`): the flavour-pair test and the package
  resolver, run on every PR by the `test` workflow
- `core/` — vendored from `dotfiles-core` (read-only here; edit upstream)

The things that actually bite on Fedora — dnf5, RPM Fusion, the Wayland clipboard
shim, and SELinux (`se-restore` / `se-denials` / `se-why`) — are written up on
the hub, alongside the per-distro **[porting matrix][porting]**:

> **[→ dotfiles-Fedora on the documentation hub][repo-docs]**

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- CONTRIBUTING -->
## Contributing

This is an **OS-native layer**, so the contribution rule is a boundary rule:

1. **Never hand-edit `core/`.** It is a vendored copy of `dotfiles-core` and is
   overwritten on the next sync. Fix shared config **upstream** in
   `dotfiles-core`, run `make audit` there, then `make sync` fans it out here.
2. **Keep changes genuinely Fedora.** If it would be identical on every distro,
   it belongs in Core; if it changes with the operator, it belongs in a role repo.
3. **Green the lint gate.** This repo's CI runs shellcheck + `bash -n` / `zsh -n`
   on the repo-owned shell (the vendored `core/` is excluded — it is gated
   upstream).

```bash
make          # list every target
make lint     # the gate: shellcheck + bash -n + zsh -n, exactly as CI runs it
make check    # lint + a hermetic --links-only run in a throwaway HOME
make hooks    # install the pre-commit hooks (shellcheck, markdownlint, gitleaks)
```

Full details in [`CONTRIBUTING.md`](CONTRIBUTING.md); the trust decisions
`bootstrap.sh` makes when it reaches outside `dnf` are documented in
[`SECURITY.md`](SECURITY.md).

Structural changes to the OS-native layout start here and propagate per the
[porting matrix][porting]. Bugs and ideas: open an
[issue](https://github.com/dotgibson/dotfiles-Fedora/issues).

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- LICENSE -->
## License

Distributed under the MIT License. See [`LICENSE`](LICENSE) for more information.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- CONTACT -->
## Contact

Garrett Allen - [@gerrrrt](https://x.com/gerrrrt) - [LinkedIn](https://linkedin.com/in/garrettallen2)

Project Link: [dotgibson](https://github.com/dotgibson/)

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- Markdown Links & Images -->
[product-screenshot]: assets/demo.gif
[repo-docs]: https://dotgibson.g3rt.com/docs/repos/dotfiles-Fedora
[porting]: https://dotgibson.g3rt.com/docs/reference/porting-matrix
[dotgibson-shield]: https://img.shields.io/github/v/release/dotgibson/dotfiles-core?style=plastic&label=dotgibson&labelColor=181717&logo=data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAIAAAD8GO2jAAAF1klEQVR4nLSWbUxT7RnHr9PT09MXSltaoC9QXkqR16Iwhb0Iw8VYYE7jPri5aBaZzpmFZbpolpn4QeMyM%2BM%2B7MVt0Q9LNJIlxCzqxGWS6aKAig51vBQKIi3QltpCS0%2Fbc879pD1N3%2Bnz4fG5Pl2977v%2F331d131f5%2BZrddWQZAgAgy9uCRlefICzT6GeIsP%2FXF15kahmu9JglGmLRQoRQdIQWgu77BuWGe%2Fo%2BOqym8odApaWomTT1%2Bl2HqirahaTuJ9kQMggkgYhDRGfRiQDZBi9fuf52%2BD7l1b3ZhRcmq%2FMnBHmibuO7fvWoTalVoDjQRwL8RGgEOtzB0MbtBDnkRjGR0AgTK%2BQfNukr1LKXlhXKZpJSxTKGoFSq9vf16tQ8%2FiEh094Vu0L449mLGMup20DRWuFYVCiFm%2BvU36nTbOlMB%2BnCDxIOBzhvv6nFpc3TS0dUKDRHzh1Jk9O8wlPYN326Oa%2FJobnN8shAOxqKjrdXa8WSnGKWPewR%2FuHLG5P8oKUFJHi%2FH19F6UKEQ%2BnbJap27%2B%2BtWR15VAHgLkV%2F%2F0xW6OuQCfNE4PgmyX6f0xZKYbJDuj43lmtoYqHU%2FaZdwNXr4eoUG51zqgw%2B%2FCtrbm0UCeRynBhqVj2YC4RNC%2FuqStbKkydAODzeO7%2B6QYTpnOIYgB729R729RY9DAGafb0wDOHLwAA5vKK1mJNFoCpsxeLLn%2Fy91uU359719%2FfVXL%2BSM35IzU9rcXciCcQujz0imOfbGhOB0jkGo2hFQBW7Quzr0Zzq6vyBT%2FuKY%2BHErfBmQWLK1Lhr6l1OkleCqC0poPb%2FuTwv3OrA8DPDhgkokgLmLX77o86kqcGJmaj5xjr1JWlAAr1Js75MDEGAAI%2B1mvWX%2F1JY29XmYDPS5ZoNsrM24si1xSh3%2FRbGBYlz%2F73g41ztqliqYv1onyVHgDocMjjXASAKycavlqnZBHa2ajcasjv%2B8MbAPhRV9nI5MezB41crIPPHWOW9Gtl9XhDDCMCokIqSwGQ4shvyucFhEQCnqlSdm9k%2BdKt6XM%2FqO7aof7t8YbIIW5SHdpVIhUTAOAP0L8bmM3MHgJwByidQCgnhSmAqOEYnQ8AgRBr%2FuUzKsgggIs3pyVCfkeTCgAmFtaNOgm39C%2F3511r2W8JYvIAJbIaAwQ3vKAEoVgRaTQIBYKxqxgMs6euvdUXiQDgeHd5rV7K1fb2kC2rOgaYghQBMJ5grI3HUGuuhQiNIOWq8sy%2FLTgCKplgT0ZtCyprWw7%2FvKCyNr6yQqYg8cim59a9KQDnwv84R1%2F99UwAzsMya4vxeOYLN7YePGG%2BcAPjxXS%2BoavknFfOlRTAh8nHKNqLa1v2ZwK6dxQZtHk5ahu3%2FcYmLsoh%2B%2FsUgN%2BztDQzEvkYFBurGnan%2FS1%2B1P98L1FbxLIPzh193X%2FtwbmjiGUBYHd5nVFRCABPlxdtfh%2B3LHGKxof%2Bqo90C6yj58yi9Tm1kWjr94ZXsGhTuDuynAx2z0245yY4X06Kf9HWFd0N%2BuPbsUR64%2B3a57Erig2qIoOIlJSUNE69GWTZRFufXvRNL%2Fo2ywyJE1fMP6xWqHBEP5yfvP7%2FbAAAsFufG01mkVCqkGvLyrbNTD2mw9kfDckmE0oudx9rUZfhiF5Zd%2F%2F00QDF0NkBTJhanB3e0riHJIRKhXarqWfdu%2Bx0WnOot1ftuNR90lhQzEO0L7B2YvCm3b%2BWNI%2ByffSLq757%2BPcquYaIvBtgdcXycuzO9MzTFdccd9IwDNMVlDaXbzPXtxsVhQRDEQzl8i6d%2Buf12Y%2BONDVMo6vOfHWJxHLz3l811u8WAEZABCNAAHSI8n8k2HABKRJjLJ8JECxFMAE%2BHXhiGb7yn35vcCNDKVsEcSuv%2BEpn%2B7Etla0CwAQIOBLBhrkt85kAnwm8mX95e%2FTOa9vUZiIxQI43r0Kura9uN5SYNMoyuVDGZ2nK73C65iy28Rezo44152bSKYAvz3ifVA1lDn0WAAD%2F%2F%2FWvXexgMwqgAAAAAElFTkSuQmCC
[dotgibson-url]: https://github.com/dotgibson/dotfiles-core/releases/latest
[ci-shield]: https://img.shields.io/github/check-runs/dotgibson/dotfiles-Fedora/main?style=plastic&logo=githubactions&logoColor=white&label=CI
[ci-url]: https://github.com/dotgibson/dotfiles-Fedora/actions/workflows/lint.yml
[lastcommit-shield]: https://img.shields.io/github/last-commit/dotgibson/dotfiles-Fedora?branch=main&style=plastic&logo=git&logoColor=white
[contributors-shield]: https://img.shields.io/github/contributors/dotgibson/dotfiles-Fedora.svg?style=plastic&logo=github
[contributors-url]: https://github.com/dotgibson/dotfiles-Fedora/graphs/contributors
[forks-shield]: https://img.shields.io/github/forks/dotgibson/dotfiles-Fedora.svg?style=plastic&logo=github
[forks-url]: https://github.com/dotgibson/dotfiles-Fedora/network/members
[stars-shield]: https://img.shields.io/github/stars/dotgibson/dotfiles-Fedora.svg?style=plastic&logo=github
[stars-url]: https://github.com/dotgibson/dotfiles-Fedora/stargazers
[issues-shield]: https://img.shields.io/github/issues/dotgibson/dotfiles-Fedora?style=plastic&logo=github
[issues-url]: https://github.com/dotgibson/dotfiles-Fedora/issues
[license-shield]: https://img.shields.io/github/license/dotgibson/dotfiles-Fedora.svg?style=plastic
[license-url]: https://github.com/dotgibson/dotfiles-Fedora/blob/main/LICENSE
[docs]: https://dotgibson.g3rt.com/docs
[fedora-shield]: https://img.shields.io/badge/Fedora-51A2DA?style=plastic&logo=fedora&logoColor=white
[fedora-url]: https://fedoraproject.org
[dnf-shield]: https://img.shields.io/github/v/release/rpm-software-management/dnf5?style=plastic&logo=gnometerminal&logoColor=24283B&label=DNF&labelColor=BB9AF7&color=3D59A1
[dnf-url]: https://github.com/rpm-software-management/dnf5
[rpmfusion-shield]: https://img.shields.io/badge/RPM_Fusion-425265?style=plastic
[rpmfusion-url]: https://rpmfusion.org
[flatpak-shield]: https://img.shields.io/github/v/release/flatpak/flatpak?style=plastic&logo=flatpak&logoColor=white&label=Flatpak&labelColor=4A90D9&color=3D59A1
[flatpak-url]: https://github.com/flatpak/flatpak
[wayland-shield]: https://img.shields.io/badge/Wayland-FFBC00?style=plastic&logo=wayland&logoColor=black
[wayland-url]: https://wayland.freedesktop.org
