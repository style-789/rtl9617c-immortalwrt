#!/bin/bash
#
# 基于 P3TERX/Actions-OpenWrt 模板改造
# File name: diy-part2.sh
# Description: RTL9617C OpenWrt DIY script part 2（在 .config 加载之后运行，cwd = openwrt 根目录）
#
#   1) 时区 Asia/Shanghai (CST-8)
#   2) 校验 files/www/iptv.m3u8 是否被带入（只校验，不生成）
#
# 本仓库原则：**除下面这两项，其余全部保持 ponwrt 上游默认**。
#   - 不改默认 LAN 地址（上游 192.168.1.1）
#   - 不改主机名（上游 OpenWrt）
#   - 不改主题（ponwrt 用 ImmortalWrt 的 luci feeds，默认已是 argon）
#   - 不加固件版本后缀（保持上游 DISTRIB_DESCRIPTION 原样）
#
# 想改其中任何一项时，在对应位置显式加回改写逻辑即可。

set -euo pipefail

echo "=========================================="
echo "默认值定制：时区 (diy-part2.sh)"
echo "=========================================="

# ---------------------------------------------------------
# 1. 修改 config_generate 的默认值（首次开机生成的 /etc/config/system）
#   只动时区，LAN / 主机名等保持上游。
# ---------------------------------------------------------
CFG="package/base-files/files/bin/config_generate"

if [ -f "$CFG" ]; then
  sed -i "s/option timezone.*/option timezone 'CST-8'/" "$CFG"
  sed -i "s/option zonename.*/option zonename 'Asia\/Shanghai'/" "$CFG"
  echo "✅ config_generate 默认时区 -> CST-8 / Asia/Shanghai"
else
  echo "::warning::未找到 $CFG，跳过默认值修改"
fi

# ---------------------------------------------------------
# 2. 校验 IPTV 列表已随 files/ 带入
#    workflow 在上一步已执行 `mv files openwrt/files`，OpenWrt 构建系统会把
#    files/ 的内容原样覆盖进 rootfs。这里只做存在性与内容校验，出问题早报错。
#    → 最终固件里的路径：/www/iptv.m3u8
#    → 访问地址：http://192.168.1.1/iptv.m3u8
# ---------------------------------------------------------
IPTV="files/www/iptv.m3u8"

if [ -f "$IPTV" ]; then
  if head -n 1 "$IPTV" | grep -q '^#EXTM3U'; then
    echo "✅ IPTV 列表已带入: /www/iptv.m3u8 ($(grep -c '^#EXTINF' "$IPTV") 个频道, $(wc -c < "$IPTV") 字节)"
  else
    echo "::error::$IPTV 首行不是 #EXTM3U，文件可能损坏"
    exit 1
  fi
else
  echo "::warning::files/www/iptv.m3u8 不存在，固件将不含 IPTV 列表"
fi


# ---------------------------------------------------------
# 3. 剔除不需要的默认软件包
#    默认 configs/taurus.config 自带的 frpc / zerotier / filebrowser 及 LuCI、
#    中文包；与 .github/required-packages.txt 的 ! 禁选清单保持一致。
# ---------------------------------------------------------
echo "=========================================="
echo "精简默认软件包：frpc / zerotier / filebrowser (diy-part2.sh)"
echo "=========================================="
for pkg in frpc luci-app-frpc luci-i18n-frpc-zh-cn \
           zerotier luci-app-zerotier luci-i18n-zerotier-zh-cn \
           luci-app-filebrowser luci-i18n-filebrowser-zh-cn; do
  sed -i "/^CONFIG_PACKAGE_${pkg}=/d; /^# CONFIG_PACKAGE_${pkg} is not set\$/d" .config
  echo "# CONFIG_PACKAGE_${pkg} is not set" >> .config
  echo "  - 已关闭: $pkg"
done

echo "=========================================="

# ---------------------------------------------------------
# 4. 修复 FTTR 包与预编译 Rust 工具链（USE_RUST_PREBUILT）兼容
#    openwrt-fttr 的 Makefile 硬编码 include feeds/packages/lang/rust/rust-package.mk，
#    该文件的 rust-values.mk 里 RUST_ARCH_DEPENDS 带 @!USE_RUST_TOOLCHAIN；
#    开启 CONFIG_USE_RUST_PREBUILT/CONFIG_USE_RUST_TOOLCHAIN 后，openwrt-fttr / luci-app-fttr
#    会被 make defconfig 静默剔除，最终 rootfs 组装报 no such package。
#    改用主树 include/rust-package.mk（支持 USE_RUST_TOOLCHAIN）。
# ---------------------------------------------------------
FTTR_MK="feeds/rtl9617c/openwrt-fttr/fttr/Makefile"
if [ -f "$FTTR_MK" ] && [ -f include/rust-package.mk ]; then
  if grep -q 'feeds/packages/lang/rust/rust-package.mk' "$FTTR_MK"; then
    sed -i 's#^include $(TOPDIR)/feeds/packages/lang/rust/rust-package.mk#include $(TOPDIR)/include/rust-package.mk#' "$FTTR_MK"
    echo "✅ fttr Makefile 已切换至主树 include/rust-package.mk（兼容预编译 Rust 工具链）"
  fi
fi


# 修复 2：主树 rust-values 默认 CONFIG_RUST_PREFER_DYNAMIC=y，openwrt-fttr 会动态
# 链接 libstd-<id>.so，但原 DEPENDS 只写了 RUST_ARCH_DEPENDS，未依赖 libstd-rust，
# 云端打包时报 "missing dependencies for ... libstd-xxxx.so"。
# 改用 RUST_PKG_DEPENDS：开启工具链时自动带上 +libstd-rust，本地未启用工具链时行为不变。
if [ -f "$FTTR_MK" ]; then
  if grep -q 'DEPENDS:=\$(RUST_ARCH_DEPENDS)' "$FTTR_MK"; then
    sed -i 's#DEPENDS:=\$(RUST_ARCH_DEPENDS)#DEPENDS:=\$(RUST_PKG_DEPENDS)#' "$FTTR_MK"
    echo "✅ fttr Makefile DEPENDS 已改为 \$(RUST_PKG_DEPENDS)（动态 libstd 时依赖 libstd-rust）"
  fi
fi

echo "diy-part2.sh 完成"
echo "=========================================="
