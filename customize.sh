# Set to true if you do *NOT* want Magisk to mount
# any files for you. Most modules would NOT want
# to set this flag to true
SKIPMOUNT=false

# Set to true if you need to load system.prop
PROPFILE=false

# Set to true if you need post-fs-data script
POSTFSDATA=false

# Set to true if you need late_start service script
LATESTARTSERVICE=true

SKIPUNZIP=1
ASH_STANDALONE=1


ui_print "- [1] Extracting module files..."
unzip -o "$ZIPFILE" 'module.prop' -d "$MODPATH" >&2
unzip -o "$ZIPFILE" 'service.sh' -d "$MODPATH" >&2
unzip -o "$ZIPFILE" 'ddnsgo_ctrl.sh' -d "$MODPATH" >&2

ui_print "- [2] Preparing system directories..."# 2. 准备系统目录
mkdir -p "$MODPATH/system/bin"

# 分发默认配置文件
ui_print "- [3] Installing default configurations..."
# 仅当目标文件不存在时才复制，避免覆盖用户配置
if [ ! -f "$MODDIR/ddns_go_config.yaml" ]; then
    unzip -j -o "$ZIPFILE" "files/ddns_go_config.yaml" -d "$MODPATH" >&2
fi
if [ ! -f "$MODDIR/ddns-go.env" ]; then
    unzip -j -o "$ZIPFILE" "files/ddns-go.env" -d "$MODPATH" >&2
fi

# 4. 根据架构选择二进制文件
# Magisk 会自动设置 $ARCH 变量 (arm, arm64, x86, x64)
ui_print "- [4] load binary for $ARCH..."

# 定义源文件在 zip 包中的路径
# 结构为: files/arm64/ddns-go, files/arm/ddns-go 等
SOURCE_BIN_PATH="files/$ARCH/ddns-go"

ui_print "- Extracting binary for $ARCH..."

# 使用 -j 参数忽略目录结构，直接把文件解压到目标目录
if unzip -j -o "$ZIPFILE" "$SOURCE_BIN_PATH" -d "$MODPATH/system/bin" >&2; then
    ui_print "- Successfully extracted ddns-go for $ARCH"
else
    ui_print "! Failed to extract binary for $ARCH"
    ui_print "! Please check if the module zip contains: $SOURCE_BIN_PATH"
    abort "! Installation failed"
fi

ui_print "- [5] Setting permissions..."

# 默认权限
set_perm_recursive "$MODPATH" 0 0 0755 0644

set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/ddnsgo_ctrl.sh" 0 0 0755
set_perm "$MODPATH/system/bin/ddns-go" 0 0 0755

