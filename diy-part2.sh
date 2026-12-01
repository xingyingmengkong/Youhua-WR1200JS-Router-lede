#!/bin/bash
# =============================================================================
#  diy-part2.sh  —  在 feeds install 之后、`make defconfig` 之前执行
#  工作目录 = openwrt/ ，作用：在种子 .config 上做最后的开关微调
#
#  可用的环境变量（由 workflow 注入）：
#    WIFI_DRIVER     mt76（默认，开源）| mtk-closed（MTK 闭源，实验性）
#    EXTRA_PACKAGES  逗号分隔的附加包，前缀 ! 表示排除
# =============================================================================
set -euo pipefail

CONFIG=.config
WIFI_DRIVER="${WIFI_DRIVER:-mt76}"
EXTRA_PACKAGES="${EXTRA_PACKAGES:-}"

[ -f "$CONFIG" ] || { echo "!! 找不到 $CONFIG" >&2; exit 1; }

# 幂等地写入一个 CONFIG 符号（替换已有行，避免重复项）
set_cfg() {
	local sym="$1" val="$2"
	sed -i -e "/^${sym}=/d" -e "/^# ${sym} is not set$/d" "$CONFIG"
	if [ "$val" = "n" ]; then
		printf '# %s is not set\n' "$sym" >>"$CONFIG"
	else
		printf '%s=%s\n' "$sym" "$val" >>"$CONFIG"
	fi
}

# -----------------------------------------------------------------------------
# 1. WiFi 驱动二选一
#    开源 mt76（默认）：稳定、支持 802.11k/v/r、mesh、WPA3，MT7621 上性能已经够用
#    MTK 闭源（mt_wifi）：吞吐/弱信号表现通常更好，但只有 AP 模式、闭源、无 mesh
#    两者都占用同一块 PCIe 网卡，必须互斥
# -----------------------------------------------------------------------------
case "$WIFI_DRIVER" in
mtk-closed)
	echo '>>> WiFi 驱动：MTK 闭源 (mt_wifi, mt7603e + mt76x2e)  [实验性]'
	set_cfg CONFIG_PACKAGE_kmod-mt7603 n
	set_cfg CONFIG_PACKAGE_kmod-mt76x2 n
	set_cfg CONFIG_PACKAGE_kmod-mt7603e y
	set_cfg CONFIG_PACKAGE_kmod-mt76x2e y
	set_cfg CONFIG_PACKAGE_mt_wifi y
	set_cfg CONFIG_MTK_CHIP_MT7603E_MT7612E y
	set_cfg CONFIG_PACKAGE_luci-app-mtwifi y

	# 设备定义里写死了开源驱动，闭源方案要把它们从 DEVICE_PACKAGES 里摘掉，
	# 否则镜像会同时塞进两套驱动、抢同一张网卡。
	if [ -f target/linux/ramips/image/mt7621.mk ]; then
		sed -i '/^define Device\/youhua_wr1200js$/,/^endef$/ s/kmod-mt7603 kmod-mt76x2 //' \
			target/linux/ramips/image/mt7621.mk
		echo '--- youhua 设备包（已摘除开源 WiFi 驱动）---'
		sed -n '/^define Device\/youhua_wr1200js$/,/^endef$/p' target/linux/ramips/image/mt7621.mk
	fi
	;;
*)
	echo '>>> WiFi 驱动：开源 mt76 (mt7603 + mt76x2)'
	set_cfg CONFIG_PACKAGE_kmod-mt7603e n
	set_cfg CONFIG_PACKAGE_kmod-mt76x2e n
	set_cfg CONFIG_PACKAGE_mt_wifi n
	set_cfg CONFIG_PACKAGE_luci-app-mtwifi n
	;;
esac

# -----------------------------------------------------------------------------
# 2. EXTRA_PACKAGES：临时加包，不用改仓库
#    例：extra_packages = adguardhome,luci-app-openclash,!banip
# -----------------------------------------------------------------------------
if [ -n "${EXTRA_PACKAGES// /}" ]; then
	echo ">>> 附加软件包：$EXTRA_PACKAGES"
	while IFS= read -r pkg; do
		pkg="$(printf '%s' "$pkg" | tr -d '[:space:]')"
		[ -z "$pkg" ] && continue
		case "$pkg" in
		\!*) set_cfg "CONFIG_PACKAGE_${pkg#!}" n ;;
		*) set_cfg "CONFIG_PACKAGE_${pkg}" y ;;
		esac
	done < <(printf '%s' "$EXTRA_PACKAGES" | tr ',' '\n')
fi

# -----------------------------------------------------------------------------
# 3. 给所有已选中的 LuCI 应用自动补上简体中文语言包
#    包名规则：luci-app-foo  ->  luci-i18n-foo-zh-cn
#    （不存在的包会被 Kconfig 丢掉，不会报错）
# -----------------------------------------------------------------------------
if [ -d feeds/luci/applications ]; then
	added=0
	for appdir in feeds/luci/applications/luci-app-*; do
		[ -d "$appdir" ] || continue
		app="$(basename "$appdir")"
		grep -q "^CONFIG_PACKAGE_${app}=y" "$CONFIG" || continue
		i18n="luci-i18n-${app#luci-app-}-zh-cn"
		grep -q "^CONFIG_PACKAGE_${i18n}=" "$CONFIG" && continue
		printf 'CONFIG_PACKAGE_%s=y\n' "$i18n" >>"$CONFIG"
		added=$((added + 1))
	done
	echo ">>> 自动补入中文语言包：$added 个"
fi

# -----------------------------------------------------------------------------
# 4. 收尾：国内宽带基本都是 PPPoE 拨号，确保拨号模块在位
# -----------------------------------------------------------------------------
set_cfg CONFIG_PACKAGE_ppp-mod-pppoe y

echo '>>> diy-part2.sh 完成，.config 行数：' "$(wc -l <"$CONFIG")"
