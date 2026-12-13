# Redmi AX6000 Lite

A manual LEDE build for the Redmi Router AX6000 with the **non-stock** UBI layout, board ID `xiaomi,redmi-router-ax6000`. This is an independent build. Never install the image on a unit using the stock partition layout.

## Build

Choose **Actions → AX6000 Lite → Run workflow** on the main branch. The job uses a standard GitHub-hosted Ubuntu runner. Source revisions and download hashes are listed in [sources.env](sources.env). The build seed is [ax6000.config](ax6000.config).

The build pulls [LEDE](https://github.com/coolsnowwolf/lede), [packages](https://github.com/coolsnowwolf/packages), [LuCI](https://github.com/coolsnowwolf/luci), [Argon](https://github.com/jerrykuku/luci-theme-argon) and the [OpenClash app](https://github.com/vernesong/OpenClash) from pinned commits. It checks downloads of [Zashboard](https://github.com/Zephyruso/zashboard) and [Lucky for Linux arm64](https://release.66666.host/v3.8.1/3.8.1_lucky/). Software and assets remain subject to their upstream licenses.

The short-lived workflow artifact contains the sysupgrade image, checksums, resolved configuration, manifest and device metadata. No automatic flashing or release publishing is configured.

## Before use

- The firmware includes the [OpenWrt 24.10 public release key](https://github.com/openwrt/keyring/blob/fbae29d730f81c892f52e0ff00fe867444aeeae6/usign/d310c6f2833e97f7) for signed feed updates. The LEDE kernel differs from the upstream release kernel. Use matching kernel modules from the same build and avoid blanket package upgrades.
- The OpenClash core, subscription, account data, access policies and router credentials are deliberately absent. Supply them privately on the target.
- Lucky is embedded. Its service waits for a nonempty local configuration directory at `/etc/lucky`. Check local startup and access restrictions before enabling any incoming network service.
- **Services → Lucky** reports the running and startup states. The LuCI page reads the HTTP panel address at request time for the local root session. It respects the optional local client restriction in `/etc/lucky-admin.nft` and does not change the firewall or sign in to Lucky.
- DDNS and HAProxy are included without site-specific rules. Configure them privately. No public management or file-sharing route is configured here.
- Successful CI checks do not demonstrate that a router will boot. Verify the actual board and partitions, have a recovery image ready, and validate the image on the target with `sysupgrade -T` before considering an upgrade. Do not force a mismatched image.
