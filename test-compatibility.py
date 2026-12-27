"""Host-only checks for restore.sh compatibility, firmware routing, and syntax."""
import os
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SHELL = os.environ.get('TEST_SHELL', 'C:/Program Files/Git/bin/bash.exe' if os.name == 'nt' else '/bin/sh')
SCRIPT = (ROOT / 'assets/restore.sh').read_text(encoding='utf-8')
PREDICATES = SCRIPT[
    SCRIPT.index('# --- Compatibility & engine routing'):
    SCRIPT.index('# --- End host-tested predicates ---')
]


class CompatibilityTests(unittest.TestCase):
    def run_pred(self, cmd, *, sdk='34', abi='arm64-v8a,armeabi-v7a', model='LSA-AN00', display='LSA-AN00 8.0.0.224(C00E222R8P3)'):
        env = dict(os.environ, MOCK_SDK=sdk, MOCK_ABI=abi, MOCK_MODEL=model, MOCK_DISPLAY=display)
        stub = (
            'getprop() {\n'
            '  case "$1" in\n'
            '    ro.build.version.sdk) printf "%s\\n" "$MOCK_SDK";;\n'
            '    ro.product.cpu.abilist) printf "%s\\n" "$MOCK_ABI";;\n'
            '    ro.product.model) printf "%s\\n" "$MOCK_MODEL";;\n'
            '    ro.build.display.id) printf "%s\\n" "$MOCK_DISPLAY";;\n'
            '    *) exit 99;;\n'
            '  esac\n'
            '}\n'
        )
        return subprocess.run([SHELL, '-c', stub + PREDICATES + '\n' + cmd], env=env, capture_output=True, text=True)

    def test_supported_android14_arm64(self):
        self.assertEqual(self.run_pred('supported', sdk='34', abi='arm64-v8a,armeabi-v7a').returncode, 0)

    def test_supported_android15_arm64(self):
        self.assertEqual(self.run_pred('supported', sdk='35', abi='arm64-v8a').returncode, 0)

    def test_reject_sdk33(self):
        self.assertNotEqual(self.run_pred('supported', sdk='33', abi='arm64-v8a').returncode, 0)

    def test_reject_x86_64(self):
        self.assertNotEqual(self.run_pred('supported', sdk='34', abi='x86_64').returncode, 0)

    def test_reject_malformed_or_empty_sdk(self):
        self.assertNotEqual(self.run_pred('supported', sdk='unknown').returncode, 0)
        self.assertNotEqual(self.run_pred('supported', sdk='').returncode, 0)

    def test_routing_honor60_224(self):
        r = self.run_pred('printf "%s:%s" "$(firmware_tier)" "$(mount_engine)"', model='LSA-AN00', display='LSA-AN00 8.0.0.224(C00E222R8P3)')
        self.assertEqual(r.stdout, 'verified_224:bind')
        r2 = self.run_pred('printf "%s:%s" "$(firmware_tier)" "$(mount_engine)"', model='LSA-AN00', display='LSA-AN00 8.0.0.224')
        self.assertEqual(r2.stdout, 'verified_224:bind')

    def test_routing_honor60_221(self):
        r = self.run_pred('printf "%s:%s" "$(firmware_tier)" "$(mount_engine)"', model='LSA-AN00', display='LSA-AN00 8.0.0.221(C00E220R8P3)')
        self.assertEqual(r.stdout, 'upstream_221:overlay')
        r2 = self.run_pred('printf "%s:%s" "$(firmware_tier)" "$(mount_engine)"', model='LSA-AN00', display='LSA-AN00 8.0.0.221')
        self.assertEqual(r2.stdout, 'upstream_221:overlay')

    def test_routing_untested_builds_and_models(self):
        for model, display in [
            ('LSA-AN00', 'LSA-AN00 8.0.0.225(C00E225R8P3)'),
            ('FNE-AN00', 'FNE-AN00 8.0.0.221(C00E220R8P3)'),
            ('TNA-AN00', 'TNA-AN00 8.0.0.224(C00E222R8P3)'),
        ]:
            r = self.run_pred('printf "%s:%s" "$(firmware_tier)" "$(mount_engine)"', model=model, display=display)
            self.assertEqual(r.stdout, 'untested:bind', f'Failed for {model} / {display}')

    def test_undo_and_overlay_preflight_guards(self):
        self.assertIn('[ "${1:-}" = undo ] || supported', SCRIPT)
        self.assertIn('[ "${1:-}" != undo ] && [ "$(mount_engine)" = overlay ]', SCRIPT)
        self.assertIn('B=/data/adb/honor60-gms-restore', SCRIPT)
        self.assertNotIn('/data/adb/google-restore', SCRIPT)

    def test_su_1000_queries_and_nonfatal_deviceidle(self):
        self.assertIn('/system/bin/su 1000 -c "pm list packages -s | grep -x \'package:$pkg\'"', SCRIPT)
        self.assertIn('/system/bin/su 1000 -c "dumpsys package $1 | grep -E \'pkgFlags=|privateFlags=\'"', SCRIPT)
        self.assertIn('/system/bin/su 1000 -c "cmd deviceidle $*"', SCRIPT)
        self.assertIn('提示：电池白名单自动设置受限', SCRIPT)
        self.assertIn('policy_retry()', SCRIPT)
        self.assertIn('has_haware_allow_rule()', SCRIPT)
        self.assertIn('wait_three_bind "$old"', SCRIPT)
        self.assertNotIn('service_found activity', SCRIPT)
        self.assertNotIn('service_found netpolicy', SCRIPT)
        self.assertNotIn('> "$out_file"', SCRIPT)

    def test_reboot_diagnostics_and_usage_feedback(self):
        # v1.2.1: distinguish an interrupted session from a normal status, and point untested users at the notice.
        self.assertIn('session_state()', SCRIPT)
        self.assertIn('interrupted_by_reboot', SCRIPT)
        self.assertIn('last_attempt_interrupted_by_reboot=', SCRIPT)
        self.assertIn('say "boot_id=$(boot)"', SCRIPT)
        self.assertIn('say "uptime_sec=', SCRIPT)
        self.assertIn('say "boot_completed=', SCRIPT)
        self.assertIn('warn_user_google_packages', SCRIPT)
        self.assertIn('请先阅读《未实测设备使用须知》', SCRIPT)
        self.assertIn('session_interrupted_by_reboot', SCRIPT)

    def test_shell_syntax(self):
        result = subprocess.run([SHELL, '-n'], input=SCRIPT, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == '__main__':
    unittest.main()
