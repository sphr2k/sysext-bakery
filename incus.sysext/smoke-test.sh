#!/usr/bin/env bash
set -euo pipefail

extension="$1"
workdir=$(mktemp -d)
trap 'if [[ -f "$workdir/qemu.pid" ]]; then sudo kill "$(sudo cat "$workdir/qemu.pid")" || true; fi' EXIT
cd "$workdir"

flatcar_url=https://stable.release.flatcar-linux.net/amd64-usr/4757.2.4
for image_file in flatcar_production_qemu_uefi.sh flatcar_production_qemu_uefi_image.img.bz2 \
  flatcar_production_qemu_uefi_efi_code.qcow2 flatcar_production_qemu_uefi_efi_vars.qcow2; do
  curl --retry 3 -fsSLo "$image_file" "$flatcar_url/$image_file"
done
bunzip2 flatcar_production_qemu_uefi_image.img.bz2
ssh-keygen -q -t ed25519 -N '' -f flatcar-test-key
jq -n --arg key "$(cat flatcar-test-key.pub)" '{
  ignition: {version: "3.4.0"},
  passwd: {users: [{name: "core", sshAuthorizedKeys: [$key]}]}
}' > ignition.json

sudo bash flatcar_production_qemu_uefi.sh -i ignition.json -M 3072 -- \
  -display none -serial file:console.log -daemonize -pidfile qemu.pid

ssh_args=(-i flatcar-test-key -o BatchMode=yes -o ConnectTimeout=3
  -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=known_hosts)
for attempt in {1..60}; do
  if ssh "${ssh_args[@]}" -p 2222 core@127.0.0.1 true; then
    break
  fi
  if [[ "$attempt" == 60 ]]; then
    tail -100 console.log >&2
    exit 1
  fi
  sleep 2
done

scp "${ssh_args[@]}" -P 2222 "$extension" core@127.0.0.1:incus.raw
ssh "${ssh_args[@]}" -p 2222 core@127.0.0.1 'sudo bash -se' <<'EOF'
trap 'journalctl -u incus.service --no-pager -n 100' ERR
install -D -m 0644 /home/core/incus.raw /var/lib/extensions/incus.raw
systemd-sysext refresh
systemd-sysusers /usr/lib/sysusers.d/incus-base.conf
systemctl daemon-reload
incus-bundled-qemu --version
incus --version | grep -Fx 7.7
systemctl start incus.service
timeout 30 incus admin waitready
incus query /1.0 | jq -e '.environment.server_version == "7.7"'
EOF
