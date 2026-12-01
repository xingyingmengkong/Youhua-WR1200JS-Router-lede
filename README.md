# LEDE for YouHua WR1200JS · GitHub Actions 云编译

给 **友华 WR1200JS**（MT7621A 双核 880MHz / 128MB DDR3 / 16MB SPI-NOR / MT7603E 2.4G + MT7612E 5G / 5×千兆口 / 1×USB2.0）
自动编译 **Lean's LEDE（coolsnowwolf/lede，master，内核 6.18）** 的 GitHub Actions 模板。

> 本仓库只是「编译脚本 + 配置」，固件由 GitHub 的免费 runner 编译，编完在 Actions 页面下载。
> 16MB flash 是硬限制：镜像必须 < 16064KB，所以这里只放「真正提升性能/延迟/隐私」的包，不是无限堆料。

---

## 一、怎么用

1. 把整个目录推到你的 GitHub 仓库（`master` 或 `main` 分支都行）。
2. 打开 **Actions** → 左侧 **Build LEDE (WR1200JS)** → **Run workflow**：
   - `wifi_driver`：`mt76`（默认，开源稳定）或 `mtk-closed`（MTK 闭源，实验性）
   - `extra_packages`：临时加包，逗号分隔，想删某个包就在前面加 `!`
3. 构建约 1.5~2.5 小时（有 ccache 缓存后第二次会快很多），完成后在 **Artifacts** 下载：
   `LEDE-wr1200js-<日期>-<时间>-<驱动>.zip`

触发方式：

| 方式 | 说明 |
| --- | --- |
| 手动 `workflow_dispatch` | 推荐，可选驱动/加包 |
| push 修改 `.config`、`diy-*.sh`、`files/**` | 自动重编 |
| 定时 | 每周五 18:00 UTC（周六 02:00 北京时间）跟一次上游 |
| 打 tag（`git tag v1 && git push --tags`） | 额外自动发布到 GitHub Release |
| Star / watch started / release published | 兼容老模板的触发方式 |

## 二、镜像里有什么

### 性能 / 低延迟
| 组件 | 作用 |
| --- | --- |
| `kmod-tcp-bbr` + BBR/fq 调参 | 高丢包、高 RTT 下吞吐明显更好，排队延迟更低 |
| nftables **flow offload**（软件 flowtable，`flow_offloading_hw=0`） | 转发绕过部分协议栈，千兆 NAT 更省 CPU |
| **FullCone NAT**（`kmod-nft-fullcone`） | 联机游戏 / P2P / 语音的 NAT 类型从 Symmetric 变 FullCone |
| `irqbalance` + LuCI | 网卡/PCIe 中断摊到两个核心，压软中断延迟 |
| `kmod-sched` / `cake` / `sqm-scripts` + LuCI SQM | 需要压 bufferbloat 时开（默认关闭，见「五、取舍」） |
| `luci-app-sysctl` | 图形化调内核参数，本仓库已预置一套 |
| `nlbwmon` | 按客户端/协议看谁在占带宽 |
| 内核 `-O2` 编译 | 转发与中断路径更快（内核大几百 KB） |

### 隐私 / 安全
| 组件 | 作用 |
| --- | --- |
| `https-dns-proxy` + LuCI | DoH 加密 DNS，防运营商/热点劫持与窥探（默认不启用，见下） |
| `adblock-fast` | DNS 层拦广告与跟踪器域名，轻量、走 nftset |
| `banip` | 恶意 IP / 地区黑名单，nftables 实现 |
| `kmod-wireguard` + `wireguard-tools` + LuCI | 自带加密隧道，无握手特征、开销极小 |
| `wpad-mbedtls`（替换 basic） | 支持 WPA3、802.11k/v/r 漫游 |
| sysctl | IPv6 临时地址（防按前缀追踪）、关 ICMP 重定向/源路由 |
| 首启动脚本 | 关掉不必要的日志噪声、DNS 只服务内网 |

### 系统 / 易用
`LuCI`（Argon 主题 + 简体中文自动补齐）、`dnsmasq-full`（DNSSEC + nftset）、
`luci-app-commands`、`luci-app-filetransfer`、`luci-app-wol`（网络唤醒）、
`watchcat`（掉线自动重启）、`luci-app-autoreboot`、USB 存储（ext4/exFAT/NTFS3 + 自动挂载）、UPnP。

## 三、目录结构

```
.
├── .config                      # 种子配置（不是完整 .config，CI 会用 make defconfig 补全）
├── diy-part1.sh                 # feeds 之前：加/减 feed 源
├── diy-part2.sh                 # feeds 之后：WiFi 驱动二选一、extra_packages、中文语言包
├── verify-config.sh             # defconfig 之后：校验设备与关键包是否真的生效
├── files/                       # 直接覆盖进固件的文件
│   ├── etc/sysctl.d/99-wr1200js-tuning.conf
│   └── etc/uci-defaults/99-wr1200js-tuning
└── .github/workflows/build-openwrt.yml
```

## 四、首次开机自动做了什么

`files/etc/uci-defaults/99-wr1200js-tuning` 只在**首次启动**跑一次（跑完自删），全部可在 LuCI 里再改：

- 主机名 `WR1200JS`、时区 `Asia/Shanghai`
- 防火墙：`flow_offloading=1`、`flow_offloading_hw=0`、`fullcone=1`、`fullcone6=0`
- dnsmasq：`cachesize=4096`、`dnsforwardmax=1024`
- `irqbalance` 开机启用
- SQM 保持关闭（避免和 flow offload 打架）

