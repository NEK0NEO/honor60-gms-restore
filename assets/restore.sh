#!/system/bin/sh
# Honor 60 GMS Restore (v1.2.1)
# Based on smr518/google-services-restore (Apache-2.0), modified by NEK0NEO.
# - Automatically selects verified tmpfs+bind merge (system_server-only restart)
#   for HONOR 60 8.0.0.224 and other eligible Android 14+ arm64 builds.
# - Automatically retains upstream verified OverlayFS path for HONOR 60 8.0.0.221.
# - No exploit, no boot hooks, no system partition writes.
set -eu

B=/data/adb/honor60-gms-restore
R=$B/runtime
PUB=/data/local/tmp/honor60-gms-restore-helper
BB=/data/adb/ksu/bin/busybox
GSF=com.google.android.gsf
GMS=com.google.android.gms
STORE=com.android.vending
TAG=honor60-gms-restore
XML_NAME=privapp-permissions-google-lsa.xml
VERSION=1.2.1

say() { printf '%s\n' "$*"; }
status() {
  mkdir -p "$B"
  printf '%s\n' "$*" > "$B/status.new"
  mv "$B/status.new" "$B/status"
  say "$*"
}
boot() { cat /proc/sys/kernel/random/boot_id; }

session_boot() {
  s=$(cat "$B/session" 2>/dev/null || true)
  [ -n "$s" ] || return 1
  printf '%s\n' "$s" | sed 's/-[0-9][0-9]*$//'
}

session_state() {
  s=$(cat "$B/session" 2>/dev/null || true)
  d=$(cat "$B/done" 2>/dev/null || true)
  [ -n "$s" ] || { printf 'none\n'; return; }
  if [ "$s" = "$d" ]; then
    printf 'completed\n'
  elif [ "$(session_boot 2>/dev/null || true)" != "$(boot)" ]; then
    printf 'interrupted_by_reboot\n'
  else
    printf 'unfinished_current_boot\n'
  fi
}

session_interrupted_by_reboot() {
  [ "$(session_state)" = interrupted_by_reboot ]
}

acquire_lock() {
  LOCK="$B/lock-$(boot)"
  if [ -d "$LOCK" ]; then
    pid=$(cat "$LOCK/pid" 2>/dev/null || true)
    case "$pid" in ''|*[!0-9]*) return 2;; esac
    if kill -0 "$pid" 2>/dev/null; then return 2; fi
    rm -f "$LOCK/pid"
    rmdir "$LOCK" 2>/dev/null || return 2
  fi
  mkdir "$LOCK" 2>/dev/null || return 2
  printf '%s\n' "$$" > "$LOCK/pid"
}

release_lock() {
  [ -n "${LOCK:-}" ] || return 0
  if [ "$(cat "$LOCK/pid" 2>/dev/null || true)" = "$$" ]; then
    rm -f "$LOCK/pid"
    rmdir "$LOCK" 2>/dev/null || true
  fi
}

# --- Compatibility & engine routing (unit-tested on host) ---
supported() {
  sdk=$(getprop ro.build.version.sdk)
  case "$sdk" in ''|*[!0-9]*) return 1;; esac
  [ "$sdk" -ge 34 ] || return 1
  case ",$(getprop ro.product.cpu.abilist)," in *,arm64-v8a,*) return 0;; *) return 1;; esac
}

firmware_tier() {
  model=$(getprop ro.product.model)
  display=$(getprop ro.build.display.id)
  if [ "$model" = LSA-AN00 ]; then
    case "$display" in
      'LSA-AN00 8.0.0.224'|'LSA-AN00 8.0.0.224('*')') printf 'verified_224\n'; return 0;;
      'LSA-AN00 8.0.0.221'|'LSA-AN00 8.0.0.221('*')') printf 'upstream_221\n'; return 0;;
    esac
  fi
  printf 'untested\n'
}

mount_engine() {
  case "$(firmware_tier)" in
    upstream_221) printf 'overlay\n';;
    *) printf 'bind\n';;
  esac
}
# --- End host-tested predicates ---

preflight() {
  [ "$(id -u)" = 0 ] || { say '需要 Root 授权'; exit 1; }
  [ "${1:-}" = undo ] || supported || { say '内置组件需要 Android 14 / SDK34+ 与 arm64-v8a，当前设备不满足硬性条件'; exit 1; }
  [ -x "$BB" ] || { say '未发现配套 KernelSU BusyBox 工具（/data/adb/ksu/bin/busybox）'; exit 1; }
  if [ "${1:-}" != undo ] && [ "$(mount_engine)" = overlay ]; then
    grep -qw overlay /proc/filesystems || { say '当前 8.0.0.221 Overlay 路径需要内核支持 OverlayFS'; exit 1; }
  fi
  [ "$(readlink /proc/self/ns/mnt)" = "$(readlink /proc/1/ns/mnt)" ] || { say '未进入全局挂载空间（需要 su -M）'; exit 1; }
}

