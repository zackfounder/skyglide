"""The release tools, without a build, a real certificate or Apple's servers."""
import os, plistlib, re, shutil, struct, subprocess, sys, tempfile, unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import dmg_layout as dl

def plist(**env): return subprocess.run([ROOT / "scripts/plist.sh"], capture_output=True, env={"PATH": "/usr/bin:/bin", **env})
class Identity(unittest.TestCase):
    def test_the_makers_copy_is_byte_for_byte_the_same(self):
        self.assertEqual(plist().stdout, (Path(__file__).parent / "data/maker-Info.plist").read_bytes())
        p = plistlib.loads(plist().stdout); self.assertEqual(p["CFBundleIdentifier"], "local.glide.mac"); self.assertNotIn("SkyglideEdition", p)
        self.assertEqual(p["CFBundleShortVersionString"], (ROOT / "VERSION").read_text().strip())
        make = (ROOT / "scripts/make-app.sh").read_text(); self.assertIn("env -u ID -u SHORT -u EDITION BUILD=", make); self.assertIn('COMMIT="$(scripts/commit.sh)"', make)
        self.assertIn("scripts/make-app.sh", (ROOT / "scripts/install.sh").read_text())
    def test_the_commit(self):
        self.assertEqual(plistlib.loads(plist(COMMIT="1dce600+").stdout)["SkyglideCommit"], "1dce600+"); self.assertNotIn("SkyglideCommit", plistlib.loads(plist().stdout))
        p = plistlib.loads(plist(EDITION="public", COMMIT="1dce600").stdout); self.assertEqual((p["SkyglideCommit"], p["SkyglideEdition"]), ("1dce600", "public"))
        self.assertRegex(subprocess.run([ROOT / "scripts/commit.sh"], capture_output=True, text=True).stdout, r"^[0-9a-f]{7,12}\+?\n$")
    def test_the_public_copy(self):
        p = plistlib.loads(plist(EDITION="public", ID="app.example", SHORT="1.2.3", BUILD="7").stdout)
        self.assertEqual((p["CFBundleIdentifier"], p["CFBundleShortVersionString"], p["CFBundleVersion"], p["SkyglideEdition"], p["SkyglideFolder"]), ("app.example", "1.2.3", "7", "public", "Skyglide"))
        for bad in ({"ID": "a<b"}, {"SHORT": "1.x"}, {"BUILD": "x"}, {"COMMIT": "a<b"}, {"COMMIT": "zz"}): self.assertNotEqual(plist(**bad).returncode, 0)
    def test_only_the_microphone_the_calendar_and_the_question_to_mail_are_exceptions(self):
        self.assertEqual(plistlib.loads((ROOT / "Resources/Skyglide.entitlements").read_bytes()), {f"com.apple.security.{k}": True for k in ("device.audio-input", "personal-information.calendars", "automation.apple-events")})
        self.assertEqual([f.name for f in (ROOT / "Sources").rglob("*.swift") if re.search(r"NSAppleScript|NSAppleEventDescriptor", f.read_text())], ["Day.swift"], "Apple events are only for the count of unread mail")

