#!/usr/bin/env bash

RELOAD_SERVICES_ON_MERGE=true

function list_available_versions() {
  echo 7.7
}

function populate_sysext_root() {
  local sysextroot="$1"
  local arch="$2"
  local version="$3"

  if [[ "$version" != 7.7 || "$arch" != x86-64 ]]; then
    echo "This experimental recipe builds Incus 7.7 for x86-64 only." >&2
    return 1
  fi

  local package_version=1:7.7-debian13-202612010029
  local setup
  setup=$(cat <<'EOF'
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends ca-certificates curl gpg
curl -fsSL https://pkgs.zabbly.com/key.asc -o /tmp/zabbly.asc
gpg --batch --show-keys --with-colons /tmp/zabbly.asc |
  grep -q '^fpr:::::::::4EFC590696CB15B87C73A3AD82CC8797C838DCFD:$'
install -m 0644 /tmp/zabbly.asc /usr/share/keyrings/zabbly.asc
echo 'deb [signed-by=/usr/share/keyrings/zabbly.asc] https://pkgs.zabbly.com/incus/stable trixie main' \
  > /etc/apt/sources.list.d/zabbly.list
apt-get update -qq
apt-get install -y --no-install-recommends \
  "incus=$PACKAGE_VERSION" "incus-base=$PACKAGE_VERSION" "incus-client=$PACKAGE_VERSION"
apt-get clean
EOF
)

  CMD="PACKAGE_VERSION=$package_version
$setup" "${scriptroot}/tools/oci-rootfs.sh" debian:trixie-slim "$PWD/debian"

  cat > debian/opt/incus/bin/incus-bundled-qemu <<'EOF'
#!/bin/sh
export LD_LIBRARY_PATH=/opt/incus/lib/
exec /opt/incus/bin/qemu-system-x86_64 "$@"
EOF
  chmod 0755 debian/opt/incus/bin/incus-bundled-qemu

  CHROOT='/usr /lib /lib64 /bin /sbin /opt' \
    "${scriptroot}/tools/flatwrap.sh" "$PWD/debian" incus \
    /usr/bin/incus \
    /opt/incus/lib/systemd/incusd:/usr/bin/incusd \
    /opt/incus/bin/incus-bundled-qemu:/usr/bin/incus-bundled-qemu \
    /usr/lib/sysusers.d/incus-base.conf
  cp -a incus/usr/. "$sysextroot/usr/"
}