# --- System UID (1000) wrappers to avoid 8.0.0.224 root binder transaction failures ---
# Always run su 1000 over anonymous pipes (never redirect su 1000 directly into /data/adb files)
# and filter large outputs inside the pipe to stay well below Android ARG_MAX.
has_system_pkg() {
  pkg=$1
  out=$(/system/bin/su 1000 -c "pm list packages -s | grep -x 'package:$pkg'" </dev/null 2>/dev/null || true)
  [ -n "$out" ] && return 0
  out=$(pm list packages -s </dev/null 2>/dev/null | grep -x "package:$pkg" || true)
  [ -n "$out" ]
}

pm_alive() {
  out=$(/system/bin/su 1000 -c "pm path android" </dev/null 2>/dev/null || true)
  [ -n "$out" ] && return 0
  out=$(pm path android </dev/null 2>/dev/null || true)
  [ -n "$out" ]
}

pkg_path() {
  out=$(/system/bin/su 1000 -c "pm path $1" </dev/null 2>/dev/null || true)
  [ -n "$out" ] || out=$(pm path "$1" </dev/null 2>/dev/null || true)
  printf '%s\n' "$out"
}

dumpsys_pkg_flags() {
  # Filter inside the pipe so output is only a few lines and never hits ARG_MAX (e.g. GMS dumpsys > 200KB).
  out=$(/system/bin/su 1000 -c "dumpsys package $1 | grep -E 'pkgFlags=|privateFlags='" </dev/null 2>/dev/null || true)
  [ -n "$out" ] || out=$(dumpsys package "$1" </dev/null 2>/dev/null | grep -E 'pkgFlags=|privateFlags=' || true)
  printf '%s\n' "$out"
}

deviceidle_cmd() {
  out=$(/system/bin/su 1000 -c "cmd deviceidle $*" </dev/null 2>/dev/null || true)
  [ -n "$out" ] || out=$(cmd deviceidle "$@" </dev/null 2>/dev/null || true)
  [ -n "$out" ] && printf '%s\n' "$out"
}

packages_ready() {
  for pkg in "$GSF" "$GMS" "$STORE"; do
    pkg_path "$pkg" | grep -q '^package:' || return 1
  done
}

all_system_packages() {
  has_system_pkg "$GSF" && has_system_pkg "$GMS" && has_system_pkg "$STORE"
}

# Installed but not system: i.e. user-space Google apps, often left by other installers.
user_google_packages() {
  result=""
  for pkg in "$GSF" "$GMS" "$STORE"; do
    if pkg_path "$pkg" | grep -q '^package:' && ! has_system_pkg "$pkg"; then
      if [ -n "$result" ]; then result="$result,$pkg"; else result="$pkg"; fi
    fi
  done
  [ -n "$result" ] && printf '%s\n' "$result"
}

warn_user_google_packages() {
  user_pkgs=$(user_google_packages 2>/dev/null || true)
  if [ -n "$user_pkgs" ]; then
    say "提示：检测到非系统的用户版 Google 组件：$user_pkgs"
    say '如果它们来自其他 GMS 安装器或改包，建议先记录版本或卸载后再试；本工具会尝试用内置系统组件覆盖，无法保证与旧残留完全兼容。'
  fi
}

# --- Mount inspection helpers ---
has_mount() { awk -v p="$1" '$5==p {found=1} END {exit !found}' /proc/self/mountinfo; }

own_overlay_mount() {
  grep -F "lowerdir=$R/" /proc/self/mountinfo | grep -F " $1 " >/dev/null
}

own_bind_mount() {
  [ -f "$B/own-boot" ] && [ "$(cat "$B/own-boot" 2>/dev/null || true)" = "$(boot)" ] || return 1
  [ -f "$B/own-mode" ] && [ "$(cat "$B/own-mode" 2>/dev/null || true)" = bind ] || return 1
  has_mount "$R" || return 1
  r_dev=$(awk -v p="$R" '$5==p {print $3; exit}' /proc/self/mountinfo 2>/dev/null || true)
  [ -n "$r_dev" ] || return 1
  awk -v d="$r_dev" '$3==d && $5=="/system/priv-app/Phonesky" {found=1} END {exit !found}' /proc/self/mountinfo 2>/dev/null
}

own_any_mount() {
  own_overlay_mount /system/priv-app || own_overlay_mount /system/etc/permissions || own_bind_mount
}

unmount_tree() {
  base=$1
  umount -l "$base" 2>/dev/null || true
  awk -v b="$base/" 'index($5,b)==1 {print $5}' /proc/self/mountinfo 2>/dev/null | sort -r | while IFS= read -r m; do
    umount -l "$m" 2>/dev/null || true
  done
  umount -l "$base" 2>/dev/null || true
}

policy() { /system/bin/su 1000 -c "CLASSPATH=$PUB/control.jar app_process / RestorePolicy $1 $2" </dev/null; }

