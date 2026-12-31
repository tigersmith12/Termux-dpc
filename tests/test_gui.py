"""Offline tests for the optional Termux:GUI dashboard helpers."""
import importlib.machinery
import importlib.util
from pathlib import Path
import unittest

path = Path(__file__).resolve().parents[1] / "dpc-gui"
loader = importlib.machinery.SourceFileLoader("dpc_gui", str(path))
spec = importlib.util.spec_from_loader(loader.name, loader)
gui = importlib.util.module_from_spec(spec)
loader.exec_module(gui)


class DashboardTests(unittest.TestCase):
    def test_dev_dpc_only(self):
        self.assertEqual(gui.profile_id("Users:\n UserInfo{13:DevDPC:1030} running\n"), "13")
        self.assertIsNone(gui.profile_id(" UserInfo{12:Work profile:1030}\n UserInfo{150:Secure Folder:61010}"))

    def test_processes_from_work_user_only(self):
        listing = ("USER PID NAME\nu0_a123 10 com.personal\n"
                   "u13_a40 11 com.example.work\nu13_a41 12 com.example.work:service\n"
                   "u150_a1 13 com.secure\n")
        self.assertEqual(gui.work_processes(listing, "13"),
                         ["com.example.work", "com.example.work:service"])

    def test_status_does_not_claim_owner_when_unknown(self):
        text = gui.format_status({"adb": False, "rish": True, "backend": "rish",
                                  "profile": "13", "owner": False, "error": "", "processes": []})
        self.assertIn("Profile owner: Not verified", text)
        self.assertIn("Shizuku / rish: Connected", text)


if __name__ == "__main__":
    unittest.main()
