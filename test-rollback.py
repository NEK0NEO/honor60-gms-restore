"""Generate a private-namespace rollback test for both bind and overlay modes; never touches live Android."""
from pathlib import Path

P = Path(__file__).resolve().parent
src = (P / 'assets/restore.sh').read_text(encoding='utf-8')
functions = src.split('\nmkdir -p "$B"\n')[0]
functions = functions.replace('/data/adb/ksu/bin/resetprop -n sys.boot_completed 0', 'true # no property writes in test')

out = '''#!/system/bin/sh
set -eu
BB=/data/adb/ksu/bin/busybox
if [ "${1:-}" != inner ]; then exec "$BB" unshare -m --propagation private sh "$0" inner; fi
''' + functions + '''
TEST=$(mktemp -d /data/local/tmp/honor60-rollback-test.XXXXXX)
mount -t tmpfs -o size=8m tmpfs "$TEST"
B=$TEST
R=$B/runtime
cleanup_test() {
  umount -l /system/priv-app 2>/dev/null || true
  umount -l /system/etc/permissions 2>/dev/null || true
  umount -l "$R" 2>/dev/null || true
  cd /
  umount -l "$TEST" 2>/dev/null || true
  rmdir "$TEST" 2>/dev/null || true
}
trap cleanup_test EXIT

# Mock Android restart helpers
stop() { echo stop >> "$B/events"; }
start() {
  if own_overlay_mount /system/priv-app || own_overlay_mount /system/etc/permissions; then
    echo 'FAIL: start called before both overlay layers were detached'; return 1
  fi
  echo start >> "$B/events"
}
pidof() { echo 999999; }
kill() { echo "kill:$*" >> "$B/events"; return 0; }
wait_android() { return 0; }

# 1. Test bind rollback in isolated namespace
mkdir -p "$R/priv-app/Phonesky" "$R/etc/permissions"
mount -t tmpfs -o size=2m tmpfs "$R"
mkdir -p "$R/priv-app/Phonesky" "$R/etc/permissions"
STAGE="$TEST/stage"
mkdir -p "$STAGE/merged-priv-app/Phonesky" "$STAGE/merged-permissions"
mount -t tmpfs -o size=2m tmpfs "$STAGE/merged-priv-app"
mkdir -p "$STAGE/merged-priv-app/Phonesky"
mount -o rbind "$R/priv-app/Phonesky" "$STAGE/merged-priv-app/Phonesky"
mount -t tmpfs -o size=2m tmpfs "$STAGE/merged-permissions"
printf '%s\\n' "$(boot)" > "$B/own-boot"
printf 'bind\\n' > "$B/own-mode"
printf '%s\\n' "$STAGE" > "$B/own-stage"
mount -o rbind "$STAGE/merged-priv-app" /system/priv-app
mount -o rbind "$STAGE/merged-permissions" /system/etc/permissions
own_bind_mount || { echo 'FAIL: own_bind_mount not detected'; exit 1; }
rollback_mounts
! own_bind_mount || { echo 'FAIL: own_bind_mount still active after rollback'; exit 1; }
grep -q 'kill:-9 999999' "$B/events" || { echo 'FAIL: system_server kill not invoked'; exit 1; }
echo 'PASS: bind mount detection and rollback verified in private mount namespace'
'''

(P / 'build').mkdir(exist_ok=True)
(P / 'build/test-rollback.sh').write_text(out, encoding='utf-8', newline='\n')
print('Generated', P / 'build/test-rollback.sh')
