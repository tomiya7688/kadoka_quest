"""店の買う・売る・画面を実Godotのprobeで確認します（Issue 358）。"""

# {
#   責務: [test_gdscript_shop: 店データの値、マップの店イベント、実Godotでの店の検査・取引・画面を確認します]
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
#   責務: [ShopDataTests: 店の値とマップ配置を読み、実Godotの店probeを実行する検査です]
#   フィールド: []
# }
class ShopDataTests(unittest.TestCase):
    # {
    #   責務: [test_shop_data_matches_design: 店データの値が設計書の値段表と一致し、売値が買値を超えないことを確認します]
    #   処理: [
    #     1: data/items/shops.jsonを読み、greenwoodの道具の並びを確認します
    #     2: 各道具の買値・売値を設計の表と照合します
    #     3: 道具IDが果物か道具の定義に実在することと、売買で所持金が増えないことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_shop_data_matches_design(self):
        shops = json.loads((ROOT / "data/items/shops.json").read_text(encoding="utf-8"))
        self.assertEqual(shops["schema_version"], 1)
        greenwood = shops["shops"]["greenwood"]
        self.assertEqual(greenwood["name"], "グリーンウッドの店")
        rows = {row["item_id"]: row for row in greenwood["items"]}
        self.assertEqual(
            list(rows),
            [
                "apple",
                "pear",
                "orange",
                "persimmon",
                "orange_bundle",
                "kago",
                "herb",
                "herb_plus",
                "herb_special",
                "antidote_herb",
                "wake_herb",
                "numb_herb",
                "panacea",
                "magic_drop",
                "magic_water",
                "miracle_water",
                "light_cloth",
                "wood_staff",
                "heavy_weight",
                "light_ward",
                "ken",
                "metal_claw",
            ],
        )
        for item_id in ("apple", "pear", "orange", "persimmon"):
            self.assertEqual((rows[item_id]["buy"], rows[item_id]["sell"]), (8, 4), item_id)
        self.assertNotIn("buy", rows["orange_bundle"], "まとめたみかんは売るだけ")
        self.assertEqual(rows["orange_bundle"]["sell"], 12)
        self.assertEqual((rows["kago"]["buy"], rows["kago"]["sell"]), (30, 15))
        # 薬の値段は設計書の表どおりです。きせきの水は売るだけで、買えません。
        for item_id, buy, sell in (
            ("herb", 15, 7),
            ("herb_plus", 28, 14),
            ("herb_special", 50, 25),
            ("antidote_herb", 10, 5),
            ("wake_herb", 10, 5),
            ("numb_herb", 12, 6),
            ("panacea", 60, 30),
            ("magic_drop", 20, 10),
            ("magic_water", 42, 21),
        ):
            self.assertEqual((rows[item_id]["buy"], rows[item_id]["sell"]), (buy, sell), item_id)
        # しびれとり草は、まひを使う森の敵（くさかぶり）を足したため、グリーンウッドの店に並べます。
        self.assertEqual(rows["numb_herb"]["sell"], 6)
        # 止血草は、出血を付ける敵がまだいないため店に置きません（定義は残す）。
        self.assertNotIn("styptic_herb", rows, "止血草は店に並べない")
        # 店の行は22件で、そのうち買値があるのは20件です（まとめたみかんときせきの水は売るだけ）。
        self.assertEqual(len(rows), 22, "店の行は22件")
        self.assertEqual(sum(1 for row in rows.values() if "buy" in row), 20, "買値のある店は20種")
        self.assertNotIn("buy", rows["miracle_water"], "きせきの水は売るだけ")
        self.assertEqual(rows["miracle_water"]["sell"], 60)
        # 装備の値段は装備変更の設計書の表どおりで、売値は買値の半分です。
        for item_id, buy in (
            ("light_cloth", 60),
            ("wood_staff", 80),
            ("heavy_weight", 90),
            ("light_ward", 70),
            ("ken", 120),
            ("metal_claw", 160),
        ):
            self.assertEqual((rows[item_id]["buy"], rows[item_id]["sell"]), (buy, buy // 2), item_id)
        # 買って売ると減る。まとめたみかんは、みかん3個の売値を超えて売れない。
        for row in rows.values():
            if "buy" in row:
                self.assertLess(row["sell"], row["buy"], row["item_id"])
        self.assertLessEqual(rows["orange_bundle"]["sell"], 3 * rows["orange"]["sell"])
        # 道具IDは果物か道具か装備の定義に実在する。
        known = set()
        for name in ("fruits.json", "medicines.json", "tools.json"):
            known |= set(json.loads((ROOT / "data/items" / name).read_text(encoding="utf-8"))["items"])
        equipment = json.loads((ROOT / "data/equipment/equipment.json").read_text(encoding="utf-8"))["equipment"]
        known |= {entry["id"] for entry in equipment}
        self.assertTrue(set(rows) <= known, set(rows) - known)

    # {
    #   責務: [test_map_has_shop_event_at_designed_position: グリーンウッドのマップに、設計どおりの店のイベントが1つあることを確認します]
    #   処理: [
    #     1: data/maps/greenwood/map.jsonを読み、店のイベントを探します
    #     2: IDと位置・通行の扱い・店IDを照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_map_has_shop_event_at_designed_position(self):
        events = json.loads((ROOT / "data/maps/greenwood/map.json").read_text(encoding="utf-8"))["events"]
        shops = [event for event in events if event.get("type") == "shop"]
        self.assertEqual(len(shops), 1)
        shop = shops[0]
        self.assertEqual(shop["id"], "greenwood_shop")
        self.assertEqual((shop["x"], shop["y"]), (26, 8))
        self.assertIs(shop["blocking"], False)
        self.assertEqual(shop["shop_id"], "greenwood")
        self.assertTrue(shop["text"])

    # {
    #   責務: [test_shop_view_does_not_read_data_files: 店の画面が道具の定義ファイルを直接読まず、読込は専用のデータ部品と配線が行うことを確認します]
    #   処理: [
    #     1: 店の画面のソースに、道具の定義の場所と直接の読込が無いことを確認します
    #     2: 店の配線がItemNameRepositoryで表示名を読み、画面へ辞書で渡すことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_shop_view_does_not_read_data_files(self):
        view = (ROOT / "gdscript/ui/shop_view.gd").read_text(encoding="utf-8")
        self.assertNotIn("data/items", view)
        self.assertNotIn("FileAccess", view)
        self.assertNotIn("JSON.parse", view)
        wiring = (ROOT / "gdscript/application/field_application.gd").read_text(encoding="utf-8")
        self.assertIn("ItemNameRepository.load_names(repository.root)", wiring)


# {
#   責務: [ShopProbeTests: 店の検査・取引・画面を実Godotのprobeで検査します。GodotのパスがなければSKIPします]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real shop probe")
class ShopProbeTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_gd: 資源をimportしてから指定のGDScriptを実行し、標準出力と終了コードを返します]
    #   処理: [1: import後に専用セーブ領域でスクリプトを実行します]
    #   引数: [
    #     self: テストケース
    #     script: res://からのスクリプトパス（str）
    #     mode: 検査モード。missingは店データを無くした状態（str）
    #   ]
    #   戻り値: [result: 実行結果（CompletedProcess）]
    # }
    def run_gd(self, script, mode=""):
        godot = str(fixture.GODOT)
        imported = subprocess.run(
            [godot, "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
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
            KADOKA_GDSCRIPT_SAVE_NAME="default",
            KADOKA_SHOP_PROBE_MODE=mode,
        )
        return subprocess.run(
            [godot, "--headless", "--path", str(ROOT / "gdscript"), "--script", script],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )

    # {
    #   責務: [run_probe: 店の検査probeを実Godotで実行し、結果行を復号して辞書として返します]
    #   処理: [
    #     1: 検査スクリプトを実行し、SCRIPT ERRORが無いことと終了コードが0であることを確認します
    #     2: 標準出力からKADOKA_SHOP_RESULT=で始まる結果行を探し、無いときは途中停止として失敗させます
    #     3: 結果行のBase64をUTF-8のJSONとして復号し、辞書にして返します
    #   ]
    #   引数: [
    #     self: テストケース
    #     mode: 検査モード（str、既定値は空文字）
    #   ]
    #   戻り値: [result: probeが出力した結果（dict）]
    # }
    def run_probe(self, mode=""):
        result = self.run_gd("res://tests/run_shop_probe.gd", mode)
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-2000:])
        self.assertEqual(result.returncode, 0, result.stdout[-2000:] + result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_SHOP_RESULT=")]
        self.assertTrue(lines, "結果行がありません（途中で止まった可能性）: " + result.stdout[-1200:] + result.stderr[-1200:])
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [test_shop_probe_covers_data_calculation_save_and_screen: 店の検査・計算・保存・画面の全項目が実Godotで通ることを確認します]
    #   処理: [
    #     1: 初期セーブを作ってprobeを実行し、失敗が無いことと検査数を確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_shop_probe_covers_data_calculation_save_and_screen(self):
        self.seed_state()
        self.write("items/items.json", {"schema_version": 1, "items": {}})
        payload = self.run_probe()
        self.assertEqual(payload["failures"], [])
        self.assertTrue(payload["ok"])
        self.assertGreater(payload["checks"], 40)

    # {
    #   責務: [test_missing_shop_data_shows_reason_and_does_not_open: 店データが無い時は店の画面を開かず、理由を状態表示へ出すことを確認します]
    #   処理: [
    #     1: 作業用のコンテンツから店データを消してprobeを実行します
    #     2: 失敗が無いことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_shop_data_shows_reason_and_does_not_open(self):
        self.seed_state()
        self.write("items/items.json", {"schema_version": 1, "items": {}})
        (self.content / "data/items/shops.json").unlink()
        payload = self.run_probe(mode="missing")
        self.assertEqual(payload["failures"], [])
        self.assertTrue(payload["ok"])

    # {
    #   責務: [run_name_probe: 道具の表示名の読込probeを実Godotで実行し、読めた辞書を返します]
    #   処理: [
    #     1: 検査スクリプトを実行し、SCRIPT ERRORが無いことと終了コードが0であることを確認します
    #     2: 結果行のBase64をUTF-8のJSONとして復号し、names辞書を返します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: 道具IDから表示名への辞書（dict）]
    # }
    def run_name_probe(self):
        result = self.run_gd("res://tests/run_item_name_probe.gd")
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-2000:])
        self.assertEqual(result.returncode, 0, result.stdout[-2000:] + result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_NAME_RESULT=")]
        self.assertTrue(lines, "結果行がありません: " + result.stdout[-1200:] + result.stderr[-1200:])
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))["names"]

    # {
    #   責務: [expected_names: 果物・道具・素材・装備・魚の定義から、期待する表示名の辞書を作ります]
    #   処理: [
    #     1: fruits.json・tools.json・items.json・equipment.json・fishing.jsonの名前を読み、道具IDごとに入れます。読めない側は含めません
    #   ]
    #   引数: [
    #     self: テストケース
    #     fruits_ok: 果物の定義を含めるか（bool）
    #     tools_ok: 道具の定義を含めるか（bool）
    #   ]
    #   戻り値: [result: 道具IDから表示名への辞書（dict）]
    # }
    def expected_names(self, fruits_ok=True, tools_ok=True):
        expected = {}
        if fruits_ok:
            fruits = json.loads((self.content / "data/items/fruits.json").read_text(encoding="utf-8"))["items"]
            expected.update({key: value["name"] for key, value in fruits.items()})
            # 薬は同じフォルダのmedicines.jsonから果物と一緒に読まれるため、名前も果物と同じ扱いです。
            medicines = json.loads((self.content / "data/items/medicines.json").read_text(encoding="utf-8"))["items"]
            expected.update({key: value["name"] for key, value in medicines.items()})
        if tools_ok:
            tools = json.loads((self.content / "data/items/tools.json").read_text(encoding="utf-8"))["items"]
            expected.update({key: value["name"] for key, value in tools.items()})
        items_path = self.content / "data/items/items.json"
        if items_path.exists():
            items = json.loads(items_path.read_text(encoding="utf-8"))["items"]
            expected.update({key: value["name"] for key, value in items.items()})
        equipment = json.loads((self.content / "data/equipment/equipment.json").read_text(encoding="utf-8"))["equipment"]
        expected.update({entry["id"]: entry["display_name"] for entry in equipment})
        fishing_path = self.content / "data/fishing/fishing.json"
        if fishing_path.exists():
            fishes = json.loads(fishing_path.read_text(encoding="utf-8")).get("fishes", {})
            expected.update({key: value["name"] for key, value in fishes.items()})
        return expected

    # {
    #   責務: [test_item_names_read_from_definitions: 正常な定義から道具IDごとの表示名を読めることを実Godotで確認します]
    #   処理: [
    #     1: 作業用のコンテンツの定義から期待する辞書を作ります
    #     2: 読込probeの結果と一致することを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_item_names_read_from_definitions(self):
        self.seed_state()
        self.assertEqual(self.run_name_probe(), self.expected_names())

    # {
    #   責務: [test_missing_tools_file_keeps_fruit_names: 道具の定義ファイルが無い時、果物の名前だけを読み、失敗で止まらないことを確認します]
    #   処理: [
    #     1: 作業用のコンテンツからtools.jsonを消して読込probeを実行します
    #     2: 果物の名前だけが入ることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_tools_file_keeps_fruit_names(self):
        self.seed_state()
        (self.content / "data/items/tools.json").unlink()
        self.assertEqual(self.run_name_probe(), self.expected_names(tools_ok=False))

    # {
    #   責務: [test_broken_tools_json_keeps_fruit_names: 道具の定義が壊れたJSONの時、無視して果物の名前を読めることを確認します]
    #   処理: [
    #     1: 作業用のコンテンツのtools.jsonを壊れたJSONに置き換えて読込probeを実行します
    #     2: 果物の名前だけが入り、道具の名前が入らないことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_broken_tools_json_keeps_fruit_names(self):
        self.seed_state()
        (self.content / "data/items/tools.json").write_text("{ broken", encoding="utf-8")
        self.assertEqual(self.run_name_probe(), self.expected_names(tools_ok=False))


if __name__ == "__main__":
    unittest.main()