policy_retry() {
  act=$1
  pkg=$2
  tries=0
  while [ "$tries" -lt 15 ]; do
    out=$(policy "$act" "$pkg" 2>&1) && [ -n "$out" ] && { printf '%s\n' "$out"; return 0; }
    tries=$((tries + 1))
    err_line=$(printf '%s' "${out:-}" | tr '\n' ' ' | cut -c1-120)
    say "等待 netpolicy 服务就绪（$act $pkg 第 ${tries}/15 次重试：${err_line:-no output}）" >&2
    sleep 3
  done
  return 1
}

has_haware_allow_rule() {
  iptables -S haware_uid_black_list 2>/dev/null | grep -E '^\-A haware_uid_black_list -m bpf --object-pinned /sys/fs/bpf/prog_hwnetd_skfilter_gms_uid_match_xtbpf( -m comment --comment [^ ]+)? -j RETURN$' >/dev/null
}

wait_boot_overlay() {
  i=0
  while [ "$i" -lt 100 ]; do
    if [ "$(getprop sys.boot_completed)" = 1 ] && all_system_packages; then
      sleep 5
      return 0
    fi
    sleep 2
    i=$((i + 1))
  done
  return 1
}

wait_three_bind() {
  old_pid=${1:-}
  i=0
  while [ "$i" -lt 150 ]; do
    sleep 2
    i=$((i + 1))
    cur_pid=$(pidof system_server 2>/dev/null || true)
    if [ -n "$cur_pid" ] && [ "$cur_pid" != "$old_pid" ] && all_system_packages; then
      say "新 system_server (pid=$cur_pid) 已完成三件套扫描，等待 8 秒待核心服务稳定"
      sleep 8
      return 0
    fi
    if [ $((i % 10)) -eq 0 ]; then
      say "等待系统重新扫描三件套：已等待 $((i * 2)) 秒（system_server=${cur_pid:-none}）"
    fi
  done
  return 1
}

wait_android() {
  n=0
  while [ "$n" -lt 100 ]; do
    if [ "$(getprop sys.boot_completed)" = 1 ] && pm_alive; then
      return 0
    fi
    sleep 2
    n=$((n + 1))
  done
  return 1
}

snapshot() {
  if [ ! -f "$B/snapshot-boot" ] || [ "$(cat "$B/snapshot-boot")" != "$(boot)" ]; then
    mkdir -p "$B/before" || return 1
    rm -f "$B/before/gms" "$B/before/store" "$B/before/firewall-added" "$B/before/whitelist-added" || return 1
    boot > "$B/snapshot-boot" || return 1
  fi
}

repair() {
  snapshot || return 1
  mkdir -p "$PUB" && chmod 755 "$PUB" || return 1
  cp "$B/control.jar" "$PUB/control.jar" && chmod 644 "$PUB/control.jar" || return 1

  for pair in "gms:$GMS" "store:$STORE"; do
    key=${pair%%:*}; pkg=${pair#*:}
    info=$(policy_retry query "$pkg") || { say "查询 $pkg 网络策略失败"; return 1; }
    say "策略检查($key)：$info"
    if [ ! -f "$B/before/$key" ]; then printf '%s\n' "$info" > "$B/before/$key" || return 1; fi
    case "$info" in
      *restricted=true*)
        policy_retry allow "$pkg" >/dev/null || { say "放行 $pkg 网络策略失败"; return 1; }
        ;;
    esac
  done

  # Add only a GMS classifier exception to Honor's HAware chain; preserve all other rules.
  if iptables -S haware_uid_black_list >/dev/null 2>&1; then
    if ! has_haware_allow_rule; then
      iptables -I haware_uid_black_list 1 -m bpf --object-pinned /sys/fs/bpf/prog_hwnetd_skfilter_gms_uid_match_xtbpf -m comment --comment "$TAG" -j RETURN || return 1
      touch "$B/before/firewall-added" || return 1
      say '已添加 HAware GMS 放行规则'
    else
      say 'HAware GMS 放行规则已就绪'
    fi
  else
    if [ "$(firmware_tier)" = untested ]; then
      say '提示：当前非荣耀60适配固件且未发现 haware_uid_black_list 链，跳过厂商防火墙放行'
    else
      say '没有预期的荣耀 HAware 网络规则链，停止自动修复'
      return 1
    fi
  fi

  # Battery whitelist is an optional optimization; on 8.0.0.224 deviceidle may reject shell/binder calls.
  wl=$(deviceidle_cmd whitelist || true)
  if printf '%s\n' "$wl" | grep -q ",$STORE,"; then
    say 'Play 商店已在电池优化白名单中'
  else
    add_out=$(deviceidle_cmd whitelist +"$STORE" || true)
    wl_after=$(deviceidle_cmd whitelist || true)
    if printf '%s\n' "$add_out" | grep -q 'Added:' || printf '%s\n' "$wl_after" | grep -q ",$STORE,"; then
      touch "$B/before/whitelist-added" || true
      say '已将 Play 商店加入电池优化白名单'
    else
      say '提示：电池白名单自动设置受限（不影响前台登录与下载）；如需后台保活请点“Play 商店应用设置”手动关闭自动管理与电池优化'
    fi
  fi

  say '联网状态与商店后台配置已核验'
}

