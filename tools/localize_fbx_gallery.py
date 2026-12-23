"""Localize the pinned FbxModelViewer RibbonX sample, not user-supplied imports.

First convert the original MFC resource with MfcRibbonToRibbonX --show-contexts.
"""
import argparse
import hashlib
from pathlib import Path
import xml.etree.ElementTree as ET

RAW_SHA = "45c256efdae22972fce970cd4d2cdbcbc927643d161c8d015d3847e20da54835"
NS = "http://schemas.microsoft.com/office/2009/07/customui"
# Keys are stable converter IDs. Only these text attributes are replaced;
# keytips, callbacks, image names, source tags and values are left intact.
LABELS = {
    "mfc_c1": "Home", "mfc_c1_p1": "Clipboard", "mfc_c1_p1_e1": "Paste",
    "mfc_c1_p1_e2": "Cut", "mfc_c1_p1_e3": "Copy", "mfc_c1_p1_e4": "Select all",
    "mfc_c1_p2": "View", "mfc_c1_p2_e1": "Status bar", "mfc_c1_p2_e2": "Caption bar",
    "mfc_c1_p3": "General settings", "mfc_c1_p3_e1": "Show coordinate axes",
    "mfc_c1_p3_e2": "Background color",
    "mfc_c2": "Panes", "mfc_c2_p1": "Panes", "mfc_c2_p1_e1": "Materials pane",
    "mfc_c2_p1_e2": "Files pane", "mfc_c2_p1_e3": "Properties pane",
    "mfc_c2_p1_e4": "Output pane",
    "mfc_c3": "Effects", "mfc_c3_p1": "Toon shader", "mfc_c3_p1_e1": "Toon shading",
    "mfc_c3_p1_e2": "Toon ink", "mfc_c3_p2": "Post-processing",
    "mfc_c3_p2_e1": "Image-based fur", "mfc_c3_p2_e2": "Bloom",
    "mfc_c3_p3": "Environment mapping", "mfc_c3_p3_e1": "Map image",
    "mfc_c3_p3_e2": "Effect", "mfc_c3_p3_e2_i1": "None",
    "mfc_c3_p3_e2_i2": "Reflection", "mfc_c3_p3_e2_i3": "Refraction",
    "mfc_c3_p3_e2_i4": "Fresnel reflection and refraction",
    "mfc_c4": "Animation", "mfc_c4_p1": "Model animation", "mfc_c4_p1_e1": "Play",
    "mfc_c4_p1_e2": "Stop", "mfc_c4_p1_e3": "Track", "mfc_c4_p1_e4": "Load script",
    "mfc_c4_p2": "UI animation", "mfc_c4_p2_e1": "Launch projectile",
    "mfc_c4_p3": "Wavefront simulation", "mfc_c4_p3_e1": "Show wavefront",
    "mfc_aux_t1": "Style", "mfc_aux_t1_e1": "Office 2007 (Blue)",
    "mfc_aux_t1_e2": "Office 2007 (Black)", "mfc_aux_t1_e3": "Office 2007 (Silver)",
    "mfc_aux_t1_e4": "Office 2007 (Aqua)", "mfc_aux_file": "File",
    "mfc_aux_file_page": "File", "mfc_aux_f1": "New", "mfc_aux_f2": "Open...",
    "mfc_aux_f3": "Save", "mfc_aux_f4": "Save as...", "mfc_aux_f5": "Print",
    "mfc_aux_f5_action": "Print", "mfc_aux_f5_menu": "Print",
    "mfc_aux_f5_e1": "Preview and print the document", "mfc_aux_f5_e2": "Quick print",
    "mfc_aux_f5_e3": "Print preview", "mfc_aux_f5_e4": "Print settings",
    "mfc_aux_f7": "Close", "mfc_aux_f8": "Exit application",
}
EXTRA = {("mfc_c1_p3_e2", "otherLabel"): "Other...",
         ("mfc_aux_file_page", "recentLabel"): "Recent documents"}


def project(wire: bytes) -> bytes:
    if hashlib.sha256(wire).hexdigest() != RAW_SHA:
        raise ValueError("Expected the pinned FbxModelViewer --show-contexts conversion; review new inputs before translating")
    root = ET.fromstring(wire)
    nodes = {n.attrib["id"]: n for n in root.iter() if "id" in n.attrib}
    fields = {(key, "label"): value for key, value in LABELS.items()}
    fields.update(EXTRA)
    for (ident, attr), english in fields.items():
        if ident not in nodes or attr not in nodes[ident].attrib:
            raise ValueError(f"Unknown caption: {ident}/{attr}")
        nodes[ident].set(attr, english)
    ET.register_namespace("", NS)
    return ET.tostring(root, encoding="utf-8", xml_declaration=True) + b"\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path, help="unmodified output of MfcRibbonToRibbonX --show-contexts")
    parser.add_argument("output", type=Path, help="English XML used by the sample gallery")
    args = parser.parse_args()
    if args.input.resolve() == args.output.resolve():
        parser.error("Use a separate output; do not overwrite the converter evidence.")
    try:
        wire = project(args.input.read_bytes())
    except (OSError, ValueError) as e:
        parser.exit(2, f"{e}\n")
    args.output.write_bytes(wire)
