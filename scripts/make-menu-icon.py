#!/usr/bin/env python3
"""Create the monochrome menu bar variant from NoteMark-icon.svg geometry."""

import copy
import sys
import xml.etree.ElementTree as ET

SVG = "http://www.w3.org/2000/svg"
ET.register_namespace("", SVG)

source = ET.parse(sys.argv[1]).getroot()
menu = ET.Element(f"{{{SVG}}}svg", {
    "width": "1024", "height": "1024", "viewBox": "0 0 1024 1024", "fill": "none"
})

rectangles = {
    ("190", "405"), ("190", "509"), ("190", "613"),
    ("648", "522"), ("774", "522"), ("570", "595"), ("546", "705"),
}
card = next(element for element in source.iter(f"{{{SVG}}}rect")
            if element.get("x") == "100" and element.get("y") == "88"
            and element.get("width") == "824" and element.get("height") == "848")
outline = copy.deepcopy(card)
outline.attrib.update({"fill": "none", "stroke": "#000000", "stroke-width": "65"})
menu.append(outline)
ET.SubElement(menu, f"{{{SVG}}}rect", {
    "x": "100", "y": "285", "width": "824", "height": "42", "fill": "#000000"
})

found = set()
for element in source.iter(f"{{{SVG}}}rect"):
    key = (element.get("x"), element.get("y"))
    if key in rectangles:
        mark = copy.deepcopy(element)
        mark.set("fill", "#000000")
        menu.append(mark)
        found.add(key)

if found != rectangles:
    raise SystemExit(f"SVG icon geometry changed; missing menu shapes: {rectangles - found}")

ET.ElementTree(menu).write(sys.argv[2], encoding="utf-8", xml_declaration=True)
