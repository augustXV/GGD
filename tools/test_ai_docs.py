"""Offline checks using a temporary GGD layout and an isolated Git index."""
import io
import json
import os
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

import ai_docs as docs


class NotesTest(unittest.TestCase):
    def put(self, path, text=""):
        path = Path(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(tmp.name)
        self.put("AGENTS.md", "[Карта](doc/ai/PROJECT_MAP.md#карта)")
        self.put(docs.MAP, "# Карта\n| Склад, производство | [Ресурсы](economy.md) | economy |\n"
                 "| Стены | [База](base.md) | base |")
        self.put(docs.STATE)
        self.put(docs.PLANS / "README.md")
        self.put("doc/ai/base.md", "[Здание](../../scripts/house.gd)")
        self.put("doc/ai/economy.md", "[Склад](../../scripts/store.gd)\n`stock_test`")
        self.put("scripts/store.gd")
        self.put("scripts/house.gd")
        self.put("tests/stock_test.tscn")
        self.put("tools/dev_tests.json", json.dumps({
            "groups": ["economy", "base"], "tests": [
                {"id": "stock_test", "file": "res://tests/stock_test.tscn",
                 "groups": ["economy"], "quick": False, "headless": True}]}))
        self.put(docs.GRAPH, json.dumps({
            "nodes": [{"id": "scripts/store.gd"}, {"id": "scripts/house.gd"}],
            "links": [{"source": "scripts/store.gd", "target": "scripts/house.gd"}]}))

    def run_tool(self, *args, changed=()):
        out = io.StringIO()
        with patch("sys.argv", ["ai_docs.py", *args]), redirect_stdout(out), \
                patch.object(docs, "changes", return_value=set(changed)):
            code = docs.main()
        return code, out.getvalue()

    def test_routes(self):
        for topic in ("economy", "работа склада", "scripts\\store.gd", "stock_test"):
            with self.subTest(topic=topic):
                code, out = self.run_tool("context", "--skip-graph", "--topic", topic)
                self.assertEqual(code, 0)
                self.assertIn("economy.md", out.splitlines()[0])
                self.assertIn("scripts/house.gd", out)
                self.assertIn("Отдельно: stock_test", out)
        self.assertEqual(self.run_tool("context", "--skip-graph", "--topic", "xyz")[0], 1)

    def test_plan_and_changed(self):
        self.put("doc/ai-plan/repair/PLAN.md", "[Дом](../../ai/base.md)")
        self.put("doc/ai-plan/repair/TASKS.md", "- [ ] Исправить")
        code, out = self.run_tool("context", "--skip-graph", "--topic", "repair")
        self.assertEqual(code, 0)
        self.assertIn("TASKS.md", out)
        self.assertIn("base.md", out)
        code, out = self.run_tool("context", "--skip-graph", changed=["tests/stock_test.gd"])
        self.assertEqual(code, 0)
        self.assertIn("economy.md", out)

    def test_route_and_manifest_drift(self):
        self.put(docs.MAP, "| Стены | [База](base.md) | missing |")
        Path("tests/stock_test.tscn").unlink()
        code, out = self.run_tool("check")
        self.assertEqual(code, 1)
        self.assertIn("нет файла теста stock_test", out)
        self.assertIn("missing", out)

    def test_errors(self):
        self.assertEqual(self.run_tool("check", "--strict")[0], 0)
        self.put("AGENTS.md", "[X](missing.md) [Y](doc/ai/PROJECT_MAP.md#ошибка)\n"
                 "`gone_test`\n-Subsystem unknown\n-Subsystem base -Test stock_test")
        code, out = self.run_tool("check")
        self.assertEqual(code, 1)
        for msg in ("missing.md", "#ошибка", "gone_test", "unknown", "вне группы"):
            self.assertIn(msg, out)

    def test_warnings(self):
        self.put("doc/ai-plan/done.md", "- [x] Готово")
        self.put("doc/ai/orphan.md", "x" * 8200)
        code, out = self.run_tool("check", changed=["scripts/store.gd"])
        self.assertEqual(code, 0)
        for msg in ("done.md", "нет маршрута", "8 КиБ", "economy.md"):
            self.assertIn(msg, out)
        self.assertEqual(self.run_tool("check", "--strict")[0], 1)

    def test_git_paths(self):
        # Never inherit an outer repository's index when run from a Git hook.
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        with patch.dict(os.environ, env, clear=True):
            subprocess.run(["git", "init", "-q"], check=True)
            subprocess.run(["git", "add", "scripts/store.gd"], check=True)
            self.put("scripts/новый файл.gd", "new")
            subprocess.run(["git", "add", "-N", "scripts/новый файл.gd"], check=True)
            self.assertTrue({"scripts/store.gd", "scripts/новый файл.gd",
                             "scripts/house.gd"} <= docs.changes())


if __name__ == "__main__":
    unittest.main()
