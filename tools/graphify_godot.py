"""Build a local Graphify index for Godot resources. No game code is executed."""
import re
import subprocess
import sys
from pathlib import Path

import networkx as nx
from graphify.cluster import cluster
from graphify.export import to_json

root = Path(__file__).resolve().parents[1]
out = root / ".godot" / "graphify-out"
out.mkdir(parents=True, exist_ok=True)
sources = {"project.godot": (root / "project.godot").read_text("utf-8-sig")}
for folder in ("scripts", "scenes", "data", "tests"):
    for file in sorted((root / folder).rglob("*")):
        if file.suffix in (".gd", ".tscn", ".tres"):
            sources[file.relative_to(root).as_posix()] = file.read_text("utf-8-sig")

names = dict(re.findall(r'^(\w+)="\*res://([^"]+)"', sources["project.godot"], re.M))
graph = nx.DiGraph()
for path, source in sources.items():
    match = re.search(r"^class_name\s+(\w+)", source, re.M)
    if match:
        names[match[1]] = path
    label = match[1] if match else Path(path).name
    graph.add_node(path, label=label, file_type="code", source_file=path)

def connect(src, dst, relation, line):
    if dst in graph and dst != src and not graph.has_edge(src, dst):
        graph.add_edge(src, dst, relation=relation, confidence="EXTRACTED",
                       source_file=src, source_location=f"L{line}", weight=1.0)

for path, source in sources.items():
    for number, line in enumerate(source.splitlines(), 1):
        if line.lstrip().startswith(("#", ";")):
            continue
        for ref in re.findall(r'''["']res://([^"']+)["']''', line):
            connect(path, ref, "resource", number)
        if not path.endswith(".gd"):
            continue
        code = re.sub(r'''".*?"|'.*?'|#.*''', "", line)
        for name in re.findall(r"\b[A-Z]\w*\b", code):
            if name in names:
                connect(path, names[name], "references", number)
        method = re.match(r"^(?:static )?func\s+(\w+)\(", code)
        if method:
            key = path + "::" + method[1]
            graph.add_node(key, label=graph.nodes[path]["label"] + "." + method[1],
                           file_type="code", source_file=path, source_location=f"L{number}")
            connect(path, key, "defines", number)

target = out / "graph.json"
to_json(graph, cluster(graph), str(target), force=True)
cli = Path(sys.executable).with_name("graphify.exe")
if not cli.exists():
    cli = Path(sys.executable).parent / "Scripts" / "graphify.exe"
subprocess.run([str(cli), "export", "html",
                "--graph", str(target)], cwd=out.parent, check=True)
print(f"{len(sources)} files, {len(graph)} nodes, {graph.number_of_edges()} links")

