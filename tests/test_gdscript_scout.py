"""Godot版の戦闘の「スカウト」が、仲間を1体だけ保存することを実Godotで確認します。"""

# {
#   責務: [test_gdscript_scout: スカウトの成功率・番の消費・保存の再試行・キー操作をprobeで検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT


# {
#   責務: [ScoutGodotTests: 一時領域のセーブで、実Godotのスカウトを検査します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real scout probes")
class ScoutGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [test_scout_recruits_exactly_one_member: probeを実行し、失敗一覧が空で成功率の表が得られることを確認します]
    #   処理: [
    #     1: Godotの取込みを行います
    #     2: probeを実行して結果を読み、成功率が弱らせるほど上がることも確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_scout_recruits_exactly_one_member(self):
        imported = subprocess.run(
            [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_SAVE_DIR=str(self.legacy),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
        )
        # 場面ごとに別のセーブ名を使うため、セーブ名の環境変数は引き継ぎません。
        environment.pop("KADOKA_GDSCRIPT_SAVE_NAME", None)
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_scout_probe.gd",
                "--",
                str(self.saves),
            ],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_SCOUT_RESULT=")]
        self.assertTrue(lines, result.stdout[-2000:] + result.stderr[-2000:])
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload["failures"], [])
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)
        self.assertTrue(payload["table"])
        for row in payload["table"]:
            self.assertEqual(row["rates"], sorted(row["rates"]), row)
        print("KADOKA_SCOUT_TABLE=" + json.dumps(payload["table"]))


if __name__ == "__main__":
    unittest.main()
