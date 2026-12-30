"""Route GGD tasks and check local AI notes. Run from the repository root."""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote

AI = Path("doc/ai")
PLANS = Path("doc/ai-plan")
MAP = AI / "PROJECT_MAP.md"
STATE = AI / "CURRENT_STATE.md"
GRAPH = Path(".godot/graphify-out/graph.json")
LINK = re.compile(r"\[([^\]]*)\]\(([^)]+)\)")
SOURCE = ("scripts/", "scenes/", "data/", "tests/", "tools/")


def read(path):
    return path.read_text(encoding="utf-8-sig")


def local(path, url):
    target = path.parent / unquote(url) if url else path
    return target.resolve().relative_to(Path.cwd().resolve()).as_posix()


def links(path, text):
    for _, url in LINK.findall(text):
        if re.match(r"\w+:", url):
            continue
        name, _, anchor = url.partition("#")
        try:
            yield local(path, name), unquote(anchor)
        except ValueError:
            yield url, None


def changes():
    def git(command, *args):
        data = subprocess.check_output(["git", command, "-z", *args, "--"],
                                       stderr=subprocess.PIPE)
        return set(data.decode("utf-8").split("\0")) - {""}

    return (git("diff", "--name-only", "--no-renames") |
            git("diff", "--cached", "--name-only", "--no-renames") |
            git("ls-files", "--others", "--exclude-standard"))


def test_ids(text, tests):
    ids = set(re.findall(r"-Test\s+([\w-]+)", text))
    # Several runner IDs can share one scene (e.g. the economy scenarios).
    scenes = {Path(p).stem for p in re.findall(r"tests/([\w-]+\.(?:gd|tscn))\b", text)}
    ids.update(tid for tid, t in tests.items() if Path(t["file"]).stem in scenes)
    for token in re.findall(r"`([\w-]+)`", text):
        if token in tests or re.fullmatch(r"\w+_(?:test|probe|check)", token):
            ids.add(token)
    return ids


def index():
    manifest = json.loads(read(Path("tools/dev_tests.json")))
    tests = {t["id"]: t for t in manifest["tests"]}
    if len(tests) != len(manifest["tests"]):
        raise ValueError("Повтор ID в tools/dev_tests.json")
    groups = set(manifest["groups"])
    pages = {p: read(p) for p in [Path("AGENTS.md"), *sorted(AI.rglob("*.md")),
                                  *sorted(PLANS.rglob("*.md"))]}
    routes = {}
    for line in pages[MAP].splitlines():
        if not line.startswith("|"):
            continue
        cells = line.strip("|").split("|")
        if not LINK.search(line):
            continue
        if len(cells) != 3 or not LINK.search(cells[1]) or not cells[2].strip():
            raise ValueError(f"{MAP}: проверь строку {line}")
        title, note, quick = map(str.strip, cells)
        target = next(links(MAP, note), (None, None))[0]
        if not target:
            continue
        if target in routes:
            raise ValueError(f"{MAP}: повтор маршрута {target}")
        path = Path(target)
        body = pages.get(path, "")
        refs = list(dict.fromkeys(x for x, _ in links(path, body) if x.startswith(SOURCE)))
        ids = test_ids(body, tests)
        test_paths = {tests[t]["file"].removeprefix("res://") for t in ids if t in tests}
        test_paths.update(Path(f).with_suffix(".gd").as_posix() for f in list(test_paths)
                          if f.endswith(".tscn"))
        routes[target] = dict(title=title, quick=quick, label=LINK.search(note)[1],
                              refs=refs, ids=ids, sources=set(refs) | test_paths, body=body)
    return pages, routes, tests, groups


def words(s):
    return set(re.findall(r"[a-zа-я0-9]+", s.casefold().replace("ё", "е")))


def related(routes, files):
    return {name for name, row in routes.items() if files.intersection(row["sources"])}


def headings(text):
    for title in re.findall(r"^#{1,6}\s+(.+)$", text, re.M):
        yield re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-")


