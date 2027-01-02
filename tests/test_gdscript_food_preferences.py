"""食べ物アイテム10種と食嗜好契約をデータ・実Godotのprobeで確認します（Issue #318）。"""

# {
#   責務: [test_gdscript_food_preferences: foods.jsonの定義、かどか・まるの食嗜好、果物4種非破壊、実Godotのprobeを確認します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import subprocess
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT

EXPECTED_FOOD_IDS = [
    "bread",
    "cheese",
    "meat",
    "grilled_fish",
    "egg",
    "honey",
    "cake",
    "onigiri",
    "mushroom_dish",
    "veggie_soup",
]


# {
#   責務: [FoodPreferenceDataTests: foods.jsonのデータ契約と既存果物カタログの不変を確認します]
#   フィールド: []
# }
class FoodPreferenceDataTests(unittest.TestCase):
    # {
    #   責務: [test_foods_json_defines_ten_items_and_human_food_preferences: 食べ物10種とかどか・まるの嗜好設定を確認します]
    #   処理: [
    #     1: data/items/foods.jsonを読み、10種IDが揃うことを確認します
    #     2: かどか・まるがパン・おにぎり・たまご・ケーキ・野菜スープを概ね好むことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_foods_json_defines_ten_items_and_human_food_preferences(self):
        data = json.loads((ROOT / "data/items/foods.json").read_text(encoding="utf-8"))
        self.assertEqual(data["schema_version"], 1)
        items = data["items"]
        self.assertEqual(set(items), set(EXPECTED_FOOD_IDS))
        for food_id in EXPECTED_FOOD_IDS:
            entry = items[food_id]
            self.assertTrue(entry["name"], food_id)
            self.assertGreater(entry["hp_heal"], 0, food_id)
        prefs = data["species_preferences"]
        good_ranks = {"super_favorite", "favorite"}
        for species_id in ("kadoka", "maru"):
            for food_id in ("bread", "onigiri", "egg", "cake", "veggie_soup"):
                self.assertIn(prefs[species_id][food_id], good_ranks, (species_id, food_id))

    # {
    #   責務: [test_existing_fruits_catalog_preserved: Issue #40の果物定義が維持されていることを確認します]
    #   処理: [1: data/items/fruits.jsonを読み、4種の基本果物とまとめたみかんが維持されていることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_existing_fruits_catalog_preserved(self):
        fruits = json.loads((ROOT / "data/items/fruits.json").read_text(encoding="utf-8"))
        self.assertEqual(fruits["schema_version"], 1)
        for fruit_id in ("apple", "pear", "orange", "persimmon"):
            self.assertIn(fruit_id, fruits["items"])
            self.assertEqual(fruits["items"][fruit_id]["heal_rate"], 0.2)


# {
#   責務: [FoodPreferenceGodotTests: 実Godotで食嗜好probeを実行します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real food-preference probes")
class FoodPreferenceGodotTests(unittest.TestCase):
    # {
    #   責務: [test_food_preference_probe_passes: probeの失敗一覧が空で終了コード0であることを確認します]
    #   処理: [1: probeをheadless Godotで実行します 2: Base64 JSON結果と終了コードを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_food_preference_probe_passes(self):
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_food_preference_probe.gd",
                "--",
                str(ROOT),
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_FOOD_PREFERENCE_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)


if __name__ == "__main__":
    unittest.main()
