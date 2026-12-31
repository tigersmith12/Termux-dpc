"""Static, offline checks for the Termux DPC shell scripts and Android sources.

These tests keep the build pipeline, CLI contract, manifest, and receiver
contracts honest without needing an Android device or network. They use only
Python's standard library.
"""

import os
import stat
import subprocess
import tempfile
from pathlib import Path
import unittest
import xml.etree.ElementTree as ET

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(path):
    with open(os.path.join(REPO_ROOT, path), "r", encoding="utf-8") as handle:
        return handle.read()


class ShellScriptTests(unittest.TestCase):
    def test_scripts_are_executable(self):
        for script in ("build.sh", "setup_env.sh", "setup-rish.sh", "install.sh", "dpc-ctl"):
            path = os.path.join(REPO_ROOT, script)
            self.assertTrue(os.path.exists(path), f"{script} missing")
            mode = os.stat(path).st_mode
            self.assertTrue(
                mode & stat.S_IXUSR, f"{script} should be executable (chmod +x)"
            )

    def test_scripts_use_strict_bash_mode(self):
        for script in ("build.sh", "setup_env.sh", "setup-rish.sh", "install.sh", "dpc-ctl"):
            content = read(script)
            self.assertIn("set -euo pipefail", content, f"{script} missing set -euo pipefail")

    def test_scripts_pass_bash_syntax_check(self):
        for script in ("build.sh", "setup_env.sh", "setup-rish.sh", "install.sh", "dpc-ctl"):
            result = subprocess.run(
                ["bash", "-n", os.path.join(REPO_ROOT, script)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 0, f"{script}: {result.stderr}")

    def test_install_sh_contract(self):
        content = read("install.sh")
        for required in (
            "install_staged_apk --user",
            "install_staged_apk",
            "resolve_user_id",
            "resolve_backend",
            "adb shell",
            "rish -c",
            "out/custom-dpc.apk",
            "adb push",
            "stage_apk",
            "data/local/tmp",
        ):
            self.assertIn(required, content, f"install.sh missing: {required}")

    def test_dpc_ctl_stage_apk(self):
        content = read("dpc-ctl")
        for required in ("stage_apk", "adb push", "/data/local/tmp"):
            self.assertIn(required, content, f"dpc-ctl missing: {required}")

    def test_rish_install_stages_in_tmp_and_rejects_false_success(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            bindir = root / "bin"
            bindir.mkdir()
            apk = root / "custom-dpc.apk"
            apk.write_bytes(b"fake-apk-data")
            rish = bindir / "rish"
            rish.write_text(
                '#!/usr/bin/env bash\n'
                '[[ "$1" == "-c" ]] || exit 2\n'
                'if [[ "$2" == "echo shizuku-ok" ]]; then echo shizuku-ok; exit; fi\n'
                'if [[ "$2" == *"pm list users"* ]]; then exit; fi\n'
                'if [[ "$2" == *"pm install"* ]]; then\n'
                '  echo "Error: Cannot open APK"; exit 0\n'
                'fi\n'
                'cmd=${2//\/data\/local\/tmp/\$MOCK_TMP}\n'
                'bash -c "$cmd"\n'
            )
            rish.chmod(0o755)
            env = dict(os.environ, PATH=f"{bindir}:{os.environ['PATH']}",
                       DPC_BACKEND="rish", MOCK_TMP=str(root))
            result = subprocess.run(["bash", str(Path(REPO_ROOT) / "install.sh"), str(apk)],
                                    env=env, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertIn("/data/local/tmp/", result.stdout)
            self.assertIn("pm install failed", result.stderr)
            self.assertNotIn("install complete", result.stdout)

    def test_backend_auto_detection(self):
        for script in ("install.sh", "dpc-ctl"):
            content = read(script)
            self.assertIn("resolve_backend", content, f"{script} missing resolve_backend")
            self.assertIn("shizuku-ok", content, f"{script} missing Shizuku probe")

    def test_build_sh_contains_required_pipeline(self):
        content = read("build.sh")
        for required in (
            "aapt2 compile",
            "aapt2 link",
            "javac --release 17",
            "d8",
            "zipalign",
            "apksigner",
            "keytool",
            "out/custom-dpc.apk",
        ):
            self.assertIn(required, content, f"build.sh missing: {required}")

    def test_setup_env_sh_installs_required_packages(self):
        content = read("setup_env.sh")
        for package in (
            "openjdk-17",
            "aapt2",
            "d8",
            "apksigner",
            "zipalign",
            "android-tools",
        ):
            self.assertIn(package, content, f"setup_env.sh missing package: {package}")
        self.assertIn("lib/android.jar", content, "setup_env.sh should target lib/android.jar")

    def test_setup_env_sh_checks_device_backend(self):
        content = read("setup_env.sh")
        for required in ("check_device_backend", "adb devices", "rish -c", "shizuku-ok"):
            self.assertIn(required, content, f"setup_env.sh missing: {required}")

    def test_setup_env_sh_enables_shared_storage(self):
        content = read("setup_env.sh")
        for required in ("termux-setup-storage", "storage/shared/Download", "SHARED_DIR"):
            self.assertIn(required, content, f"setup_env.sh missing: {required}")

    def test_setup_env_sh_delegates_to_setup_rish(self):
        content = read("setup_env.sh")
        self.assertIn("setup-rish.sh", content, "setup_env.sh should call setup-rish.sh")


class SetupRishTests(unittest.TestCase):
    def test_setup_rish_is_executable(self):
        path = os.path.join(REPO_ROOT, "setup-rish.sh")
        self.assertTrue(os.path.exists(path), "setup-rish.sh missing")
        mode = os.stat(path).st_mode
        self.assertTrue(mode & stat.S_IXUSR, "setup-rish.sh should be executable")

    def test_setup_rish_uses_strict_bash_mode(self):
        content = read("setup-rish.sh")
        self.assertIn("set -euo pipefail", content, "setup-rish.sh missing set -euo pipefail")

    def test_setup_rish_passes_bash_syntax_check(self):
        result = subprocess.run(
            ["bash", "-n", os.path.join(REPO_ROOT, "setup-rish.sh")],
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, f"setup-rish.sh: {result.stderr}")

    def test_repairs_dangling_rish_symlinks(self):
        with tempfile.TemporaryDirectory() as root:
            home = Path(root) / "home"
            prefix = Path(root) / "prefix"
            export = home / "storage/shared/Downloads/Rish"
            export.mkdir(parents=True)
            (prefix / "bin").mkdir(parents=True)
            (export / "rish").write_text(
                '#!/usr/bin/env bash\n'
                '[ -z "$RISH_APPLICATION_ID" ] && export RISH_APPLICATION_ID="PKG"\n'
                'echo shizuku-ok\n'
            )
            (export / "rish_shizuku.dex").write_bytes(b"dex-test")
            for name in ("rish", "rish_shizuku.dex"):
                (prefix / "bin" / name).symlink_to(home / ".rish" / name)
            env = dict(os.environ, HOME=str(home), PREFIX=str(prefix),
                       PATH=f"{prefix / 'bin'}:{os.environ['PATH']}")
            result = subprocess.run(["bash", str(Path(REPO_ROOT) / "setup-rish.sh")],
                                    env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse((prefix / "bin/rish").is_symlink())
            self.assertFalse((prefix / "bin/rish_shizuku.dex").is_symlink())
            self.assertIn('RISH_APPLICATION_ID="com.termux"',
                          (prefix / "bin/rish").read_text())
            self.assertIn("rish is installed and connected", result.stdout)

    def test_shared_storage_defaults_are_real_shared_paths(self):
        for script in ("build.sh", "setup_env.sh"):
            self.assertIn("storage/shared/Download", read(script))

    def test_setup_rish_contract(self):
        content = read("setup-rish.sh")
        for required in (
            "rish_shizuku.dex",
            "locate_exported_rish",
            "install_rish",
            "configure_rish_env",
            "com.termux",
            "$PREFIX/bin",
            "RISH_APPLICATION_ID",
            "shizuku-ok",
        ):
            self.assertIn(required, content, f"setup-rish.sh missing: {required}")


class ManifestTests(unittest.TestCase):
    def setUp(self):
        self.root = ET.fromstring(read("AndroidManifest.xml"))
        self.ns = {"android": "http://schemas.android.com/apk/res/android"}

    def test_package_name(self):
        self.assertEqual(self.root.get("package"), "com.dev.customdpc")

    def test_dev_admin_receiver(self):
        receivers = self.root.findall(".//application/receiver")
        dev_admin = [
            r for r in receivers if r.get("{http://schemas.android.com/apk/res/android}name") == ".DevAdminReceiver"
        ]
        self.assertEqual(len(dev_admin), 1, "DevAdminReceiver must be declared exactly once")
        r = dev_admin[0]
        self.assertEqual(r.get("{http://schemas.android.com/apk/res/android}permission"), "android.permission.BIND_DEVICE_ADMIN")
        self.assertEqual(r.get("{http://schemas.android.com/apk/res/android}exported"), "true")
        meta = r.find("meta-data")
        self.assertIsNotNone(meta, "DevAdminReceiver needs device_admin meta-data")
        self.assertEqual(
            meta.get("{http://schemas.android.com/apk/res/android}name"), "android.app.device_admin"
        )
        actions = [i.get("{http://schemas.android.com/apk/res/android}name") for i in r.findall(".//intent-filter/action")]
        self.assertIn("android.app.action.DEVICE_ADMIN_ENABLED", actions)

    def test_command_receiver_exported(self):
        receivers = self.root.findall(".//application/receiver")
        command = [
            r for r in receivers if r.get("{http://schemas.android.com/apk/res/android}name") == ".CommandReceiver"
        ]
        self.assertEqual(len(command), 1, "CommandReceiver must be declared exactly once")
        self.assertEqual(
            command[0].get("{http://schemas.android.com/apk/res/android}exported"), "true"
        )


class DeviceAdminXmlTests(unittest.TestCase):
    def test_device_admin_root_and_policies(self):
        root = ET.fromstring(read("res/xml/device_admin.xml"))
        self.assertEqual(root.tag, "device-admin")
        policies = root.findall("uses-policies/uses-policy")
        self.assertTrue(policies, "device_admin.xml must declare uses-policies")
        names = [p.get("{http://schemas.android.com/apk/res/android}name") for p in policies]
        self.assertIn("android.app.policy.WIPE_DATA", names)


class ReceiverTests(unittest.TestCase):
    def test_dev_admin_receiver_contract(self):
        content = read("src/com/dev/customdpc/DevAdminReceiver.java")
        self.assertIn("extends DeviceAdminReceiver", content)
        self.assertIn("onProfileProvisioningComplete", content)
        self.assertIn("setProfileName", content)
        self.assertIn('"Dev Sandbox"', content)
        self.assertIn("setProfileEnabled", content)

    def test_command_receiver_contract(self):
        content = read("src/com/dev/customdpc/CommandReceiver.java")
        self.assertIn("extends BroadcastReceiver", content)
        for extra in ('"cmd"', '"pkg"', '"val"'):
            self.assertIn("getStringExtra", content)
        for command in (
            "hide",
            "unhide",
            "block-uninstall",
            "unblock-uninstall",
            "netlog-on",
            "netlog-off",
            "wipe",
        ):
            self.assertIn(f'case "{command}"', content, f"missing command case: {command}")
        self.assertIn("setApplicationHidden", content)
        self.assertIn("setUninstallBlocked", content)
        self.assertIn("setNetworkLoggingEnabled", content)
        self.assertIn("wipeData(0)", content)
        self.assertIn('TAG = "DevDPC"', content)
        self.assertIn("Log.i(TAG", content)
        self.assertIn("Log.e(TAG", content)
        self.assertIn("SecurityException", content)
        self.assertIn("IllegalArgumentException", content)


class DpcCtlTests(unittest.TestCase):
    def setUp(self):
        self.content = read("dpc-ctl")

    def test_profile_parser_android_formats(self):
        script = self.content.split("find_profile_user() {", 1)[1].split("\n}\n", 1)[0]
        for users, expected in (
            ("Users:\n  UserInfo{0:Owner:13} running\n  UserInfo{10:DevDPC:30} running\n", "10"),
            ("  UserInfo{11:DevDPC:1030} running\n", "11"),
            ("  User 12: DevDPC type: managed\n", "12"),
        ):
            result = subprocess.run(
                ["bash", "-c", "find_profile_user() {" + script + "\n}\nfind_profile_user"],
                input=users, capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), expected)

    def test_profile_parser_ignores_shelter_and_secure_folder(self):
        script = self.content.split("find_profile_user() {", 1)[1].split("\n}\n", 1)[0]
        result = subprocess.run(
            ["bash", "-c", "find_profile_user() {" + script + "\n}\nfind_profile_user"],
            input="Users:\n  UserInfo{12:Work profile:1030} running\n"
                  "  UserInfo{150:Secure Folder:61010} running\n",
            capture_output=True, text=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")

    def test_init_reuses_existing_profile_before_create(self):
        init = self.content.split("cmd_init() {", 1)[1].split("\n}\n", 1)[0]
        self.assertLess(init.index("find_profile_user"), init.index("pm create-user"))
        self.assertIn("[Ii][Dd][[:space:]]+([0-9]+)", init)

    def test_backend_selection(self):
        self.assertIn("DPC_BACKEND", self.content)
        self.assertIn("adb", self.content)
        self.assertIn("rish", self.content)

    def test_dynamic_user_resolution(self):
        self.assertIn("pm list users", self.content)

    def test_subcommands(self):
        for sub in ("init", "install", "hide", "unhide", "status", "destroy"):
            self.assertIn(f"{sub})", self.content, f"dpc-ctl missing subcommand: {sub}")

    def test_command_details(self):
        self.assertIn("pm create-user --profileOf 0 --managed DevDPC", self.content)
        self.assertIn("install_staged_apk --user", self.content)
        self.assertIn("dpm set-profile-owner --user", self.content)
        self.assertIn("am start-user", self.content)
        self.assertIn("am broadcast --user", self.content)
        self.assertIn('RECEIVER="$PKG/.CommandReceiver"', self.content)
        self.assertIn("--es cmd", self.content)
        self.assertIn("--es pkg", self.content)
        self.assertIn("dpm list-owners", self.content)
        self.assertIn("pm list packages --user", self.content)
        self.assertIn("pm remove-user", self.content)


if __name__ == "__main__":
    unittest.main()
