"""Godot版の戦闘の「にげる」が、成否に応じて戦闘を止めることを実Godotで確認します。"""

# {
#   責務: [test_gdscript_battle_escape: にげるの成否・手番・予約・コマンドの並びをprobeで検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest

from kadoka_quest.data.savedata import SaveDataManager

import test_gdscript_roster as fixture

ROOT = fixture.ROOT


# {
#   責務: [BattleEscapeGodotTests: Python版のプロファイルを使い、実Godotでにげるを検査します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real battle-escape probes")
class BattleEscapeGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [test_battle_escape_stops_or_continues_by_roll: 固定rollでの成功・失敗・不正予約・並び・フィールド接続を検査します]
    #   処理: [
    #     1: どうぐを使う場面用のプロファイルを作ります
    #     2: probeを実行して失敗一覧が空であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_battle_escape_stops_or_continues_by_roll(self):
        manager = SaveDataManager(self.saves)
        for name in ("default", "field"):
            manager.create(name)
        # どうぐの全体回復はまとめたみかんを消費するため、defaultに一個持たせます。
        (self.saves / "default" / "items" / "items.json").write_text(
            '{"schema_version": 1, "items": {"orange": 3, "orange_bundle": 1}}', encoding="utf-8"
        )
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
            KADOKA_GDSCRIPT_SAVE_NAME="field",
        )
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_battle_escape_probe.gd",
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
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_BATTLE_ESCAPE_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)


if __name__ == "__main__":
    unittest.main()
