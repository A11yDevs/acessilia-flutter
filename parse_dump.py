import xml.etree.ElementTree as ET

INPUT = r"C:\Users\fjhon\acessilia-flutter\acessilia_dump.xml"
OUTPUT = r"C:\Users\fjhon\acessilia-flutter\acessilia_tree.txt"

tree = ET.parse(INPUT)
root = tree.getroot()


def indent(elem, level=0):
    i = "\n" + level * "  "
    if len(elem):
        if not elem.text or not elem.text.strip():
            elem.text = i + "  "
        if not elem.tail or not elem.tail.strip():
            elem.tail = i
        for child in elem:
            indent(child, level + 1)
        if not elem.tail or not elem.tail.strip():
            elem.tail = i
    else:
        if level and (not elem.tail or not elem.tail.strip()):
            elem.tail = i


indent(root)

pretty = ET.tostring(root, encoding="unicode")
with open(OUTPUT, "w", encoding="utf-8") as f:
    f.write(pretty)

nodes = root.findall(".//node")
total = len(nodes)

text_nodes = []
interactive_nodes = []
hint_nodes = []

for n in nodes:
    a = n.attrib
    text = a.get("text", "") or ""
    desc = a.get("content-desc", "") or ""
    hint = a.get("hint", "") or ""
    if text.strip() or desc.strip():
        text_nodes.append(n)
    if hint.strip():
        hint_nodes.append(n)
    if a.get("clickable") == "true" or a.get("focusable") == "true" or a.get("scrollable") == "true":
        interactive_nodes.append(n)


def short(n):
    a = n.attrib
    return (
        f"<{n.tag} index={a.get('index','')} class={a.get('class','')} "
        f"text={a.get('text','')!r} content-desc={a.get('content-desc','')!r} "
        f"resource-id={a.get('resource-id','')} hint={a.get('hint','')} "
        f"clickable={a.get('clickable','')} focusable={a.get('focusable','')} "
        f"scrollable={a.get('scrollable','')} bounds={a.get('bounds','')}>"
    )


print("=== XML DUMP SUMMARY ===")
print(f"Total nodes: {total}")
print(f"\n--- Nodes with non-empty text or content-desc ({len(text_nodes)}) ---")
for n in text_nodes:
    print(short(n))
print(f"\n--- Clickable / Focusable / Scrollable nodes ({len(interactive_nodes)}) ---")
for n in interactive_nodes:
    print(short(n))
print(f"\n--- Nodes with hint ({len(hint_nodes)}) ---")
for n in hint_nodes:
    print(short(n))
