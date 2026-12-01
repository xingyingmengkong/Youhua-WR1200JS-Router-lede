#!/bin/bash
# =============================================================================
#  verify-config.sh  —  `make defconfig` 之后跑，检查目标设备与关键包是否真的生效
#  用法：bash verify-config.sh [openwrt/.config]
#  设备没选中 -> 直接失败；其余缺失项 -> 警告（Kconfig 丢包是常态，不会中断编译）
# =============================================================================
set -uo pipefail

CONFIG="${1:-openwrt/.config}"
DEVICE_SYM="CONFIG_TARGET_ramips_mt7621_DEVICE_youhua_wr1200js"

fail=0
warn=0

if [ ! -f "$CONFIG" ]; then
	echo "::error::$CONFIG 不存在" >&2
	exit 1
fi

echo "==================== 配置校验 ===================="

# 1. 目标设备
if grep -qx "${DEVICE_SYM}=y" "$CONFIG"; then
	echo "[ OK ] 目标设备：YouHua WR1200JS"
else
	echo "::error::目标设备未选中（${DEVICE_SYM}），编译出来的不会是 WR1200JS 固件" >&2
	echo "       请检查 .config 里 TARGET 相关的三行是否被覆盖" >&2
	fail=1
fi

# 2. 关键软件包
REQUIRED_PKGS=(
	luci luci-compat luci-theme-argon
	dnsmasq-full wpad-mbedtls
	kmod-tcp-bbr kmod-sched kmod-sched-cake kmod-ifb sqm-scripts luci-app-sqm
	irqbalance luci-app-irqbalance luci-app-sysctl
	kmod-nft-fullcone
	https-dns-proxy luci-app-https-dns-proxy
	adblock-fast luci-app-adblock-fast
	banip luci-app-banip
	kmod-wireguard wireguard-tools luci-proto-wireguard
	miniupnpd-nftables luci-app-upnp
	kmod-usb-storage block-mount
	luci-app-commands luci-app-filetransfer
)
missing=()
for p in "${REQUIRED_PKGS[@]}"; do
	grep -qx "CONFIG_PACKAGE_${p}=y" "$CONFIG" || missing+=("$p")
done

echo "[ 包 ] 期望 $((${#REQUIRED_PKGS[@]} - ${#missing[@]}))/${#REQUIRED_PKGS[@]} 项生效"
if [ ${#missing[@]} -gt 0 ]; then
	warn=1
	echo "::warning::以下包未生效（名字在当前源码里可能已改名/删除）："
	printf '       - %s\n' "${missing[@]}"
fi

# 3. 互斥项自检
chk_absent() { # 某包应当没有被选中
	grep -qx "CONFIG_PACKAGE_$1=y" "$CONFIG" && {
		echo "::warning::$1 不应启用（与当前方案冲突）"
		warn=1
	}
}
grep -qx 'CONFIG_PACKAGE_dnsmasq=y' "$CONFIG" && {
	echo "::warning::dnsmasq 与 dnsmasq-full 同时选中会冲突"
	warn=1
}
grep -qx 'CONFIG_PACKAGE_wpad-basic-mbedtls=y' "$CONFIG" && {
	echo "::warning::wpad-basic-mbedtls 与 wpad-mbedtls 同时选中会冲突"
	warn=1
}

WIFI_DESC='mt76 开源'
if grep -qx 'CONFIG_PACKAGE_kmod-mt7603e=y' "$CONFIG"; then
	WIFI_DESC='MTK 闭源 (mt_wifi)'
	echo "[ WiFi ] MTK 闭源驱动 (mt_wifi)"
	chk_absent kmod-mt7603
	chk_absent kmod-mt76x2
else
	echo "[ WiFi ] 开源 mt76"
fi

# 4. 输出摘要到 Job Summary
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
	{
		echo '### 构建配置校验'
		echo ''
		echo "| 项目 | 结果 |"
		echo "| --- | --- |"
		echo "| 目标设备 WR1200JS | $([ $fail -eq 0 ] && echo ✅ || echo ❌) |"
		echo "| 关键软件包 | $(( ${#REQUIRED_PKGS[@]} - ${#missing[@]} ))/${#REQUIRED_PKGS[@]} |"
		echo "| WiFi 驱动 | ${WIFI_DESC} |"
		if [ ${#missing[@]} -gt 0 ]; then
			echo ''
			echo '未生效：`'"${missing[*]}"'`'
		fi
	} >>"$GITHUB_STEP_SUMMARY"
fi

echo "================================================="
[ "$fail" -eq 0 ] || exit 1
exit 0