undo_settings() {
  [ -f "$B/snapshot-boot" ] && [ "$(cat "$B/snapshot-boot")" = "$(boot)" ] || return 0
  if [ -f "$B/control.jar" ]; then
    mkdir -p "$PUB" && chmod 755 "$PUB" 2>/dev/null || true
    cp "$B/control.jar" "$PUB/control.jar" && chmod 644 "$PUB/control.jar" 2>/dev/null || true
  fi
  for pair in "gms:$GMS" "store:$STORE"; do
    key=${pair%%:*}; pkg=${pair#*:}
    if [ -f "$B/before/$key" ] && grep -q 'restricted=true' "$B/before/$key"; then
      olduid=$(sed -n 's/^uid=\([0-9]*\).*/\1/p' "$B/before/$key")
      now=$(policy query "$pkg" 2>/dev/null || true)
      case "$now" in
        "uid=$olduid "*) policy_retry block "$pkg" >/dev/null || say '框架网络规则恢复失败';;
        *) say 'UID 已变化，未恢复旧网络限制';;
      esac
    fi
  done
  if [ -f "$B/before/firewall-added" ]; then
    if iptables -C haware_uid_black_list -m bpf --object-pinned /sys/fs/bpf/prog_hwnetd_skfilter_gms_uid_match_xtbpf -m comment --comment "$TAG" -j RETURN 2>/dev/null; then
      iptables -D haware_uid_black_list -m bpf --object-pinned /sys/fs/bpf/prog_hwnetd_skfilter_gms_uid_match_xtbpf -m comment --comment "$TAG" -j RETURN || say '移除 HAware 规则失败'
    fi
    rm -f "$B/before/firewall-added"
  fi
  if [ -f "$B/before/whitelist-added" ]; then
    deviceidle_cmd whitelist -"$STORE" >/dev/null || say '提示：移除电池白名单受限，可稍后在系统设置中手动调整'
    rm -f "$B/before/whitelist-added"
  fi
}

clear_own_markers() {
  rm -f "$B/own-boot" "$B/own-mode" "$B/own-stage"
}

rollback_overlay_mounts() {
  if ! own_overlay_mount /system/priv-app && ! own_overlay_mount /system/etc/permissions; then
    if has_mount "$R"; then
      umount -l "$R" || return 1
      start || return 1
      wait_android || return 1
    fi
    clear_own_markers
    return 0
  fi
  stop || return 1
  failed=0
  for target in /system/priv-app /system/etc/permissions; do
    if own_overlay_mount "$target"; then umount -l "$target" || failed=1; fi
  done
  if grep -F "lowerdir=$R/" /proc/self/mountinfo >/dev/null; then failed=1; fi
  if [ "$failed" -ne 0 ]; then
    for rel in priv-app etc/permissions; do
      if ! has_mount "/system/$rel"; then
        mount -t overlay -o "ro,lowerdir=$R/$rel:/system/$rel" KSU "/system/$rel" || {
          status '恢复受阻，请人工检查或重启手机；未整机重启'
          return 1
        }
      fi
    done
    start || return 1
    status '撤销未完成，已恢复两处 Overlay 挂载，需人工检查'
    return 1
  fi
  umount -l "$R" 2>/dev/null || true
  clear_own_markers
  /data/adb/ksu/bin/resetprop -n sys.boot_completed 0
  start || return 1
  wait_android || { status '已撤销 Overlay 挂载，但系统启动尚未确认'; return 1; }
}

rollback_bind_mounts() {
  st=$(cat "$B/own-stage" 2>/dev/null || true)
  need_restart=0
  if own_bind_mount || { [ -f "$B/own-boot" ] && [ "$(cat "$B/own-boot" 2>/dev/null || true)" = "$(boot)" ] && [ "$(cat "$B/own-mode" 2>/dev/null || true)" = bind ]; }; then
    if has_mount /system/priv-app; then
      unmount_tree /system/priv-app
      need_restart=1
    fi
    if has_mount /system/etc/permissions; then
      unmount_tree /system/etc/permissions
      need_restart=1
    fi
  fi
  if [ -n "$st" ]; then
    unmount_tree "$st/merged-priv-app"
    unmount_tree "$st/merged-permissions"
    rmdir "$st/merged-priv-app" "$st/merged-permissions" "$st" 2>/dev/null || true
  fi
  if has_mount "$R"; then
    umount -l "$R" 2>/dev/null || true
  fi
  clear_own_markers
  if [ "$need_restart" = 1 ]; then
    old=$(pidof system_server 2>/dev/null || true)
    if [ -n "$old" ]; then
      say "已卸除 bind 合并层，正在重启 system_server（不触碰 zygote）"
      kill -9 "$old" || return 1
      sleep 3
      wait_android || { status '已撤销 bind 挂载，但 system_server 恢复尚未确认'; return 1; }
    fi
  fi
}

