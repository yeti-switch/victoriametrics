#!/bin/bash
# Repackage official VictoriaMetrics / VictoriaLogs binaries as debs.
# Usage: build.sh <victoria-metrics|victoria-logs> <upstream version> [revision]
# Output goes to dist/
set -euo pipefail

PRODUCT=${1:?usage: build.sh <product> <version> [revision]}
VERSION=${2:?usage: build.sh <product> <version> [revision]}
DEB_VERSION="${VERSION}-${3:-1}"
case "$PRODUCT" in
    victoria-metrics) REPO=VictoriaMetrics ;;
    victoria-logs)    REPO=VictoriaLogs ;;
    *) echo "unknown product: $PRODUCT" >&2; exit 1 ;;
esac
SRC=$(cd "$(dirname "$0")" && pwd)
URL="https://github.com/VictoriaMetrics/${REPO}/releases/download/v${VERSION}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$SRC/dist"

fetch() { # <archive prefix>
    local name="$1-linux-amd64-v${VERSION}"
    mkdir "$WORK/$1"
    cd "$WORK/$1"
    curl -fsSL --retry 3 -O "$URL/$name.tar.gz" -O "$URL/${name}_checksums.txt"
    grep -F "  $name.tar.gz" "${name}_checksums.txt" | sha256sum -c -
    tar -xzf "$name.tar.gz" --no-same-owner
}

package() { # <package> <service> <binary>...
    local pkg=$1 service=$2 root="$WORK/root-$1" bin script
    shift 2
    install -d "$root/DEBIAN"
    for bin in "$@"; do
        install -D -m 0755 "$WORK/$pkg/$bin-prod" "$root/usr/bin/$bin"
    done
    install -D -m 0644 "$SRC/debian/$service.service" "$root/usr/lib/systemd/system/$service.service"
    install -D -m 0644 "$SRC/debian/$service.default" "$root/etc/default/$service"
    echo "/etc/default/$service" > "$root/DEBIAN/conffiles"
    sed "s/@VERSION@/$DEB_VERSION/" "$SRC/debian/$pkg.control.in" > "$root/DEBIAN/control"
    for script in postinst prerm postrm; do
        sed "s/@SERVICE@/$service/g" "$SRC/debian/$script.in" > "$root/DEBIAN/$script"
        chmod 0755 "$root/DEBIAN/$script"
    done
    dpkg-deb --build --root-owner-group "$root" "$SRC/dist/${pkg}_${DEB_VERSION}_amd64.deb"
}

case "$PRODUCT" in
    victoria-metrics)
        fetch victoria-metrics
        fetch vmutils
        package victoria-metrics victoria-metrics victoria-metrics
        package vmutils vmalert vmagent vmalert vmalert-tool vmauth vmbackup vmrestore vmctl
        ;;
    victoria-logs)
        fetch victoria-logs
        package victoria-logs victoria-logs victoria-logs
        ;;
esac