class Stops(unittest.TestCase):
    """With stand-ins for security, xcrun, swift and git, in a copy of the scripts."""
    def go(self, *args, identity="", notary=1, dirty="", **env):
        d = Path(tempfile.mkdtemp()); self.addCleanup(shutil.rmtree, d); (d / "bin").mkdir(); (d / "scripts").mkdir()
        for f in ("release.sh", "plist.sh"): shutil.copy(ROOT / "scripts" / f, d / "scripts")
        (d / "VERSION").write_text("9.9.9\n")
        for n, body in {"security": f"echo '{identity}'", "xcrun": f"exit {notary}", "swift": "touch built; exit 9", "git": f'case "$1" in rev-list) echo 5;; status) printf "%s" "{dirty}";; esac'}.items():
            p = d / "bin" / n; p.write_text("#!/bin/sh\n" + body + "\n"); p.chmod(0o755)
        r = subprocess.run([d / "scripts/release.sh", *args], capture_output=True, text=True, cwd=d, env={"PATH": f"{d}/bin:/usr/bin:/bin:/usr/sbin", "HOME": str(d), **env}); return r, (d / "built").exists()
    ID = '  1) 0123ABCD "Developer ID Application: Someone (TEAM)"'
    def test_no_certificate(self):
        for i in ("     0 valid identities found", '  1) 0123 "Apple Development: x"'):
            r, built = self.go(identity=i); self.assertEqual(r.returncode, 3); self.assertIn("developer.apple.com/programs/enroll", r.stdout); self.assertIn("--test", r.stdout); self.assertFalse(built)
    def test_no_notary_profile(self):
        r, built = self.go(identity=self.ID, SKYGLIDE_NOTARY_PROFILE="mine"); self.assertEqual(r.returncode, 4); self.assertIn('store-credentials "mine"', r.stdout); self.assertFalse(built)
    def test_open_changes(self):
        r, built = self.go(identity=self.ID, notary=0, dirty=" M x"); self.assertEqual(r.returncode, 5); self.assertFalse(built)
    def test_all_there_goes_on_to_the_build(self): self.assertTrue(self.go(identity=self.ID, notary=0)[1])
    def test_wrong_words(self):
        self.assertEqual(self.go("--publish")[0].returncode, 2); self.assertEqual(self.go("--test", SKYGLIDE_ID="local.glide.mac")[0].returncode, 2)
    def test_a_test_image_is_named_so(self):
        s = (ROOT / "scripts/release.sh").read_text(); self.assertIn('NAME="Skyglide-$V-UNSIGNED-TEST"', s)
        for w in ("rsync", "curl", "scp ", "gh ", "git push", "/Applications/Skyglide"): self.assertNotIn(w, s)
        self.assertFalse(re.search(r'rm -\w+ "\$[A-Z]', s), "a removal must stop when its variable is empty")

class Layout(unittest.TestCase):
    def test_what_is_written_can_be_read_back(self):
        r = [dl.record("b.app", b"Iloc", b"blob", b"x" * 16), dl.record(".", b"vSrn", b"long", struct.pack(">I", 1)), dl.record("Aé", b"Iloc", b"blob", b"y" * 16)]
        self.assertEqual([(n, c) for n, c, _ in dl.read(dl.store(r))], [(".", b"vSrn"), ("Aé", b"Iloc"), ("b.app", b"Iloc")])
        with self.assertRaises(ValueError): dl.store([dl.record("a", b"icvp", b"blob", b"z" * 5000)])
    def test_the_reference_to_the_picture_does_not_name_the_builder(self):
        raw = bytes(150) + struct.pack(">hH", 18, 3) + b"/a\0\0" + struct.pack(">hH", 20, 4) + b"HOME" + struct.pack(">hH", -1, 0); raw = raw[:4] + struct.pack(">HH", len(raw), 2) + raw[8:]
        t = dl.tidy(raw); self.assertNotIn(b"HOME", t); self.assertIn(b"/a", t); self.assertEqual(struct.unpack(">H", t[4:6])[0], len(t))

class Words(unittest.TestCase):
    """What other people read must fit the code, and name nobody."""
    FILES = ["PRIVACY.md", "LICENCES.md", "docs/GUIDE.md", "docs/GUIDE.fr.md"]
    def test_plain_and_without_the_maker(self):
        for f in self.FILES:
            t = (ROOT / f).read_text(); self.assertNotRegex(t, "[\u2014\u2013]", f); self.assertNotRegex(t, r"(?i)years old|\bans\b|/Users/|@[a-z]+\.[a-z]", f)
            for w in filter(lambda w: len(w) > 3, re.split(r"\W+", os.popen("id -F").read()) + [os.path.basename(os.path.expanduser("~"))]): self.assertNotIn(w.lower(), t.lower(), f)
    def test_the_facts_are_in_the_code(self):
        src = "\n".join(p.read_text() for p in (ROOT / "Sources").rglob("*.swift")); priv = (ROOT / "PRIVACY.md").read_text()
        for f in re.findall(r"^\| `([\w./-]+)`", priv, re.M): self.assertIn(f.strip("/"), src, f)
        self.assertIn("all.count > 500", src); self.assertIn('"DISABLE_TELEMETRY": "1", "DISABLE_ERROR_REPORTING": "1"', src)
        self.assertIn("| $0.0071 |", (ROOT / "results/MODELS.md").read_text()); self.assertIn("$0.0071", (ROOT / "docs/GUIDE.md").read_text())
        self.assertNotIn(".package(", (ROOT / "Package.swift").read_text(), "a package needs its licence in LICENCES.md")
if __name__ == "__main__": unittest.main()
