"""本体の戦闘シーンファイル（scenes/battle.tscn）が、実Godotで戦闘を開始し操作可能になることを確認します。"""

# {
#   責務: [test_gdscript_battle_scene_file: 戦闘シーンのファイル読み込みと開始を実Godotで検査します]
#   フィールド: []
# }
from __future__ import annotations

import os
import subprocess
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT


# {
#   責務: [BattleSceneFileGodotTests: 戦闘シーンファイルを実Godotで読み込み、戦闘を開始できることを確認するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real battle scene file check")
class BattleSceneFileGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [test_battle_scene_file_starts_a_battle: scenes/battle.tscn を読み、戦闘を開始して画面が準備されることを確認します]
    #   処理: [
    #     1: 資源をimportしてフォントを読めるようにする
    #     2: 専用の内容フォルダでprobeを実行し、okの表示を確認する
    #   ]
    #   引数: [self: 専用の内容フォルダを持つテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_battle_scene_file_starts_a_battle(self):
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
        environment = {"KADOKA_CONTENT_ROOT": str(self.content)}
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_battle_scene_file_probe.gd",
            ],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
            env={**os.environ, **environment},
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("KADOKA_BATTLE_SCENE_FILE=ok", result.stdout, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