rollback_mounts() {
  mode=$(cat "$B/own-mode" 2>/dev/null || true)
  if [ "$mode" = overlay ] || own_overlay_mount /system/priv-app || own_overlay_mount /system/etc/permissions; then
    rollback_overlay_mounts
  elif [ "$mode" = bind ] || own_bind_mount; then
    rollback_bind_mounts
  else
    if has_mount "$R"; then
      umount -l "$R" 2>/dev/null || true
    fi
    clear_own_markers
  fi
}

merge_dir() {
  src=$1
  dst=$2
  for e in "$src"/* "$src"/.[!.]* "$src"/..?*; do
    [ -e "$e" ] || [ -L "$e" ] || continue
    n=${e##*/}
    d="$dst/$n"
    if [ -L "$e" ]; then
      ln -s "$(readlink "$e")" "$d" || return 1
    elif [ -d "$e" ]; then
      mkdir -p "$d" || return 1
      chmod 755 "$d" || return 1
      chcon u:object_r:system_file:s0 "$d" 2>/dev/null || true
      mount -o rbind "$e" "$d" || return 1
    else
      : > "$d" || return 1
      chmod 644 "$d" || return 1
      chcon u:object_r:system_file:s0 "$d" 2>/dev/null || true
      mount -o bind "$e" "$d" || return 1
    fi
  done
  return 0
}

health() {
  all_system_packages || return 1
  for pkg in "$GSF" "$GMS" "$STORE"; do
    dumpsys_pkg_flags "$pkg" | grep -q 'PRIVILEGED' || return 1
  done
  policy_retry query "$GMS" | grep -q 'restricted=false'
}

tier_label() {
  case "$(firmware_tier)" in
    verified_224) printf '荣耀60 8.0.0.224（已实测 · tmpfs+bind 合并模式）\n';;
    upstream_221) printf '荣耀60 8.0.0.221（沿用上游实测 · OverlayFS 模式）\n';;
    *) printf '未实测设备/版本（Bind 尝鲜模式；请先阅读《未实测设备使用须知》并按模板反馈）\n';;
  esac
}

readonly_status() {
  model=$(getprop ro.product.model)
  rel=$(getprop ro.build.version.release)
  sdk=$(getprop ro.build.version.sdk)
  display=$(getprop ro.build.display.id)
  say "设备：$model / Android $rel (SDK $sdk)"
  say "固件：$display"
  say "适配：$(tier_label)"
  say 'Root：已授权'
  lock_dir="$B/lock-$(boot)"
  if [ -d "$lock_dir" ]; then
    lpid=$(cat "$lock_dir/pid" 2>/dev/null || true)
    if [ -n "$lpid" ] && kill -0 "$lpid" 2>/dev/null; then
      say "后台任务：正在运行中（PID $lpid），请稍候再点检查状态"
    fi
  fi
  if ! supported; then
    say '组件要求：需要 Android 14 (SDK34+) 与 arm64-v8a；当前设备不能部署'
    return
  fi
  if [ -f "$B/status" ]; then
    say "上次记录：$(cat "$B/status")"
  fi
  if session_interrupted_by_reboot; then
    say '上次恢复：会话未正常结束且 boot_id 已变化，判断为被整机重启中断（上次记录可能不是当前状态）。'
  fi
  system_all=0
  if all_system_packages; then
    system_all=1
    priv_ok=1
    for pkg in "$GSF" "$GMS" "$STORE"; do
      dumpsys_pkg_flags "$pkg" | grep -q 'PRIVILEGED' || priv_ok=0
    done
    if [ "$priv_ok" = 1 ]; then
      say '组件：GSF / GMS / Play 商店均为 SYSTEM + PRIVILEGED'
    else
      say '组件：三件套均为 SYSTEM（部分缺少 PRIVILEGED 标记）'
    fi
  elif packages_ready; then
    say '组件：三件套已安装，但尚未全部成为系统应用（需要恢复部署）'
  else
    say '组件：尚未部署三件套（点击“一键恢复”开始）'
  fi
  if [ "$system_all" = 0 ]; then warn_user_google_packages; fi

  if own_bind_mount; then
    say '挂载：由本 App 管理（tmpfs+bind 合并模式）'
  elif own_overlay_mount /system/priv-app; then
    say '挂载：由本 App 管理（OverlayFS 模式）'
  elif has_mount /system/priv-app; then
    say '挂载：检测到外部或旧版挂载，本 App 不会重复挂载或擅自撤销'
  else
    say '挂载：尚未挂载临时系统层'
  fi

  if [ -f "$PUB/control.jar" ] || [ -f "$B/control.jar" ]; then
    if [ ! -f "$PUB/control.jar" ] && [ -f "$B/control.jar" ]; then
      mkdir -p "$PUB" && chmod 755 "$PUB" 2>/dev/null || true
      cp "$B/control.jar" "$PUB/control.jar" && chmod 644 "$PUB/control.jar" 2>/dev/null || true
    fi
    info=$(policy query "$GMS" 2>/dev/null || true)
    case "$info" in
      *restricted=false*) say '谷歌联网：系统策略允许';;
      *restricted=true*) say '谷歌联网：系统策略受限（请点“仅修复联网与下载”）';;
      *) say '谷歌联网：尚未核验';;
    esac
  fi
  if iptables -S haware_uid_black_list >/dev/null 2>&1; then
    if has_haware_allow_rule; then
      say 'HAware 防火墙：已放行 GMS'
    else
      say 'HAware 防火墙：尚未放行（请点“仅修复联网与下载”）'
    fi
  fi
  [ "$(getprop sys.boot_completed)" = 1 ] && say 'Android：启动完成' || true
}

