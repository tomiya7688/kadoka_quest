"""装備の入手と付け替えを実Godotのprobeで確認します（Issue 408）。"""

# {
#   責務: [test_gdscript_equipment_change: 装備の戦利品の設定と、実Godotでの付け替え・失敗・売却拒否・通しを確認します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import unittest

import test_gdscript_roster as fixture
import test_gdscript_shop as shop

ROOT = fixture.ROOT


# {
#   責務: [EquipmentDataTests: 戦利品の装備の設定を確認する検査です]
#   フィールド: []
# }
class EquipmentDataTests(unittest.TestCase):
    # {
    #   責務: [test_drop_chances_match_design: 装備の戦利品の確率が設計書の表と一致することを確認します]
    #   処理: [1: drops.jsonのスライムとゴーストの装備の行を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_drop_chances_match_design(self):
        tables = json.loads((ROOT / "data/items/drops.json").read_text(encoding="utf-8"))["tables"]
        self.assertIn({"item_id": "ken", "chance": 0.03}, tables["slime"])
        self.assertIn({"item_id": "light_ward", "chance": 0.04}, tables["ghost"])


# {
#   責務: [EquipmentProbeTests: 装備の台帳・保存・画面を実Godotのprobeで検査します。GodotのパスがなければSKIPします]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real equipment probe")
class EquipmentProbeTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    run_gd = shop.ShopProbeTests.run_gd

    # {
    #   責務: [test_equipment_probe_covers_rules_save_failures_sale_and_keys: 付け替えの規則・失敗・売却拒否・キー操作の通しが実Godotで通ることを確認します]
    #   処理: [
    #     1: probeを実行し、SCRIPT ERRORが無いことと終了コードを確認します
    #     2: 結果行を復号し、失敗が無いことと検査数を確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_equipment_probe_covers_rules_save_failures_sale_and_keys(self):
        result = self.run_gd("res://tests/run_equipment_probe.gd")
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_EQUIPMENT_RESULT=")]
        self.assertTrue(lines, "結果行がありません: " + result.stdout[-1200:] + result.stderr[-1200:])
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload["failures"], [])
        self.assertEqual(result.returncode, 0, result.stdout[-2000:] + result.stderr[-2000:])
        self.assertGreater(payload["checks"], 90)


if __name__ == "__main__":
    unittest.main()
