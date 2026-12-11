#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT_DIR="$PWD"
export DEVELOPER_DIR="${DOUDIZHU_XCODE_PATH:-/Applications/Xcode.app}/Contents/Developer"
LOG_FILE="$ROOT_DIR/.build/ipad-install.log"
JSON_FILE=""
mkdir -p "$ROOT_DIR/.build"
finish() {
    code=$?
    [[ -z "$JSON_FILE" ]] || rm -f "$JSON_FILE"
    if [[ $code -ne 0 ]]; then
        printf '\n安装没有完成。请查看上方提示；构建详细日志：%s\n' "$LOG_FILE"
    fi
    if [[ "${1:-}" == "--interactive" ]]; then
        printf '\n按回车键关闭窗口。'
        read -r _ || true
    fi
}
trap 'finish "${1:-}"' EXIT
fail() { printf '\n%s\n' "$1" >&2; exit 1; }
[[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]] || fail '找不到完整 Xcode。请先从 App Store 安装并打开一次 Xcode。'
if ! "$DEVELOPER_DIR/usr/bin/xcodebuild" -version >/dev/null 2>&1; then
    fail 'Xcode 尚未完成首次设置。请打开 Xcode，按提示完成设置后再运行脚本。'
fi
command -v python3 >/dev/null || fail '找不到 python3，请安装 Apple Command Line Tools。'
JSON_FILE=$(mktemp -t doudizhu-ipad-devices)
if ! xcrun devicectl list devices --json-output "$JSON_FILE" >"$LOG_FILE" 2>&1; then
    if grep -qi 'license agreement' "$LOG_FILE"; then
        fail 'Xcode 许可协议尚未完成。请先打开 Xcode，亲自查看并处理协议和首次设置，然后重试。'
    fi
    fail '无法获取设备列表。请打开 Xcode，连接并解锁 iPad，选择“信任”后重试。'
fi
DEVICE_LIST=$(python3 - "$JSON_FILE" <<'PY'
import json, sys
with open(sys.argv[1]) as f: data = json.load(f)
for device in data.get('result', {}).get('devices', []):
    hw = device.get('hardwareProperties') or {}
    props = device.get('deviceProperties') or {}
    connection = device.get('connectionProperties') or {}
    product = str(hw.get('productType') or '')
    model = str(hw.get('marketingName') or '')
    if not (product.startswith('iPad') or model.startswith('iPad')): continue
    if connection.get('pairingState') != 'paired': continue
    if connection.get('tunnelState') == 'unavailable': continue
    udid = hw.get('udid')
    device_id = device.get('identifier')
    if not (udid and device_id): continue
    name = str(props.get('name') or model or 'iPad').replace('\t',' ').replace('\n',' ')
    version = str(props.get('osVersionNumber') or '')
    print('\t'.join((device_id, udid, name, version)))
PY
)
[[ -n "$DEVICE_LIST" ]] || fail '没有找到已连接且已配对的 iPad。请用数据线连接、解锁，选择“信任”，并在需要时开启开发者模式。'
DEVICE_COUNT=$(printf '%s\n' "$DEVICE_LIST" | wc -l | tr -d ' ')
if [[ "$DEVICE_COUNT" -gt 1 ]]; then
    printf '找到多台 iPad，请选择：\n'
    printf '%s\n' "$DEVICE_LIST" | awk -F '\t' '{printf "%d. %s（iPadOS %s）\n", NR, $3, $4}'
    read -r -p '输入序号：' PICK
    [[ "$PICK" =~ ^[0-9]+$ ]] && (( PICK >= 1 && PICK <= DEVICE_COUNT )) || fail '选择无效，请重新运行。'
else
    PICK=1
fi
SELECTED=$(printf '%s\n' "$DEVICE_LIST" | sed -n "${PICK}p")
IFS=$'\t' read -r DEVICE_ID DEVICE_UDID DEVICE_NAME DEVICE_VERSION <<< "$SELECTED"
if [[ "$DEVICE_VERSION" =~ ^([0-9]+) ]] && (( BASH_REMATCH[1] < 17 )); then
    fail "这台 iPad 的系统版本为 $DEVICE_VERSION；当前游戏需要 iPadOS 17 或更新版本。"
fi
printf '\n准备安装到：%s（iPadOS %s）\n' "$DEVICE_NAME" "${DEVICE_VERSION:-未知}"
printf '正在重新签名和构建，请保持 iPad 解锁并连接……\n'
DERIVED_DIR="$ROOT_DIR/.build/ipad-device"
if ! xcodebuild -project Doudizhu.xcodeproj -scheme Doudizhu -configuration Debug \
    -destination "platform=iOS,id=$DEVICE_UDID" -derivedDataPath "$DERIVED_DIR" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration ENABLE_DEBUG_DYLIB=NO build >"$LOG_FILE" 2>&1; then
    tail -n 35 "$LOG_FILE" >&2
    fail '签名或构建失败。首次使用请打开 Doudizhu.xcodeproj，在 Signing & Capabilities 勾选自动签名并选择你的 Personal Team；完成首次安装后再用本脚本。'
fi
APP_PATH="$DERIVED_DIR/Build/Products/Debug-iphoneos/Doudizhu.app"
[[ -d "$APP_PATH" ]] || fail '构建完成但没有找到 iPad 应用，请查看构建日志。'
printf '正在安装，保留现有游戏数据……\n'
if ! xcrun devicectl device install app --device "$DEVICE_ID" "$APP_PATH"; then
    fail '安装失败。请确认 iPad 已解锁、已信任此 Mac，且开发者模式已开启，然后重试。'
fi
printf '\n安装成功！在 iPad 主屏幕打开“亲友斗地主”。\n'
printf '免费 Personal Team 签名通常 7 天到期；到期后重新连接 iPad，再双击本脚本。\n'