sanitized_diag() {
  say '=== Honor 60 GMS Restore 脱敏诊断报告 (v1.2.1) ==='
  say "app_version=$VERSION"
  say "model=$(getprop ro.product.model) android=$(getprop ro.build.version.release) sdk=$(getprop ro.build.version.sdk) abi=$(getprop ro.product.cpu.abilist)"
  say "display=$(getprop ro.build.display.id)"
  say "kernel=$(uname -r 2>/dev/null || true)"
  say "tier=$(firmware_tier) engine=$(mount_engine)"
  say "boot_id=$(boot)"
  say "uptime_sec=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)"
  say "boot_completed=$(getprop sys.boot_completed 2>/dev/null || true)"
  say "bootreason=$(getprop ro.boot.bootreason 2>/dev/null || true)"
  say "system_server=$(pidof system_server 2>/dev/null || echo none)"
  say "last_session=$(cat "$B/session" 2>/dev/null || echo none)"
  say "last_done=$(cat "$B/done" 2>/dev/null || echo none)"
  session_now=$(session_state)
  say "session_state=$session_now"
  if [ "$session_now" = interrupted_by_reboot ]; then
    say 'last_attempt_interrupted_by_reboot=yes'
  else
    say 'last_attempt_interrupted_by_reboot=no'
  fi
  ob=$(cat "$B/own-boot" 2>/dev/null || true)
  if [ -n "$ob" ] && [ "$ob" = "$(boot)" ]; then own_match=yes; elif [ -n "$ob" ]; then own_match=no; else own_match=none; fi
  say "own_boot=${ob:-none} own_boot_matches_current=$own_match"
  say "busybox=$([ -x "$BB" ] && echo ok || echo missing) overlay=$(grep -qw overlay /proc/filesystems && echo yes || echo no)"
  say "mount_priv_app=$(has_mount /system/priv-app && echo yes || echo no) mount_perms=$(has_mount /system/etc/permissions && echo yes || echo no)"
  say "own_bind=$(own_bind_mount && echo yes || echo no) own_overlay=$(own_overlay_mount /system/priv-app && echo yes || echo no)"
  for pkg in "$GSF" "$GMS" "$STORE"; do
    fl=$( { dumpsys_pkg_flags "$pkg" | tr '\n' ' ' | sed 's/  */ /g'; } || true )
    say "pkg[$pkg]=${fl:-missing}"
  done
  user_pkgs=$(user_google_packages 2>/dev/null || true)
  say "user_google_packages=${user_pkgs:-none}"
  if [ -f "$PUB/control.jar" ]; then
    say "netpolicy_gms=$(policy query "$GMS" 2>/dev/null || echo unavailable)"
    say "netpolicy_store=$(policy query "$STORE" 2>/dev/null || echo unavailable)"
  fi
  if iptables -S haware_uid_black_list >/dev/null 2>&1; then
    say "haware_gms_allow=$(has_haware_allow_rule && echo yes || echo no)"
  else
    say 'haware_gms_allow=no_chain'
  fi
  say "mem_avail_kb=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
  lock_dir="$B/lock-$(boot)"
  if [ -d "$lock_dir" ]; then
    lpid=$(cat "$lock_dir/pid" 2>/dev/null || true)
    if [ -n "$lpid" ] && kill -0 "$lpid" 2>/dev/null; then
      say "lock_running=yes(pid=$lpid)"
    else
      say "lock_running=stale(pid=${lpid:-empty})"
    fi
  else
    say 'lock_running=no'
  fi
  if [ -f "$B/status" ]; then
    say "last_status=$(cat "$B/status")"
  fi
  if [ -f "$B/operation.log" ]; then
    say '--- operation.log (tail 25) ---'
    tail -n 25 "$B/operation.log" | sed -E 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<redacted-email>/g'
  fi
}

mkdir -p "$B"
chmod 700 "$B"

