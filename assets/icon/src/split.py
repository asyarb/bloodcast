import sys
import xml.etree.ElementTree as ET

NS = "http://www.w3.org/2000/svg"
ET.register_namespace("", NS)
if len(sys.argv) != 3:
    sys.exit("usage: split.py <master.svg> <folder for one SVG per layer>")
master, out = sys.argv[1:]
LAYERS_BACK_TO_FRONT = ("glow", "bar", "drop", "caret")
for name in LAYERS_BACK_TO_FRONT:
    root = ET.parse(master).getroot()
    groups = {g.get("id"): g for g in root.findall(f"{{{NS}}}g")}
    for gid, g in groups.items():
        if gid != name:
            root.remove(g)
    used = ET.tostring(groups[name], encoding="unicode")
    defs = root.find(f"{{{NS}}}defs")
    for d in list(defs):
        if f"#{d.get('id')})" not in used:
            defs.remove(d)
    ET.ElementTree(root).write(f"{out}/{name}.svg", encoding="utf-8")
