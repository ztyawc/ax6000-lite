#!/usr/bin/env bash
set -Eeuo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
source "$repo/sources.env"
: "${RUNNER_TEMP:?use GitHub Actions}"
base="$RUNNER_TEMP/ax6000"
tree="$base/lede"
dist="$repo/dist"
target=mediatek/filogic
jobs=4
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export FORCE_UNSAFE_CONFIGURE=1

die() { echo "::error::$*" >&2; exit 1; }
space() { df -BG --output=avail "$RUNNER_TEMP" | tail -1 | tr -dc '0-9'; }

host() {
    [[ "$GITHUB_ACTIONS" == true && "$RUNNER_ENVIRONMENT" == github-hosted ]] || die 'GitHub-hosted ephemeral runner required'
    nproc
    free -h
    df -h "$RUNNER_TEMP"
    if (( $(space) < 42 )); then
        # These preinstalled SDKs belong only to the disposable GitHub-hosted VM.
        sudo rm -rf -- /usr/local/lib/android /usr/share/dotnet /opt/ghc /usr/local/.ghcup /opt/hostedtoolcache/CodeQL
    fi
    sudo apt-get -o Acquire::Retries=3 update
    sudo apt-get -o Acquire::Retries=3 -y --no-install-recommends install \
        autoconf automake autopoint binutils bison build-essential bzip2 ccache clang cmake \
        cpio curl device-tree-compiler file flex gawk gcc-multilib g++-multilib gettext git \
        gperf help2man intltool libelf-dev libglib2.0-dev libgmp-dev libltdl-dev libmpc-dev \
        libmpfr-dev libncurses-dev libreadline-dev libssl-dev libtool libtool-bin liblzma-dev \
        libnsl-dev ninja-build patch pkgconf python3 python3-dev python3-pyelftools \
        python3-setuptools quilt rsync squashfs-tools subversion swig texinfo unzip wget \
        xxd xz-utils zip zlib1g-dev zstd genisoimage libfuse-dev python3-venv libxml-parser-perl \
        antlr3 asciidoc scons uglifyjs xmlto
    df -h "$RUNNER_TEMP"
    (( $(space) >= 22 )) || die 'Not enough free build space'
}

pin() {
    local project=$1 commit=$2 dest=$3
    git init -q "$dest"
    git -C "$dest" remote add origin "https://github.com/$project.git"
    for pause in 0 3 12; do
        sleep "$pause"
        if git -C "$dest" -c protocol.version=2 fetch -q --depth=1 --no-tags origin "$commit"; then
            git -C "$dest" checkout -q --detach FETCH_HEAD
            [[ "$(git -C "$dest" rev-parse HEAD)" == "$commit" ]] || die "Revision mismatch for $project"
            echo "$project $commit"
            return
        fi
    done
    die "Cannot fetch pinned commit for $project"
}

download_verified() {
    local dst=$1 hash=$2 url
    shift 2
    for url in "$@"; do
        if curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 12 \
            --retry 2 --retry-delay 2 --max-time 100 "$url" -o "$dst" &&
            echo "$hash  $dst" | sha256sum -c -; then
            return 0
        fi
    done
    die "Cannot verify $(basename "$dst")"
}

