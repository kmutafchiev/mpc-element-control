"""Checks the built "MPC Element.amxd": file format, wiring, parameters, and that it matches build.py."""
import json, os, re, shutil, struct, subprocess, sys, tempfile, unittest
DEV = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "live-device")
class Device(unittest.TestCase):
    @classmethod
    def setUpClass(c):
        c.raw = open(os.path.join(DEV, "MPC Element.amxd"), "rb").read()
        c.p = json.loads(c.raw[32:].rstrip(b"\0"))["patcher"]
        c.box = {b["box"]["id"]: b["box"] for b in c.p["boxes"]}
        c.js = open(os.path.join(DEV, "mpc-element-panel.js")).read()
        c.par = {i: b["saved_attribute_attributes"]["valueof"] for i, b in c.box.items() if "saved_attribute_attributes" in b}
    def test_header(self):
        self.assertEqual(self.raw[:28], b"ampf" + struct.pack("<I", 4) + b"mmmm" + b"meta" + struct.pack("<II", 4, 0) + b"ptch")
        self.assertEqual(struct.unpack("<I", self.raw[28:32])[0], len(self.raw) - 32)
    def test_up_to_date(self):
        with tempfile.TemporaryDirectory() as d:
            shutil.copy(os.path.join(DEV, "build.py"), d); subprocess.run([sys.executable, d + "/build.py"], check=True, capture_output=True)
            self.assertEqual(open(d + "/MPC Element.amxd", "rb").read(), self.raw, "run: python3 live-device/build.py")
    def test_wires(self):
        self.assertEqual(len(self.box), len(self.p["boxes"]), "duplicate ids")
        for l in self.p["lines"]:
            (a, o), (b, i) = l["patchline"]["source"], l["patchline"]["destination"]
            self.assertLess(o, self.box[a]["numoutlets"]); self.assertLess(i, self.box[b]["numinlets"])
    def test_panel(self):
        self.assertTrue(os.path.exists(os.path.join(DEV, self.box["panel"]["filename"])))
        self.assertEqual(int(re.search(r"^outlets = (\d+)", self.js, re.M)[1]), self.box["panel"]["numoutlets"])
    def test_engine(self):
        self.assertEqual(self.box["panel"]["maxclass"], "v8ui", "the panel script needs Max 9's modern engine")
        self.assertEqual(self.box["panel"]["textfile"]["filename"], self.box["panel"]["filename"])
        # Max calls these by name, and finds only ordinary functions.
        for name in re.search(r"/\* exported (.*?) \*/", self.js, re.S)[1].replace("\n", " ").split(","):
            self.assertRegex(self.js, rf"(?m)^function {name.strip()}\(")
    def test_presets(self):
        n = int(re.search(r"PRESET_COUNT = (\d+)", self.js)[1])
        self.assertEqual(self.par["preset"]["parameter_enum"], [str(i + 1) for i in range(n)])
        self.assertEqual([self.par[f"store{i}"]["parameter_longname"] for i in range(n)], [f"PresetData{i+1}" for i in range(n)])
        self.assertNotIn(f"store{n}", self.box)
    def test_automation(self):
        shown = {i for i, p in self.par.items() if not p.get("parameter_invisible")}
        self.assertEqual(shown, {"preset", "bright"}, "only Preset and Brightness can be automated")
    def test_ports(self):
        app = open(os.path.join(DEV, "..", "app", "MPCPanelServer.m")).read()
        link = open(os.path.join(DEV, "mpc-element-link.js")).read()
        self.assertEqual(re.search(r"APP_PORT\) \|\| (\d+)", link)[1], re.search(r"kServerPort = (\d+)", app)[1])
        self.assertEqual(re.search(r"PANEL_PORT\) \|\| (\d+)", link)[1], re.search(r"kPanelPort = (\d+)", app)[1])
    def test_link(self):
        self.assertTrue(os.path.exists(os.path.join(DEV, self.box["link"]["textfile"]["filename"])))
        for b in self.box.values(): self.assertNotRegex(b.get("text", ""), "udp", "Max's udpreceive listens to the whole network")
    def test_layout(self):
        for b in self.box.values():
            if b.get("presentation"):
                x, y, w, h = b["presentation_rect"]; self.assertLessEqual(x + w, self.p["devicewidth"]); self.assertLessEqual(y + h, 169)
unittest.main(verbosity=0)
