#!/bin/bash
# =============================================================================
#  diy-part1.sh  —  在 `./scripts/feeds update` 之前执行（工作目录 = openwrt/）
# =============================================================================
set -euo pipefail

# Lean 默认 feeds（无需改动）：
#   packages   coolsnowwolf/packages
#   luci       coolsnowwolf/luci  (openwrt-25.12 分支)
#   routing    coolsnowwolf/routing
#   telephony  coolsnowwolf/telephony
#   helloworld fw876/helloworld   -> ssr-plus / xray / v2ray …
#   video      coolsnowwolf/video
#
# 需要额外的第三方 feed 时，取消下面注释自行追加（会拉长构建时间、加大编译失败概率）：
# sed -i '$a src-git passwall https://github.com/xiaorouji/openwrt-passwall.git' feeds.conf.default
# sed -i '$a src-git passwall2 https://github.com/xiaorouji/openwrt-passwall2.git' feeds.conf.default
# sed -i '$a src-git openclash https://github.com/vernesong/OpenClash.git' feeds.conf.default
#
# 只想要 Lean 自带源、把用不到的 video 源去掉，可再快一点点：
# sed -i '/^src-git video/d' feeds.conf.default

echo '--- feeds.conf.default (有效行) ---'
grep -vE '^[[:space:]]*(#|$)' feeds.conf.default || true
