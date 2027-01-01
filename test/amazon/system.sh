#!/bin/bash
# test/amazon/system.sh — give Amazon Linux's small base container an ordinary user with sudo,
# as an EC2 machine has, then run the install as that user. Root, in a throwaway container
# only; .github/workflows/amazon.yml runs it.
set -euo pipefail
[[ -e /.dockerenv && "${CI:-}" == true ]] || { echo "throwaway containers only" >&2; exit 1; }
dnf -y -q install sudo git-core findutils tar gzip util-linux shadow-utils diffutils
useradd -m -s /bin/bash tester
echo 'tester ALL=(ALL:ALL) NOPASSWD: ALL' >/etc/sudoers.d/tester
chmod 0440 /etc/sudoers.d/tester
cp -R /repo /home/tester/dotfiles-Fedora
chown -R tester /home/tester/dotfiles-Fedora
exec su -l tester -c "bash ~/dotfiles-Fedora/test/amazon/user.sh"
