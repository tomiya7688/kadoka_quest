"""釣りシステム（Issue #320）のデータ契約と実Godot probeを検査します。"""

# {
#   責務: [test_gdscript_fishing: 釣りデータJSONの妥当性と実Godotでの釣り契約・所持品永続化を検証します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
from pathlib import Path
import unittest

import test_gdscript_field_item_use as item_use_fixture
import test_gdscript_roster as fixture

ROOT = Path(__file__).resolve().parents[1]
FISHING_JSON = ROOT / "data" / "fishing" / "fishing.json"
EXPECTED_FISHES = ("small_fish", "river_fish", "lake_fish", "sea_fish", "big_fish", "rare_fish")
EXPECTED_WATERS = ("river", "pond", "lake", "sea")


# {
#   責務: [FishingDataTests: data/fishing/fishing.json の構造と値を実Godotなしで検証します]
#   フィールド: []
# }
class FishingDataTests(unittest.TestCase):
    # {
    #   責務: [test_fishing_data_contract: 初期魚6種・水域4種・サイズ範囲・将来拡張conditionsの構造を検証します]
    #   処理: [1: fishing.jsonを読み込み、必須キーと参照整合性を検証します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_fishing_data_contract(self) -> None:
        raw = json.loads(FISHING_JSON.read_text(encoding="utf-8"))
        self.assertEqual(raw["schema_version"], 1)
        fishes = raw["fishes"]
        for fish_id in EXPECTED_FISHES:
            self.assertIn(fish_id, fishes)
            entry = fishes[fish_id]
            self.assertTrue(entry["name"])
            self.assertGreater(entry["weight"], 0)
            self.assertGreaterEqual(entry["difficulty"], 0.0)
            self.assertLessEqual(entry["difficulty"], 1.0)
            self.assertGreaterEqual(entry["max_cm"], entry["min_cm"])
            self.assertIsInstance(entry["uses"], list)
            self.assertIsInstance(entry["conditions"], dict)
        tables = raw["water_tables"]
        for water in EXPECTED_WATERS:
            self.assertIn(water, tables)
            self.assertTrue(tables[water])
            for row in tables[water]:
                self.assertIn(row["fish_id"], fishes)
                self.assertGreater(row["weight"], 0)
        self.assertIn("fishing_rod", raw["rods"])


# {
#   責務: [FishingGodotTests: 釣り契約・フィールド接続・セーブ/ロード永続化を実Godotで検証します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real fishing check")
class FishingGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write
    run_gd = item_use_fixture.FieldItemUseTests.run_gd

    # {
    #   責務: [test_fishing_probe_passes: run_fishing_probe.gd が全検査をPASSすることを確認します]
    #   処理: [1: 初期セーブを用意してprobeを実行し、exit 0・SCRIPT ERRORなし・failures空を検証します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_fishing_probe_passes(self) -> None:
        self.seed_record("m1", species_id="ball_slime", level=1, experience=0, plus_choices=[])
        self.seed_state(current_party=["m1"])
        self.write("items/items.json", {"schema_version": 1, "items": {}})
        result = self.run_gd("res://tests/run_fishing_probe.gd")
        self.assertEqual(result.returncode, 0, result.stdout[-2000:] + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_FISHING_RESULT=")]
        self.assertTrue(lines, result.stdout[-2000:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload["failures"], [])
        self.assertTrue(payload["ok"])
        self.assertGreaterEqual(payload["checks"], 35)


if __name__ == "__main__":
    unittest.main()