case "${1:-status}" in
  status)
    readonly_status
    exit 0
    ;;
  tier)
    printf '%s|%s|%s|%s\n' "$(firmware_tier)" "$(mount_engine)" "$(getprop ro.product.model)" "$(getprop ro.build.display.id)"
    exit 0
    ;;
  diag)
    sanitized_diag
    exit 0
    ;;
  watchdog)
    sleep 240
    [ -f "$B/session" ] && [ "$(cat "$B/session")" = "$2" ] || exit 0
    [ -f "$B/done" ] && [ "$(cat "$B/done")" = "$2" ] && exit 0
    if tr '\000' ' ' < "/proc/$3/cmdline" 2>/dev/null | grep -F "sh $B/restore.sh restore" >/dev/null; then
      kill -TERM "$3" 2>/dev/null || true
    fi
    n=0
    until acquire_lock; do
      n=$((n + 1))
      [ "$n" -lt 10 ] || { status '操作超时且仍占用锁，请重启手机或连接电脑检查'; exit 1; }
      sleep 2
    done
    trap release_lock EXIT
    [ -f "$B/done" ] && [ "$(cat "$B/done")" = "$2" ] && exit 0
    status '恢复超时，正在尝试撤销临时挂载'
    rollback_mounts || exit 1
    status '超时撤销完成，请重新检查状态'
    exit 0
    ;;
esac

preflight "$1"
acquire_lock || { say '已有操作正在运行，请勿重复点击'; exit 2; }
trap release_lock EXIT

case "$1" in
  check)
    (cd "$B/payload" && "$BB" sha256sum -c "$B/payload.sha256" >/dev/null)
    say '文件完整性校验通过'
    exit 0
    ;;
  repair)
    status '正在核验联网与后台配置'
    repair || { status '修复未完成，请查看日志'; exit 1; }
    status '配置已恢复；请在 Play 商店验证登录和下载'
    exit 0
    ;;
  undo)
    status '正在撤销本 App 的更改'
    undo_settings
    if ! own_any_mount && has_mount /system/priv-app; then
      status '本 App 的配置已撤销；检测到外部或旧版挂载未移除（如需彻底清除请重启手机）'
      exit 0
    fi
    rollback_mounts || exit 1
    status '本 App 的更改已撤销；已有外部挂载未移除'
    exit 0
    ;;
  restore) ;;
  *)
    say '不支持的操作'
    exit 1
    ;;
esac

# --- Restore flow ---
status '正在检查组件和内置文件'
(cd "$B/payload" && "$BB" sha256sum -c "$B/payload.sha256" >/dev/null) || { status '文件校验失败，未更改系统'; exit 1; }

if all_system_packages; then
  repair || { status '现有组件配置修复失败，请查看日志'; exit 1; }
  status '现有组件已恢复配置，没有重复挂载或重启系统'
  exit 0
fi
warn_user_google_packages

for target in /system/priv-app /system/etc/permissions; do
  if has_mount "$target"; then
    status '发现已有挂载，停止操作以避免覆盖（如需本 App 接管请先重启手机）'
    exit 1
  fi
done

avail=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
[ "${avail:-0}" -gt 1000000 ] || { status '可用内存不足 1GB，请关闭后台应用后重试'; exit 1; }

# Move out of caller app cgroup (best effort) so system_server restart won't reap this script.
for cg in /sys/fs/cgroup/uid_0 /sys/fs/cgroup; do
  if [ -e "$cg/cgroup.procs" ] && printf '%s\n' "$$" > "$cg/cgroup.procs" 2>/dev/null; then
    break
  fi
done

mkdir -p "$R"
has_mount "$R" && { status '运行目录已有挂载，请检查后再试'; exit 1; }
mount -t tmpfs -o size=640m,mode=0755 tmpfs "$R"
trap 'umount -l "$R" 2>/dev/null || true; clear_own_markers; release_lock' EXIT

cp -R "$B/payload/system/." "$R/"
chown -R 0:0 "$R"
chcon -R u:object_r:system_file:s0 "$R"
find "$R" -type d -exec chmod 755 {} \;
find "$R" -type f -exec chmod 644 {} \;

engine=$(mount_engine)
session="$(boot)-$$"
printf '%s\n' "$session" > "$B/session"
"$BB" nohup "$BB" setsid /system/bin/sh "$B/restore.sh" watchdog "$session" "$$" > "$B/watchdog.log" 2>&1 < /dev/null &
watchdog=$!
sleep 1
kill -0 "$watchdog"

failed_restore() {
  trap - EXIT TERM
  say '恢复失败，正在尝试完整撤销'
  rollback_mounts || { release_lock; return 1; }
  printf '%s\n' "$session" > "$B/done"
  status '恢复失败，临时挂载已撤销；请查看日志'
  release_lock
}
trap failed_restore EXIT
trap 'exit 143' TERM