fetch() {
    mkdir -p "$base"
    cd "$base"
    pin coolsnowwolf/lede "$LEDE_REV" "$tree"
    pin coolsnowwolf/packages "$PACKAGES_REV" "$base/packages"
    pin coolsnowwolf/luci "$LUCI_REV" "$base/luci"
    pin vernesong/OpenClash "$OPENCLASH_REV" "$base/OpenClash"
    pin jerrykuku/luci-theme-argon "$ARGON_REV" "$base/argon"
    lpath="v${LUCKY_VERSION}/${LUCKY_VERSION}_lucky/lucky_${LUCKY_VERSION}_Linux_arm64.tar.gz"
    download_verified lucky.tar.gz "$LUCKY_TAR_SHA" "https://release.66666.host/$lpath" "https://lucky666.cn/release/$lpath"
    tar -xzf lucky.tar.gz lucky LICENSE
    echo "$LUCKY_EXE_SHA  lucky" | sha256sum -c -
    file lucky | grep -i aarch64
    download_verified panel.zip "$ZASH_SHA" "https://github.com/Zephyruso/zashboard/releases/download/$ZASH_VERSION/dist-no-fonts.zip"
    unzip -q panel.zip -d "$base/panel"
    test -s "$base/panel/dist/index.html"
    cd "$tree"
    printf '%s\n' r8367-cd2addbfd > version
    printf '%s\n' 1796282445 > version.date
    printf 'src-link packages %s/packages\nsrc-link luci %s/luci\n' "$base" "$base" > feeds.conf
    # Argon 3 ships its own settings UI and argon-config translations.
    # Retire both older feed recipes before indexing, even if the old app is disabled.
    mkdir -p "$base/unused-recipes"
    mv "$base/luci/applications/luci-app-argon-config" "$base/unused-recipes/"
    mv "$base/luci/themes/luci-theme-argon" "$base/unused-recipes/"
    # Install the pinned app and theme without the rest of their repositories.
    oc=package/custom/luci-app-openclash
    mkdir -p "$oc" package/custom/luci-theme-argon
    rsync -a "$base/OpenClash/luci-app-openclash/" "$oc/"
    # This pinned app calls po2lmo in Build/Prepare without including luci.mk.
    # Use the same build-host prerequisite as LuCI, even on a serial retry.
    sed -i '/^PKG_NAME:=luci-app-openclash$/a PKG_BUILD_DEPENDS += luci-base/host' "$oc/Makefile"
    grep -Fxq 'PKG_BUILD_DEPENDS += luci-base/host' "$oc/Makefile"
    # Dwarves includes cmake.mk, so it must wait for the host CMake tool as well.
    sed -i '/\/dwarves\/compile += .*\/elfutils\/compile$/s/$/ $(curdir)\/cmake\/compile/' tools/Makefile
    grep -Fq '$(curdir)/dwarves/compile += $(curdir)/elfutils/compile $(curdir)/cmake/compile' tools/Makefile
    rsync -a --exclude='/.git/' --exclude='/.github/' --exclude='/compat/' "$base/argon/" package/custom/luci-theme-argon/
    ui="$oc/root/usr/share/openclash/ui"
    test -d "$ui/zashboard"
    mv "$ui" "$base/upstream-ui"
    mkdir -p "$ui/zashboard"
    cp -a "$base/panel/dist/." "$ui/zashboard/"
    # The configured feeds use the OpenWrt 24.10 release signature.
    echo "$OPENWRT_2410_KEY_SHA  $repo/keys/d310c6f2833e97f7" | sha256sum -c -
    install -Dm644 "$repo/keys/d310c6f2833e97f7" files/etc/opkg/keys/d310c6f2833e97f7
    install -Dm755 "$base/lucky" files/usr/libexec/lucky/lucky
    install -Dm644 "$base/LICENSE" files/usr/share/licenses/lucky/LICENSE
    install -Dm755 "$repo/scripts/lucky.init" files/etc/init.d/lucky
    install -Dm644 "$repo/luci/lucky.json" files/usr/share/luci/menu.d/luci-app-lucky.json
    install -Dm644 "$repo/luci/lucky.ut" files/usr/share/ucode/luci/template/lucky.ut
    install -Dm755 "$repo/scripts/steering.sh" files/usr/libexec/platform/packet-steering.sh
    install -Dm644 "$repo/scripts/wifi.hotplug" files/etc/hotplug.d/net/95-ax6000-wifi-steering
    mkdir -p files/etc/rc.d
    ln -s ../init.d/lucky files/etc/rc.d/S98lucky
    ln -s ../init.d/lucky files/etc/rc.d/K10lucky
}