`/etc/sysctl.d/99-wr1200js-tuning.conf` 开机由 `init.d/sysctl` 应用：BBR + fq、收发缓冲、
`tcp_fastopen=3`、`tcp_notsent_lowat`、conntrack 上限 32768、IPv6 临时地址等。

## 五、取舍：这些开关是互斥的，别全开

| 目标 | 开什么 | 代价 |
| --- | --- | --- |
| **最大吞吐**（默认） | firewall flow offload | 部分 QoS / 逐包统计 / banip 对新连接之外失效 |
| **最低延迟**（打游戏、视频会议） | 关 flow offload，开 SQM(cake) 并把上下行填成实测带宽的 85~95% | 吞吐被限速，CPU 占用上升（MT7621 跑 500Mbps 的 cake 比较吃力） |
| **NAT 类型友好** | FullCone NAT（默认已开） | 安全性略降（等价于端口全开给内网），介意可关 |
| **加密 DNS** | `https-dns-proxy` 指向可用的 DoH 服务 | 国内直连 Cloudflare 的 DoH 基本不通；用哪家自己选，填错会导致 DNS 全挂 |

> 简单原则：**只上网/下载 → 保持默认（offload + FullCone）；要低延迟联机 → 关 offload 换 SQM。**

### 想开加密 DNS

`LuCI → 网络 → DNS → HTTPS DNS Proxy`，添加上游例如（按需选择，注意连通性）：

- `https://dns.alidns.com/dns-query`（阿里，国内可用，但隐私取决于服务商）
- `https://doh.pub/dns-query`（腾讯）
- 自建 / 境外 DoH（更私密，但可能被墙，需配合代理）

启用后把 `dnsmasq` 的上游改成 `127.0.0.1#5053`（LuCI 里勾选即可）。

## 六、MTK 闭源 WiFi 驱动（`mtk-closed`）

Lean 的源码树里自带 MTK 原厂 WiFi 驱动包（`package/lean/mt`，`mt_wifi` + `mt7603e` + `mt76x2e`，
2026-09 还在加 Linux 6.18 兼容补丁），WR1200JS 正好是 MT7603E + MT7612E 这套组合。

选择 `mtk-closed` 时脚本会：

1. 打开 `kmod-mt7603e` / `kmod-mt76x2e` / `mt_wifi` / `luci-app-mtwifi`，并设 `CONFIG_MTK_CHIP_MT7603E_MT7612E=y`；
2. 关掉开源的 `kmod-mt7603` / `kmod-mt76x2`；
3. 从 `target/linux/ramips/image/mt7621.mk` 的 `youhua_wr1200js` 设备包里摘掉开源驱动（两套驱动会抢同一张 PCIe 网卡）。

**能拿到什么**：原厂驱动在弱信号、2.4G 抗干扰、部分速率协商上通常更好。
**会失去什么**：没有 mesh、没有 802.11k/v/r、只有 AP 模式、闭源不可审计、上游内核一变动就可能编不过。
所以默认仍是开源 `mt76`；闭源路径属于「想折腾就试」——**编译失败就换回 `mt76` 重跑**。

## 七、体积预算（16MB flash ≈ 16064KB 上限）

| 部分 | 大约 |
| --- | --- |
| 内核 + 基础系统 + LuCI | 8~10MB |
| 上面这套加速/隐私/工具包 | 2~3MB |
| 剩余可玩空间 | **约 3~4MB** |

所以 `adguardhome`（约 9MB 压缩后）、`luci-app-openclash` + 内核、`docker` 这类是**装不下**的，
硬塞会在 `Collect firmware` 步骤报「超过 16064k 分区上限」。想加就先减：
例如 `extra_packages=!banip,!luci-app-filetransfer,adguardhome`。

## 八、刷机

1. 下载 `...-sysupgrade.bin`（想救砖再用 `...-factory.bin`/`initramfs`，视你当前 bootloader 而定）。
2. **重要**：新版 ramips 已从 swconfig 迁移到 **DSA**，从 2020 年的老固件升级时**不要保留配置**：
   ```
   sysupgrade -n /tmp/lede-ramips-mt7621-youhua_wr1200js-squashfs-sysupgrade.bin
   ```
   或在 LuCI 里取消勾选「保留配置」。保留旧配置大概率会丢 LAN/WAN 口。
3. 刷完默认地址 `192.168.1.1`，用户名 `root`，密码为空（首次登录请立刻设置）。

## 九、常见问题

**Q：构建成功但某个插件没出现？**
看 Actions 日志里 `Verify configuration` 那一步的 `::warning::` 列表——多半是这个包在当前上游已改名/删除。
把它从 `.config` 里删掉，或用 `extra_packages` 换名字。

**Q：`collect firmware` 报超过 16064k？**
减包。`extra_packages` 支持 `!包名` 删除。

**Q：编译在某个包上失败？**
九成是上游 master 临时抽风（Lean 的树每天都在动）。隔几小时重跑；或在 `.config` 里注释掉最近新加的包。

**Q：想固定到某个能编过的版本？**
把 workflow 里 `REPO_BRANCH: master` 改成某个 tag/commit，`git clone` 时用 `--branch`。

## 十、许可

脚本部分沿用 [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt) 的 MIT 许可；
固件内容遵循各上游项目许可（OpenWrt GPL-2.0、Lean's LEDE GPL-2.0、MTK 闭源驱动为厂商授权）。
