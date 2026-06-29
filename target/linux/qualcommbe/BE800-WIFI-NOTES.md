# TP-Link Archer BE800 — WiFi on mainline OpenWrt

WiFi 7 tri-band (2.4 / 5 / 6 GHz, EHT, WPA3) works on mainline ath12k (6.18.26
backports) on the IPQ9574 + 3× QCN9274 BE800 — but only with all of these
pieces together. Verified: tri-band, WPA3, 6 GHz at full 320 MHz, on the LAN,
zero firmware crashes.

## 1. Firmware: WBE.1.4 (NOT WBE.1.1) — this is the key enabler
`files/lib/firmware/ath12k/QCN9274/hw2.0/firmware-2.bin` is repacked from the
vendor's **WBE.1.4** firmware (`WLAN.WBE.1.4-01734`), pulled from a stock BE800's
`/lib/firmware/IPQ9574/WIFI_FW/qcn9224/` (amss.bin + amss_dualmac.bin + m3.bin),
rebuilt with ath12k-fwencoder:

    ath12k-fwencoder --create --output firmware-2.bin \
        --amss amss.bin --amss_dualmac amss_dualmac.bin --m3 m3.bin \
        --features multi-qrtr-id,mlo

The older WBE.1.1-03321 (openwrt PR #107) crashes (`-108`, fw goes silent) on
routine AP-path WMI commands that mainline ath12k issues differently than QSDK —
vdev set_param (mgmt/beacon tx rate), WMI_VDEV_INSTALL_KEY, scans. ~6 distinct
crashes chased as separate bugs were all the firmware version. WBE.1.4 handles
every one. board-2.bin is unchanged (board_id aliases).

## 2. ath12k patches (package/kernel/mac80211/patches/ath12k/)
- **310** board_id from device tree
- **320** qcn9274 hw2.0 single-MAC (`max_radios=1`) — kills the MAC1 WMI `-71`
- **321** skip unknown dma-ring module — WBE fw advertises modules 2 *and* 3 that
  mainline (`WMI_DIRECT_BUF_MAX=2`) rejects; skip instead of aborting the parse
- **322** skip bss_chan_info survey — fw hangs on WMI_PDEV_BSS_CHAN_INFO_REQUEST
- **323** skip BSS-color collision scan for AP — this fw can't run ath12k scans

## 3. hostapd.uc — 6 GHz 320 MHz fix
`package/network/config/wifi-scripts/files-ucode/.../hostapd.uc`'s
`eht_center_seg0_map` only had the "320-1" centers (31/95/…). UAE 6 GHz enables
only ch33–93, so the only valid 320 MHz block is **center-63** ("320-2"). Changed
`[ 61, 31 ]` → `[ 93, 63 ]` so primary ≤93 maps to center 63. Without it, 6 GHz
320 fails with "(extension) channel is disabled".

## 4. Config notes
- Region AE. WiFi isolates fine on br-lan once the fw is stable (no bridge flap).
- 5 GHz 160 MHz: the only block clear of a neighbour on ch36 is 100–128, which is
  DFS with a **600 s** CAC in UAE (5590–5650 sub-band). ch48/160 is instant but
  shares the 36–64 block.
- 6 GHz 320 MHz: ch69 (center 63), or any primary in ch33–93.
- 2.4 GHz 40 MHz needs `option noscan 1` in congested areas (40 MHz intolerance).

## Performance: DVFS + routing throughput (~700 -> ~1.9 Gbps, software)
- **DVFS** (A73 cores were pinned at 800 MHz): the GLINK-RPM chain in config-6.12
  feeds the CPU regulator, but the **DTS `mp5496_l5` node had to be removed** — it's
  `regulator-always-on` yet the RPM can't enable it (`-ENXIO`), which aborted the whole
  qcom_rpm_smd_regulator driver, so `cpu-supply = ipq9574_s1` never registered and
  cpufreq-dt deferred forever. With l5 dropped, s1 registers and cores scale
  936 MHz -> 2.2 GHz. (l5's only DTS consumers are commented-out vdda-pll lines, so the
  1.8V rail just stays bootloader-on; safe.)
- **Single-core NET_RX wall**: all `edma_rxdesc` IRQs landed on CPU0. `files/usr/bin/
  rx-affinity.sh` (run by `files/etc/hotplug.d/net/30-rx-affinity`) spreads RX +
  TX-completion IRQs across all 4 cores, sets XPS, enables `wan` GSO, bumps NAPI budget.
  Took routing from ~700 -> ~1.3 (1-flow) / ~1.9 (multi-flow) Gbps.
- 2.5 Gbps line-rate needs PPE hardware flow-offload, absent from mainline qcom-ppe.
