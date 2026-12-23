"""戦闘画面の果物の使用（味方1体の回復・消費・拒否）を実Godotで確認します。"""

# {
#   責務: [test_gdscript_battle_fruit_scene: 戦闘画面の果物の使用をprobeとセーブファイルで検査します]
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
#   責務: [BattleFruitSceneGodotTests: Python版のプロファイルを使い、実Godotで果物の使用を検査します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real battle fruit probes")
class BattleFruitSceneGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [items: プロファイルの所持品ファイルのパスを返します]
    #   処理: [1: 保存先とプロファイル名からitems.jsonのパスを組み立てます]
    #   引数: [
    #     self: テストケース
    #     name: プロファイル名（str）
    #   ]
    #   戻り値: [result: 所持品ファイルのパス（Path）]
    # }
    def items(self, name):
        return self.saves / name / "items" / "items.json"

    # {
    #   責務: [test_fruit_heals_one_ally_and_consumes_one: 回復と消費、拒否時にファイルが変わらないことを検査します]
    #   処理: [
    #     1: りんご2個と0個のプロファイルを準備します
    #     2: probeを実行して失敗一覧が空であることを確認します
    #     3: 使用した場面は1個減り、所持していない場面はファイルが変わらないことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_fruit_heals_one_ally_and_consumes_one(self):
        manager = SaveDataManager(self.saves)
        for name in ("fruit", "empty", "menu", "medicine"):
            manager.create(name)
        self.items("medicine").write_text('{"schema_version": 1, "items": {"herb": 2, "magic_drop": 1}}', encoding="utf-8")
        self.items("fruit").write_text('{"schema_version": 1, "items": {"apple": 2, "orange": 3}}', encoding="utf-8")
        self.items("menu").write_text('{"schema_version": 1, "items": {"orange": 3, "orange_bundle": 2}}', encoding="utf-8")
        self.items("empty").write_text('{"schema_version": 1, "items": {"apple": 0}}', encoding="utf-8")
        unchanged = self.items("empty").read_bytes()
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
                "res://tests/run_battle_fruit_scene_probe.gd",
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
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_BATTLE_FRUIT_SCENE_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)
        self.assertEqual(json.loads(self.items("fruit").read_text(encoding="utf-8"))["items"]["apple"], 1)
        self.assertEqual(self.items("empty").read_bytes(), unchanged)


if __name__ == "__main__":
    unittest.main()