configure() {
    cd "$tree"
    ./scripts/feeds update -a
    if ! ./scripts/feeds install -a > "$base/feed-install.log" 2>&1; then
        tail -70 "$base/feed-install.log"
        die 'Feed installation failed'
    fi
    cp "$repo/ax6000.config" .config
    make defconfig
    awk '
        /^Source-Makefile: / { app = ($2 ~ /\/luci-app-openclash\/Makefile$/) }
        app && /^Build-Depends: / && /luci-base\/host/ { print "OpenClash " $0; ready = 1 }
        END { exit !ready }
    ' tmp/.packageinfo || die 'OpenClash is missing the LuCI host translation tool dependency'
    # Catch a duplicate translation or dependency on the legacy app before make world.
    awk '
        /^Package: / { active = ($2 == "luci-i18n-argon-config-zh-cn"); count += active }
        active && /^Depends: / {
            print "Argon zh-cn " $0
            if (/luci-theme-argon/ && !/luci-app-argon-config/) valid++
        }
        END { exit !(count == 1 && valid == 1) }
    ' tmp/.packageinfo || die 'Expected one Argon Chinese translation provided by the integrated theme'
    ./scripts/diffconfig.sh > "$base/resolved.diffconfig"
    grep -Fxq 'CONFIG_TARGET_mediatek_filogic_DEVICE_xiaomi_redmi-router-ax6000=y' .config || die 'Missing non-stock device'
    if grep -q '^CONFIG_TARGET_mediatek_filogic_DEVICE_.*-stock=y' .config; then die 'Unexpected stock target'; fi
    sed -n 's/^CONFIG_\(TARGET_.*DEVICE_.*\|PACKAGE_luci-app-.*\)=y$/\1/p' .config
    grep -Fxq 'CONFIG_PACKAGE_dnsmasq_full_nftset=y' .config || die 'Missing dnsmasq nftset'
    for p in $required; do
        grep -Fxq "CONFIG_PACKAGE_$p=y" .config || die "Not selected: $p"
    done
    for p in $excluded; do
        if grep -Fxq "CONFIG_PACKAGE_$p=y" .config; then die "Unexpected dependency: $p"; fi
    done
    grep -q '^LINUX_VERSION-6.18 = .66$' include/kernel-6.18 || die 'Kernel source mismatch'
    echo 'Target and selected packages checked.'
}

download() {
    cd "$tree"
    make download -j8 || make download -j3 V=s
    du -sh dl
    df -h .
}

compile() {
    cd "$tree"
    if ! make -j"$jobs" world; then
        echo '::warning::Retrying failed make serially to capture the first blocking error'
        if ! make -j1 world V=s > "$base/retry.log" 2>&1; then
            grep -Ei 'pkg_hash_check_unresolved|cannot install package|cannot satisfy|collected errors:|fatal error:' "$base/retry.log" | tail -40 || true
            tail -150 "$base/retry.log"
            die 'Compilation failed'
        fi
    fi
    df -h .
}

