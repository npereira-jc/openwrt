# TP-Link Archer BE800 — 6.12 WiFi enablement (work in progress)

Branch `wifi-6.12`, based on `be800v1-2` (`f22ca3e`, kernel **6.12.71**, the
validated/booting tree). Captures the changes needed to get the `ath12k` radios
*enumerating* on the stable 6.12 kernel, plus build notes.

> Status: **boot + ethernet + 10G SFP + LuCI all work; radios enumerate but WiFi is
> NOT yet operational** — the firmware↔driver WMI handshake fails (see Known Issues).

## What this branch changes

1. **CMA enabled** — `target/linux/qualcommbe/config-6.12`
   `ath12k` needs a ~28 MB *contiguous* DMA block per radio (×3 QCN9274). The base
   target has `# CONFIG_CMA is not set`, so those allocations fail
   (`qmi dma allocation failed (29360128 B)`). Enabled `CONFIG_CMA` + `CONFIG_DMA_CMA`
   with `CONFIG_CMA_SIZE_MBYTES=256`.

2. **ath12k firmware + board data** — `files/lib/firmware/ath12k/QCN9274/hw2.0/`
   (top-level `files/` overlay, force-added since `/files` is gitignored)
   - `firmware-2.bin` — TP-Link's signed WiFi firmware. **Source:** PR
     [openwrt/firmware_qca-wireless#107](https://github.com/openwrt/firmware_qca-wireless/pull/107)
     @ `c7b7a979`, file `firmware-tplink_archer-be800.qcn9274`. (The build's pinned
     `qca-wireless` predates this, so `ipq-wifi-firmware-tplink_archer-be800` builds empty.)
   - `board-2.bin` — **repacked.** PR #107's `board-tplink_archer-be800.qcn9274` is
     keyed only by `variant=TPLink_Archer_BE800_1/_2/_4`, but this tree's DTS +
     `300-wifi-ath12k-board_id-from-device-tree.patch` look up by numeric
     `qcom,board_id` (wifi1=1, wifi2=4, wifi3=2). Repacked with **board-id aliases**
     added (see `board-2-repack.json`) using `ath12k-bdencoder`:
     ```
     ath12k-bdencoder -c board-2-repack.json -o board-2.bin
     ```
     (extract the per-variant `.bin`s from PR #107's board file first with `-e`.)

## Build

```
# from OpenWrt tree on this branch:
make defconfig   # with: TARGET qualcommbe/ipq95xx, DEVICE tplink_archer-be800-sfp,
                 #       PACKAGE_luci=y
make -j$(nproc)
# image: bin/targets/qualcommbe/ipq95xx/...-sfp-ubifs-web-ui-factory.bin
```
The `files/` firmware is baked into the image automatically.

## Known issues / open work

- **WiFi WMI handshake fails (the blocker).** Firmware loads, board data loads, all
  3 radios (2.4/5/6 GHz) enumerate, but `ath12k` (from `mac80211` backports **6.18.7**,
  not the kernel) cannot parse the firmware's WMI service-ready event:
  `HTC Service WMI MAC1 connect failed` / `WMI CONTROL status: -71` /
  `Invalid module id 2` / `failed to parse tlv -22`. Suspected firmware↔backports
  ath12k mismatch. **Next:** try bumping `mac80211` `PKG_VERSION` past 6.18.7, or a
  targeted ath12k WMI patch. Note: `ath12k` is a *backports package*, so the **kernel
  version is irrelevant** to this — no kernel jump needed/helps.
- **SFP module present AT BOOT hangs boot** (both 6.12 and 6.18). Workaround: power on
  with SFP **unplugged**, insert SFP after OpenWrt is up (hotplug brings up the 10G WAN).
  Real fix needs serial to locate the probe-time stall (phylink/PCS/SFP-i2c).
- **6.18 testing kernel does not boot** on this board at all — IPQ95xx driver rebase
  regression. Stay on 6.12.