def check(pages, routes, tests, groups, changed):
    errors, warnings = [], []
    if not routes:
        errors.append(f"{MAP}: нет маршрутов")
    for tid, test in tests.items():
        if not set(test["groups"]) <= groups:
            errors.append(f"{tid}: неизвестная группа в манифесте")
    for required in (STATE, PLANS / "README.md"):
        if required not in pages:
            errors.append(f"Нет {required}")
    for path, body in pages.items():
        name = path.as_posix()
        for target, anchor in links(path, body):
            dest = Path(target)
            if anchor is None or not dest.exists():
                errors.append(f"{name} -> {target}")
            elif anchor and dest.suffix == ".md" and anchor not in headings(read(dest)):
                errors.append(f"{name} -> {target}#{anchor}")
        if len(body.encode()) > 8192 and path.is_relative_to(AI):
            warnings.append(f"{name}: больше 8 КиБ, проверь размер разделов")
        if path.is_relative_to(PLANS) and path.name != "README.md":
            boxes = re.findall(r"^\s*[-*] \[([ xX])\]", body, re.M)
            if boxes and " " not in boxes:
                warnings.append(f"{name}: все шаги отмечены, проверь закрытие плана")
        if path.is_relative_to(AI) and path not in (MAP, STATE) and name not in routes:
            # A short redirect to a mapped page is kept for old bookmarks.
            if len(body.splitlines()) > 3 or not any(t in routes for t, _ in links(path, body)):
                warnings.append(f"{name}: нет маршрута в {MAP}")
        for tid in sorted(test_ids(body, tests)):
            if tid not in tests:
                errors.append(f"{name}: неизвестный тест {tid}")
            elif not Path(tests[tid]["file"].removeprefix("res://")).is_file():
                errors.append(f"{name}: нет файла теста {tid}")
        for group in re.findall(r"-Subsystem\s+([\w-]+)", body):
            if group not in groups | {"all"}:
                errors.append(f"{name}: неизвестная группа {group}")
        for line in re.split(r"[`\n]", body):
            group = re.search(r"-Subsystem\s+(\w+)", line)
            test = re.search(r"-Test\s+(\w+)", line)
            if group and test and test[1] in tests and group[1] != "all":
                if group[1] not in tests[test[1]]["groups"]:
                    errors.append(f"{name}: {test[1]} вне группы {group[1]}")
    for name, row in routes.items():
        if Path(name) not in pages:
            errors.append(f"{MAP}: нет памятки {name}")
        for group in re.findall(r"[a-zA-Z_0-9]+", row["quick"]):
            if group not in groups:
                errors.append(f"{MAP}: {name} неизвестная группа {group}")
    for name in sorted(related(routes, changed) - changed):
        warnings.append(f"{name}: изменены связанные файлы, сверь правила")
    for label, issues in (("ERROR", errors), ("WARN", warnings)):
        for issue in issues:
            print(label, issue)
    print(f"Проверено страниц {len(pages)}, маршрутов {len(routes)}, "
          f"ошибок {len(errors)}, предупреждений {len(warnings)}")
    return errors, warnings