verify() {
    cd "$tree/bin/targets/$target"
    shopt -s nullglob
    local images=(*-xiaomi_redmi-router-ax6000-squashfs-sysupgrade.bin)
    (( ${#images[@]} == 1 )) || { ls -lh; die 'Target image missing or ambiguous'; }
    local image="${images[0]}"
    local manifests=(*.manifest)
    (( ${#manifests[@]} == 1 )) || { ls -lh; die 'Manifest missing or ambiguous'; }
    local manifest="${manifests[0]}"
    awk '{print $1}' "$manifest" > "$base/package-names"
    for p in $required; do
        grep -Fxq "$p" "$base/package-names" || die "Missing from image: $p"
    done
    for p in $excluded; do
        if grep -Fxq "$p" "$base/package-names"; then die "Unexpected package: $p"; fi
    done
    grep -E '^kernel - 6\.18\.66([~-]|$)' "$manifest" || die 'Unexpected kernel'
    grep -E '^(luci-app-openclash|haproxy|ddns-scripts|kmod-mt7915e) - ' "$manifest"
    "$tree/staging_dir/host/bin/fwtool" -i "$base/meta.json" "$image"
    python3 - "$base/meta.json" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    meta=json.load(f)
devices=meta['supported_devices']
assert 'xiaomi,redmi-router-ax6000' in devices and 'xiaomi,redmi-router-ax6000-stock' not in devices, devices
print('Supported devices',devices)
PY
    root_member=$(tar tf "$image" | grep -E '^sysupgrade-[^/]+/root$')
    kernel_member=$(tar tf "$image" | grep -E '^sysupgrade-[^/]+/kernel$')
    tar -xOf "$image" "$root_member" > "$base/root.sqfs"
    tar -xOf "$image" "$kernel_member" > "$base/kernel.bin"
    unsquashfs -s "$base/root.sqfs"
    unsquashfs -cat "$base/root.sqfs" etc/opkg/keys/d310c6f2833e97f7 | cmp - "$repo/keys/d310c6f2833e97f7"
    unsquashfs -cat "$base/root.sqfs" etc/opkg.conf | grep -E '^option[[:space:]]+check_signature([[:space:]]|$)'
    unsquashfs -d "$base/inspect" "$base/root.sqfs" usr/libexec/lucky usr/share/openclash/ui etc/init.d/lucky etc/openclash usr/sbin/haproxy etc/hotplug.d/net/95-ax6000-wifi-steering usr/libexec/platform/packet-steering.sh
    local check="$base/inspect"
    echo "$LUCKY_EXE_SHA  $check/usr/libexec/lucky/lucky" | sha256sum -c -
    test -x "$check/etc/init.d/lucky"
    unsquashfs -cat "$base/root.sqfs" usr/share/luci/menu.d/luci-app-lucky.json | cmp - "$repo/luci/lucky.json"
    unsquashfs -cat "$base/root.sqfs" usr/share/ucode/luci/template/lucky.ut | cmp - "$repo/luci/lucky.ut"
    test -x "$check/usr/sbin/haproxy"
    test -x "$check/usr/libexec/platform/packet-steering.sh"
    test -s "$check/etc/hotplug.d/net/95-ax6000-wifi-steering"
    test -s "$check/usr/share/openclash/ui/zashboard/index.html"
    test ! -d "$check/usr/share/openclash/ui/metacubexd"
    test -s "$check/etc/openclash/GeoSite.dat"
    test -s "$check/etc/openclash/Country.mmdb"
    test ! -e "$check/etc/openclash/core/clash_meta"
    local kb rb
    kb=$(stat -c %s "$base/kernel.bin")
    rb=$(stat -c %s "$base/root.sqfs")
    echo "Kernel bytes $kb, rootfs bytes $rb" | tee -a "$GITHUB_STEP_SUMMARY"
    (( kb + rb < 100 * 1024 * 1024 )) || die 'Image exceeds conservative size limit'
    mkdir -p "$dist"
    cp "$image" "$manifest" "$base/meta.json" "$base/resolved.diffconfig" "$repo/sources.env" "$dist/"
    cp "$tree/.config" "$dist/resolved.config"
    for f in config.buildinfo feeds.buildinfo version.buildinfo; do
        if [[ -f "$f" ]]; then cp "$f" "$dist/"; fi
    done
    cd "$dist"
    sha256sum ./* > SHA256SUMS
    cat SHA256SUMS
}

required='luci-app-openclash luci-app-ddns ddns-scripts ddns-scripts-cloudflare haproxy kmod-mt7915e kmod-mt7986-firmware mt7986-wo-firmware wpad-openssl kmod-tun kmod-inet-diag kmod-nft-tproxy firewall4 dnsmasq-full ppp-mod-pppoe odhcp6c ruby-yaml luci-theme-argon luci-i18n-argon-config-zh-cn luci-app-package-manager'
excluded='luci-app-argon-config sing-box luci-app-ssr-plus luci-app-passwall mosdns frpc ddnsto softethervpn5-libs v2ray-geoip v2ray-geosite geoview uugamebooster kmod-oaf zerotier mwan3 dawn ttyd'
case "${1:-}" in
    host|fetch|configure|download|compile|verify) "$1" ;;
    *) die 'Unknown build phase' ;;
esac