if [ "$engine" = overlay ]; then
  say '引擎：OverlayFS（8.0.0.221 上游实测路径）'
  printf '%s\n' "$(boot)" > "$B/own-boot"
  printf 'overlay\n' > "$B/own-mode"
  status '正在重启 Android 服务（Overlay 模式），App 暂时关闭属于正常现象'
  stop
  mount -t overlay -o "ro,lowerdir=$R/priv-app:/system/priv-app" KSU /system/priv-app
  mount -t overlay -o "ro,lowerdir=$R/etc/permissions:/system/etc/permissions" KSU /system/etc/permissions
  /data/adb/ksu/bin/resetprop -n sys.boot_completed 0
  start
  wait_boot_overlay || exit 1
else
  say '引擎：tmpfs+bind 合并（8.0.0.224 实测路径，仅重启 system_server）'
  STAGE="/data/local/tmp/honor60-gms-stage-$$"
  printf '%s\n' "$(boot)" > "$B/own-boot"
  printf 'bind\n' > "$B/own-mode"
  printf '%s\n' "$STAGE" > "$B/own-stage"

  mkdir -p "$STAGE/merged-priv-app" "$STAGE/merged-permissions"
  mount -t tmpfs -o size=32m,mode=0755 tmpfs "$STAGE/merged-priv-app"
  chcon u:object_r:system_file:s0 "$STAGE/merged-priv-app"
  merge_dir /system/priv-app "$STAGE/merged-priv-app"
  for name in GooglePlayServices GoogleServicesFramework Phonesky; do
    mkdir -p "$STAGE/merged-priv-app/$name"
    chmod 755 "$STAGE/merged-priv-app/$name"
    chcon u:object_r:system_file:s0 "$STAGE/merged-priv-app/$name" 2>/dev/null || true
    mount -o rbind "$R/priv-app/$name" "$STAGE/merged-priv-app/$name"
  done

  mount -t tmpfs -o size=16m,mode=0755 tmpfs "$STAGE/merged-permissions"
  chcon u:object_r:system_file:s0 "$STAGE/merged-permissions"
  merge_dir /system/etc/permissions "$STAGE/merged-permissions"
  cp "$R/etc/permissions/$XML_NAME" "$STAGE/merged-permissions/$XML_NAME"
  chmod 644 "$STAGE/merged-permissions/$XML_NAME"
  chcon u:object_r:system_file:s0 "$STAGE/merged-permissions/$XML_NAME" 2>/dev/null || true

  [ -f "$STAGE/merged-priv-app/GooglePlayServices/gms.apk" ]
  [ -f "$STAGE/merged-priv-app/GoogleServicesFramework/gsf.apk" ]
  [ -f "$STAGE/merged-priv-app/Phonesky/base.apk" ]
  [ -f "$STAGE/merged-permissions/$XML_NAME" ]

  orig_n=$(ls -A /system/priv-app | wc -l)
  new_n=$(ls -A "$STAGE/merged-priv-app" | wc -l)
  orig_p=$(ls -A /system/etc/permissions | wc -l)
  new_p=$(ls -A "$STAGE/merged-permissions" | wc -l)
  [ "$new_n" -gt "$orig_n" ]
  [ "$new_p" -gt "$orig_p" ]
  say "staging 就绪：priv-app ${orig_n}->${new_n}，permissions ${orig_p}->${new_p}"

  mount -o rbind "$STAGE/merged-priv-app" /system/priv-app
  mount -o rbind "$STAGE/merged-permissions" /system/etc/permissions
  [ -f /system/priv-app/GoogleServicesFramework/gsf.apk ]
  [ -f /system/priv-app/GooglePlayServices/gms.apk ]
  [ -f /system/priv-app/Phonesky/base.apk ]
  [ -f "/system/etc/permissions/$XML_NAME" ]

  status '正在重启 system_server 以加载谷歌三件套，App 暂时关闭属于正常现象'
  old=$(pidof system_server 2>/dev/null || true)
  [ -n "$old" ] || { say '找不到 system_server 进程'; exit 1; }
  kill -9 "$old"
  wait_three_bind "$old" || exit 1
fi

# Verify all three packages are SYSTEM + PRIVILEGED before declaring mount healthy.
for pkg in "$GSF" "$GMS" "$STORE"; do
  dumpsys_pkg_flags "$pkg" | grep -q 'PRIVILEGED' || { say "挂载后缺少 PRIVILEGED 标记：$pkg"; exit 1; }
done

# Mount succeeded and three packages are SYSTEM + PRIVILEGED; disarm mount rollback & watchdog.
printf '%s\n' "$session" > "$B/done"
trap release_lock EXIT
trap - TERM

/system/bin/su 1000 -c "am force-stop $STORE" >/dev/null 2>&1 || true
status '正在恢复谷歌联网和商店后台配置'
if repair && policy_retry query "$GMS" | grep -q 'restricted=false'; then
  status '恢复完成；请打开 Play 商店验证登录和下载'
else
  status '组件已恢复为系统应用，但联网配置修复未完成；请点击“仅修复联网与下载”'
  exit 1
fi