def context(pages, routes, tests, topic, changed, graph):
    query = topic.replace("\\", "/").removeprefix("./").casefold()
    terms = words(query) - {"и", "в", "на", "для", "с", "по", "при", "из", "не"}
    plans = {}
    for path, body in pages.items():
        if path.is_relative_to(PLANS) and path.name != "README.md":
            plan = path.relative_to(PLANS).parts[0].removesuffix(".md")
            plans.setdefault(plan, []).append((path, body))
    selected = {k for k, entries in plans.items() if query and
                (query in (k.casefold(), f"doc/ai-plan/{k.casefold()}") or
                 any(query == p.as_posix().casefold() for p, _ in entries))}
    files = {f for f in changed if f.startswith(SOURCE)}
    if not files:
        files.update(changed)
    for name in selected:
        for path, body in plans[name]:
            files.update(t for t, _ in links(path, body))
    nodes = {n["id"] for n in graph["nodes"] if "::" not in n["id"]}
    if query:
        files.update(n for n in nodes if query in (n.casefold(), Path(n).name.casefold()))
        if query in tests:
            files.add(tests[query]["file"].removeprefix("res://"))
    neighbors = {}
    for edge in graph["links"]:
        a, b = edge["source"], edge["target"]
        if a in nodes and b in nodes:
            neighbors.setdefault(a, set()).add(b)
            neighbors.setdefault(b, set()).add(a)
    adjacent = set().union(*(neighbors.get(f, set()) for f in files)) - files

    def score(name):
        row = routes[name]
        title = words(row["title"] + " " + row["label"] + " " + Path(name).stem)
        refs = row["sources"]
        exact = {name.casefold(), Path(name).stem.casefold(), row["label"].casefold(),
                 *row["ids"], *(r.casefold() for r in refs),
                 *(Path(r).name.casefold() for r in refs)}
        if name in files or query in exact:
            return 1000
        hits = sum(10 if w in title else 6 if len(w) >= 5 and
                   any(t.startswith(w[:5]) for t in title) else 0 for w in terms)
        body_hits = len(terms & words(row["body"]))
        return 50 * len(refs & files) + hits + min(body_hits, 4) + min(len(refs & adjacent), 3)

    ranking = sorted(((score(n), n) for n in routes), key=lambda x: -x[0])
    best = [n for s, n in ranking if s and s >= min(ranking[0][0] / 2, 50)]
    for key, entries in plans.items():
        if key in selected or terms & words(key) or any(
                t in best[:3] for p, body in entries for t, _ in links(p, body)):
            print("План:", ", ".join(p.as_posix() for p, _ in entries))
    if not best:
        print("Нет подходящей памятки. См. doc/ai/PROJECT_MAP.md или -List.")
        return 0 if selected else 1
    for name in best[:3]:
        row = routes[name]
        print(f"{name} | {row['title']} | Quick: {row['quick']}")
    row = routes[best[0]]
    refs = sorted(row["refs"], key=lambda r: (r not in files, r not in adjacent))
    if refs:
        print("Вход:", ", ".join(refs[:4]))
    focus = next((r for r in refs if r in files), min(nodes & files, default=None))
    focus = focus or next((r for r in refs if r in nodes), None)
    if focus and neighbors.get(focus):
        near = sorted(neighbors[focus], key=lambda r: (r not in refs, r))
        print(f"Связи {focus}:", ", ".join(near[:4]))
    for quick, label in ((True, "В Quick"), (False, "Отдельно")):
        ids = sorted(t + (" (GPU)" if not tests[t]["headless"] else "")
                     for t in row["ids"] if t in tests and tests[t]["quick"] == quick)
        if ids:
            print(label + ":", ", ".join(ids))
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("context", "check"))
    parser.add_argument("--topic", default="")
    for flag in ("list", "changed", "skip-graph", "strict"):
        parser.add_argument("--" + flag, action="store_true")
    args = parser.parse_args()
    pages, routes, tests, groups = index()
    if args.action == "check":
        errors, warnings = check(pages, routes, tests, groups, changes())
        return int(bool(errors or (args.strict and warnings)))
    if args.list:
        for path, row in routes.items():
            print(path, "-", row["title"])
        return 0
    if not args.skip_graph:
        subprocess.run([sys.executable, "tools/graphify_godot.py"], check=True,
                       stdout=subprocess.DEVNULL)
    changed = changes() if args.changed or not args.topic else set()
    if not changed and not args.topic:
        print("Нет изменений Git. Выбери тему через -Topic или -List.")
        return 0
    return context(pages, routes, tests, args.topic, changed, json.loads(read(GRAPH)))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as error:
        sys.exit(f"ERROR: {error} {(error.stderr or b'').decode(errors='replace')}")
    except (OSError, ValueError, KeyError) as error:
        sys.exit(f"ERROR: {error}")
