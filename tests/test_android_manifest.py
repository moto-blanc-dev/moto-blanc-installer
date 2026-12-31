"""Exercise Android release selection with no network access or installation."""

from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import runpy
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
backend = runpy.run_path(str(ROOT / "backend/moto-blanc-install-backend"))
resolve = backend["resolve_android_image"]
BASE = backend["ANDROID_BASE"]


class AndroidManifestTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.catalog = Path(tmp.name) / "android.json"
        self.config = Path(tmp.name) / "config.json"
        manifest = json.loads((ROOT / "manifest.json").read_text())
        self.desktop = next(d for d in manifest["desktops"] if d["id"] == "robot-shell")
        name = "lineage-23.2-moto-blanc-vanilla-20261231.tar.zst"
        self.image = dict(id="vanilla", version="23.2-20261231", filename=name, url=BASE + name,
                          sha256="a" * 64, images={"system.img": "b" * 64, "vendor.img": "c" * 64})
        self.data = dict(schema_version=1, android_variants=[self.image])

    def dry_run(self, desktop):
        self.config.write_text(json.dumps(dict(dry_run=True, hostname="test", username="user",
                                               password="1234", desktop=desktop)))
        args = ["backend", "--manifest", str(ROOT / "manifest.json"), "--config", str(self.config),
                "--android-manifest", str(self.catalog)]
        with patch.object(sys, "argv", args), patch("time.sleep"), redirect_stdout(io.StringIO()):
            with patch("subprocess.run") as run, patch("subprocess.Popen") as popen:
                result = backend["main"]()
                run.assert_not_called()
                popen.assert_not_called()
                return result

    def test_only_robot_shell_needs_catalog(self):
        self.assertEqual(self.dry_run("kde"), 0)
        self.assertEqual(self.dry_run("gnome"), 0)
        with self.assertRaises(FileNotFoundError):
            self.dry_run("robot-shell")
        self.catalog.write_text(json.dumps(self.data))
        self.assertEqual(self.dry_run("robot-shell"), 0)

    @patch("subprocess.run")
    def test_cached_installer_metadata_cannot_override_release(self, run):
        self.desktop.pop("android_manifest_url")
        self.desktop["android_variants"] = [dict(id="vanilla", url="https://example.org", sha256="")]
        run.return_value.stdout = json.dumps(self.data).encode()
        self.assertEqual(resolve(self.desktop, "vanilla"), self.image)
        cmd = run.call_args.args[0]
        self.assertEqual(cmd[:2], ["curl", "--disable"])
        self.assertEqual(cmd[-1], BASE + "manifest.json")
        for flag in ("=https", "--max-time", "--max-filesize"):
            self.assertIn(flag, cmd)

    def test_invalid_releases(self):
        for changes in ({"filename": "../other"}, {"url": "https://example.org/image"},
                        {"version": "23.2-20260231"}, {"sha256": ""}, {"images": {}},
                        {"images": {"system.img": "a" * 64, "vendor.img": "bad"}}, {"id": "gapps"}):
            with self.subTest(changes=changes), patch.dict(self.image, changes):
                self.catalog.write_text(json.dumps(self.data))
                with self.assertRaises(ValueError):
                    resolve(self.desktop, "vanilla", self.catalog)
        self.data["android_variants"].append(self.image)
        self.catalog.write_text(json.dumps(self.data))
        with self.assertRaises(ValueError):
            self.dry_run("robot-shell")
