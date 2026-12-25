"""状態を治す道具（どくけし草など5種）の戦闘・探索・説明・データを実Godotで確認します。"""

# {
#   責務: [test_gdscript_cure_items: 状態を治す道具のprobeを実Godotで実行し、失敗一覧と所持品ファイルを検査します]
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
#   責務: [CureItemsGodotTests: 専用のプロファイルで、治す道具の戦闘画面・探索の拒否・説明・データを実Godotで検査します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real cure item probes")
class CureItemsGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [test_cure_items_in_battle_and_field: 5種の治す道具を戦闘と探索で検査し、拒否時に所持品が変わらないことを確認します]
    #   処理: [
    #     1: 空の所持品のプロファイルを作り、実データを読むためのimportを行います
    #     2: probeを実行し、失敗一覧が空であることを確認します。道具の数の検査はprobe内で行います
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_cure_items_in_battle_and_field(self):
        manager = SaveDataManager(self.saves)
        manager.create("cure")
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
        environment = dict(os.environ, KADOKA_CONTENT_ROOT=str(self.content), KADOKA_SAVE_DIR=str(self.legacy))
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_cure_items_probe.gd",
                "--",
                str(self.saves),
            ],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_CURE_ITEMS_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)


if __name__ == "__main__":
    unittest.main()
