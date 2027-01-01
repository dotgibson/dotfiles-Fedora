# Fedora Aliases Cheat Sheet

OS-specific aliases from `os/fedora.zsh`. See dotfiles-core's [`aliases.md`](https://github.com/dotgibson/dotfiles-core/blob/main/aliases.md) for the universal alias
reference (modern CLI, git, safety nets) that applies on every machine.

## Package Management (dnf)

| Alias      | Expands to                                                                                                                                      |
| ---------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| `dnfi`     | `sudo dnf install` — on the atomic edition (Silverblue / Kinoite / bootc) `sudo rpm-ostree install --idempotent`, which layers; reboot to apply |
| `dnfs`     | `dnf search`                                                                                                                                    |
| `dnfu`     | `sudo dnf upgrade --refresh`                                                                                                                    |
| `dnfr`     | `sudo dnf remove`                                                                                                                               |
| `dnfh`     | `dnf history`                                                                                                                                   |
| `dnfwhat`  | `dnf provides` (what package provides a file/command)                                                                                           |
| `dnf-undo` | Undo last dnf transaction (function)                                                                                                            |

`dnfi` reads the capability declaration `bootstrap.sh` linked (`PROVISIONER=atomic` on the
atomic edition) rather than probing the host itself. The other dnf aliases are the dnf
edition's; on an atomic box `up` (Core) upgrades through the same declaration. On Amazon Linux
`dnfu` adds `--releasever=latest`, without which an upgrade there finds nothing.

## Flatpak

| Alias | Expands to                |
| ----- | ------------------------- |
| `fpi` | `flatpak install flathub` |
| `fpu` | `flatpak update`          |
| `fps` | `flatpak search`          |
| `fpl` | `flatpak list --app`      |

## SELinux

| Alias               | Expands to                                         |
| ------------------- | -------------------------------------------------- |
| `se-status`         | `sestatus` (or message when not active)            |
| `se-denials`        | Recent AVC denials via `ausearch`                  |
| `se-why`            | SELinux troubleshoot log via `journalctl`          |
| `se-restore <path>` | `restorecon -Rv` — restore file context (function) |

## Clipboard / WSL2 / Navigation

| Alias      | Expands to                            | Condition            |
| ---------- | ------------------------------------- | -------------------- |
| `pbcopy`   | `clip`                                | clip available       |
| `pbpaste`  | `clip-paste`                          | clip-paste available |
| `dotsync`  | `cd` to this checkout                 | always               |
| `opsignin` | `eval "$(op signin)"`                 | 1Password CLI        |
| `localip`  | `ip -brief -4 addr show scope global` | always               |
| `open`     | `explorer.exe`                        | WSL2                 |
| `xdg-open` | `wslview`                             | WSL2 + wslview       |
| `cdwin`    | `cd "$WINHOME"`                       | WSL2 + WINHOME set   |
