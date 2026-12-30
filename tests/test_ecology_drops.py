"""生態に基づく素材ドロップ定義（data/items/items.json・data/items/drops.json）を検証します。"""

# {
#   責務: [test_ecology_drops: 素材カタログ・種族別ドロップ・個数範囲・生態整合性を検証します]
#   フィールド: [
#     ROOT: リポジトリルートパス（Path）
#     ITEMS_DIR: data/items ディレクトリパス（Path）
#   ]
# }
from __future__ import annotations

import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
ITEMS_DIR = ROOT / "data" / "items"


# {
#   責務: [load_all_item_ids: 全アイテム定義ファイルから有効なアイテムID集合を読み込みます]
#   処理: [
#     1: fruits.json / medicines.json / tools.json / items.json の items キーからIDを集めます
#     2: data/equipment/equipment.json の equipment 配列からIDを集めます
#   ]
#   引数: []
#   戻り値: [result: 全アイテムIDの集合（set[str]）]
# }
def load_all_item_ids() -> set[str]:
    ids: set[str] = set()
    for name in ("fruits.json", "medicines.json", "tools.json", "items.json"):
        doc = json.loads((ITEMS_DIR / name).read_text(encoding="utf-8"))
        ids.update(doc.get("items", {}).keys())
    equipment = json.loads((ROOT / "data" / "equipment" / "equipment.json").read_text(encoding="utf-8"))
    for entry in equipment.get("equipment", []):
        if isinstance(entry, dict) and isinstance(entry.get("id"), str):
            ids.add(entry["id"])
    return ids


# {
#   責務: [EcologyDropsTests: 生態素材ドロップの定義と整合性を検査します]
#   フィールド: []
# }
class EcologyDropsTests(unittest.TestCase):
    # {
    #   責務: [test_material_items_schema_valid: items.jsonの素材定義が必須項目を持つことを確認します]
    #   処理: [1: items.jsonを読み各エントリのname・category・tags・descriptionを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_material_items_schema_valid(self) -> None:
        doc = json.loads((ITEMS_DIR / "items.json").read_text(encoding="utf-8"))
        self.assertEqual(doc.get("schema_version"), 1)
        items = doc.get("items", {})
        self.assertIn("raw_meat", items)
        self.assertIn("slime_jelly", items)
        self.assertIn("metal_shard", items)
        self.assertIn("spirit_ectoplasm", items)
        for item_id, entry in items.items():
            self.assertTrue(item_id)
            self.assertIsInstance(entry.get("name"), str)
            self.assertTrue(entry["name"])
            self.assertEqual(entry.get("category"), "material")
            self.assertIsInstance(entry.get("tags"), list)
            self.assertIsInstance(entry.get("description"), str)

    # {
    #   責務: [test_all_drop_items_and_qty_ranges_valid: drops.jsonの全アイテムIDと個数範囲が正しいことを確認します]
    #   処理: [
    #     1: 全アイテムID集合を読み込みます
    #     2: drops.jsonの各行のitem_id・chance・min_qty・max_qtyを検証します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_all_drop_items_and_qty_ranges_valid(self) -> None:
        known_ids = load_all_item_ids()
        drops = json.loads((ITEMS_DIR / "drops.json").read_text(encoding="utf-8"))
        tables = drops.get("tables", {})
        self.assertTrue(tables)
        for species_id, rows in tables.items():
            self.assertIsInstance(rows, list, species_id)
            for row in rows:
                item_id = row["item_id"]
                self.assertIn(item_id, known_ids, f"{species_id}: unknown item {item_id}")
                chance = row["chance"]
                self.assertIsInstance(chance, (int, float))
                self.assertGreater(chance, 0.0)
                if "min_qty" in row:
                    self.assertIsInstance(row["min_qty"], int)
                    self.assertGreaterEqual(row["min_qty"], 1)
                if "max_qty" in row:
                    self.assertIsInstance(row["max_qty"], int)
                    self.assertGreaterEqual(row["max_qty"], row.get("min_qty", 1))

    # {
    #   責務: [test_meat_only_assigned_to_natural_species: 不自然な種族へ肉が割り当てられていないことを確認します]
    #   処理: [
    #     1: 動物系/自然な対象がraw_meatを落とすことを確認します
    #     2: スライム・メタルスライム・おばけ・植物系にraw_meatが含まれないことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_meat_only_assigned_to_natural_species(self) -> None:
        tables = json.loads((ITEMS_DIR / "drops.json").read_text(encoding="utf-8"))["tables"]
        meat_species = {sid for sid, rows in tables.items() if any(row["item_id"] == "raw_meat" for row in rows)}
        self.assertTrue({"hane_nezumi", "hidaneko"} <= meat_species)
        non_meat_species = {
            "slime",
            "ball_slime",
            "dice_slime",
            "metal_slime",
            "ghost",
            "kadoka",
            "maru",
            "kokedama",
            "kusakaburi",
            "tsunomame",
        }
        self.assertEqual(meat_species & non_meat_species, set())

    # {
    #   責務: [test_ecology_materials_match_species_families: 植物・スライム・金属・おばけ系に自然な生態素材が割り当てられていることを確認します]
    #   処理: [1: 種族ごとのドロップID集合を期待素材と比較します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_ecology_materials_match_species_families(self) -> None:
        tables = json.loads((ITEMS_DIR / "drops.json").read_text(encoding="utf-8"))["tables"]
        item_sets = {sid: {row["item_id"] for row in rows} for sid, rows in tables.items()}
        self.assertIn("slime_jelly", item_sets["slime"])
        self.assertIn("metal_shard", item_sets["metal_slime"])
        self.assertIn("spirit_ectoplasm", item_sets["ghost"])
        self.assertIn("spirit_ectoplasm", item_sets["kadoka"])
        self.assertIn("spirit_ectoplasm", item_sets["maru"])
        self.assertIn("moss_leaf", item_sets["kokedama"])
        self.assertIn("grass_seed", item_sets["kusakaburi"])
        self.assertIn("bean_sap", item_sets["tsunomame"])
        self.assertGreaterEqual(len(tables["hane_nezumi"]), 3)
        self.assertGreaterEqual(len(tables["hidaneko"]), 3)


if __name__ == "__main__":
    unittest.main()
