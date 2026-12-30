"""Reject duplicate authored keys before Godot/JSON parsers collapse them. No dependencies."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOKEN = re.compile(r'"(?:\\.|[^"\\])*"|[{}\[\]:]')


def json_pairs(pairs):
    out = {}
    for key, value in pairs:
        if key in out:
            raise ValueError(f"duplicate JSON key {key!r}")
        out[key] = value
    return out


def check_tres(text):
    # Only dictionary keys are considered; array order and quoted colons are preserved.
    tokens = TOKEN.findall(text)
    stack = []
    for index, token in enumerate(tokens):
        if token in ('{', '['):
            stack.append(set() if token == '{' else None)
        elif token in ('}', ']'):
            if stack:
                stack.pop()
        elif token.startswith('"') and stack and stack[-1] is not None and index + 1 < len(tokens) and tokens[index + 1] == ':':
            key = json.loads(token)
            if key in stack[-1]:
                raise ValueError(f"duplicate TRES dictionary key {key!r}")
            stack[-1].add(key)


def main():
    failures = []
    files = sorted((ROOT / 'data').rglob('*.tres')) + sorted((ROOT / 'data').rglob('*.json'))
    for path in files:
        try:
            text = path.read_text(encoding='utf-8-sig')
            if path.suffix == '.json':
                json.loads(text, object_pairs_hook=json_pairs)
            else:
                check_tres(text)
        except (ValueError, UnicodeError) as exc:
            failures.append(f'{path.relative_to(ROOT)}: {exc}')
    for name, run in [('JSON', lambda: json.loads('{"x":1,"x":2}', object_pairs_hook=json_pairs)), ('TRES', lambda: check_tres('values = {"x": 1, "x": 2}'))]:
        try:
            run()
            failures.append(f'{name} duplicate fixture was not rejected')
        except ValueError:
            print(f'PASS: {name} duplicate fixture rejected')
    print(f'{len(files)} source files; {len(failures)} failures')
    for failure in failures:
        print(failure)
    return bool(failures)


if __name__ == '__main__':
    raise SystemExit(main())
