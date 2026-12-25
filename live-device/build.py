#!/usr/bin/env python3
"""Builds "MPC Element.amxd" (a Max for Live MIDI effect). Run: python3 build.py"""
import json, os, struct
here = os.path.dirname(os.path.abspath(__file__))
PRESETS = 16   # keep in step with PRESET_COUNT in mpc-element-panel.js
boxes, lines = [], []
def add(id, maxclass, ins, outs, rect, pres=None, **kw):
    b = dict(id=id, maxclass=maxclass, numinlets=ins, numoutlets=outs, patching_rect=[float(v) for v in rect], **kw)
    if outs: b.setdefault("outlettype", [""] * outs)
    if pres: b.update(presentation=1, presentation_rect=[float(v) for v in pres])
    boxes.append({"box": b})
def obj(id, text, ins, outs, x, y, **kw): add(id, "newobj", ins, outs, [x, y, 120, 22], text=text, **kw)
def wire(a, o, b, i=0): lines.append({"patchline": {"source": [a, o], "destination": [b, i]}})
def param(name, short, type, **kw):
    return {"saved_attribute_attributes": {"valueof": dict(parameter_longname=name, parameter_shortname=short, parameter_type=type, parameter_modmode=0, **kw)}}

obj("midiin", "midiin", 1, 1, 20, 20, outlettype=["int"]); obj("midiout", "midiout", 1, 0, 20, 60); wire("midiin", 0, "midiout")
PANEL = "mpc-element-panel.js"
add("panel", "v8ui", 1, 3, [20, 260, 486, 166], [116, 2, 486, 166], filename=PANEL, border=0, parameter_enable=0,
    textfile={"filename": PANEL, "flags": 0, "embed": 0, "autowatch": 0})
obj("thisdev", "live.thisdevice", 1, 3, 200, 20, outlettype=["bang", "int", "int"])
add("ready", "message", 2, 1, [200, 60, 50, 22], text="ready"); wire("thisdev", 0, "ready"); wire("ready", 0, "panel")
obj("metro", "metro 1000 @active 1", 2, 1, 340, 20, outlettype=["bang"])
add("tick", "message", 2, 1, [340, 60, 40, 22], text="tick"); wire("metro", 0, "tick"); wire("tick", 0, "panel")
LINK = "mpc-element-link.js"
obj("link", f"node.script {LINK} @autostart 1", 1, 2, 20, 460, saved_object_attributes={"autostart": 1, "defer": 0, "watch": 0},
    textfile={"filename": LINK, "flags": 0, "embed": 0, "autowatch": 0})
wire("panel", 0, "link"); wire("link", 0, "panel")

add("preset", "live.tab", 1, 3, [620, 20, 100, 72], [8, 20, 100, 72], outlettype=["", "", "float"], varname="Preset",
    num_lines_patching=4, num_lines_presentation=4, parameter_enable=1,
    **param("Preset", "Preset", 2, parameter_enum=[str(i + 1) for i in range(PRESETS)], parameter_mmax=PRESETS - 1, parameter_initial=[0], parameter_initial_enable=0,
            parameter_annotation_name="Preset", parameter_info="Switches between the sixteen saved configurations. Can be automated and mapped."))
obj("ppreset", "prepend preset", 1, 1, 620, 100); wire("preset", 0, "ppreset"); wire("ppreset", 0, "panel")
add("bright", "live.dial", 1, 2, [760, 20, 44, 48], [36, 104, 44, 48], outlettype=["", "float"], varname="Brightness", parameter_enable=1,
    **param("Brightness", "Bright", 1, parameter_mmin=0, parameter_mmax=100, parameter_unitstyle=5, parameter_initial=[100], parameter_initial_enable=1,
            parameter_annotation_name="Brightness", parameter_info="Scales the pad colours of every preset. Colours set to follow the hit force are not affected."))
obj("pbright", "prepend brightness", 1, 1, 760, 80); wire("bright", 0, "pbright"); wire("pbright", 0, "panel")
for id, t, r in (("l1", "MPC Element", [8, 3, 100, 16]),):
    add(id, "live.comment", 1, 0, [620, 140, 100, 18], r, text=t, textjustification=0)

obj("route", "route " + " ".join(map(str, range(PRESETS))), 1, PRESETS + 1, 160, 460); wire("panel", 1, "route")
for i in range(PRESETS):   # hidden parameters: the presets, saved with the Live set
    n = f"PresetData{i + 1}"
    obj(f"store{i}", f"pattr {n}", 1, 3, 160 + 130 * i, 500, varname=n, saved_object_attributes={"parameter_enable": 1},
        **param(n, n, 3, parameter_invisible=1))
    obj(f"recall{i}", f"prepend recall {i}", 1, 1, 160 + 130 * i, 540)
    wire("route", i, f"store{i}"); wire(f"store{i}", 0, f"recall{i}"); wire(f"recall{i}", 0, "panel"); wire("panel", 2, f"store{i}")

patcher = {"patcher": {"fileversion": 1, "appversion": {"major": 9, "minor": 1, "revision": 4, "architecture": "x64", "modernui": 1},
    "classnamespace": "box", "rect": [80.0, 100.0, 1250.0, 620.0], "openrect": [0.0, 0.0, 608.0, 169.0], "openinpresentation": 1,
    "default_fontsize": 10.0, "default_fontname": "Arial Bold", "devicewidth": 608.0, "title": "MPC Element",
    "description": "Colours, mappings and presets for the Akai MPC Element. Needs MPC Element Control running.",
    "boxes": boxes, "lines": lines, "dependency_cache": [], "latency": 0, "autosave": 0}}
data = json.dumps(patcher, indent=1).encode() + b"\n\0"
with open(os.path.join(here, "MPC Element.amxd"), "wb") as f:
    f.write(b"ampf" + struct.pack("<I", 4) + b"mmmm" + b"meta" + struct.pack("<II", 4, 0) + b"ptch" + struct.pack("<I", len(data)) + data)
print("Built MPC Element.amxd,", len(boxes), "objects")
