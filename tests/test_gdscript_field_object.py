"""地図の置物（定義・絵・既存マップの配置・実Godotの描画の一覧）を確認します（Issue 215）。"""

# {
#   責務: [test_gdscript_field_object: 置物の定義、絵の生成、既存マップの配置、実Godotの置物probeを確認する検査です]
#   フィールド: []
# }
from __future__ import annotations

import base64
import importlib.util
import json
import os
import shutil
import struct
import subprocess
import unittest

import pytest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
GODOT = fixture.GODOT

# 設計書の「最初の置物」のIDと大きさ（マス）です。
EXPECTED = {
    "wood_crate": (1, 1),
    "fruit_basket": (1, 1),
    "water_bucket": (1, 1),
    "well": (1, 2),
    "work_shed": (3, 2),
    "flowers_white": (1, 1),
    "flowers_yellow": (1, 1),
    "wind_vane": (1, 2),
    "grass_tuft": (1, 1),
    "lone_shoe": (1, 1),
    "broken_sign": (1, 1),
    "old_box": (1, 1),
    "lost_bag": (1, 1),
    "rope_coil": (1, 1),
    "rusty_kettle": (1, 1),
}


# {
#   責務: [load_tool: 絵を作るスクリプトをモジュールとして読みます]
#   処理: [1: tools/object-art/script/make_objects.py をファイルパスから読み込みます]
#   引数: []
#   戻り値: [result: 読み込んだモジュール（module）]
# }
def load_tool():
    path = ROOT / "tools/object-art/script/make_objects.py"
    spec = importlib.util.spec_from_file_location("make_objects", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


# {
#   責務: [ObjectDataTests: 定義、絵のファイル、既存マップの配置を実ファイルから確認します]
#   フィールド: []
# }
class ObjectDataTests(unittest.TestCase):
    # {
    #   責務: [test_definitions_and_images_match_the_design: 定義が設計の一覧どおりで、絵の大きさが定義と合うことを確認します]
    #   処理: [1: objects.jsonと各PNGのIHDRを読み、大きさを比べます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_definitions_and_images_match_the_design(self):
        document = json.loads((ROOT / "data/objects/objects.json").read_text(encoding="utf-8"))
        self.assertEqual(document["schema_version"], 1)
        objects = document["objects"]
        self.assertEqual({key: (v["width"], v["height"]) for key, v in objects.items()}, EXPECTED)
        for key, value in objects.items():
            data = (ROOT / "assets" / value["image_path"]).read_bytes()
            self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n", key)
            self.assertEqual(struct.unpack(">II", data[16:24]), (value["width"] * 64, value["height"] * 64), key)

    # {
    #   責務: [test_images_are_reproducible_from_the_tool: 置いてあるPNGが、スクリプトから同じバイトで作り直せることを確認します]
    #   処理: [1: ARTの各絵をメモリ上で作り、ファイルのバイト列と比べます。色は1つの絵で10色以内にします]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_images_are_reproducible_from_the_tool(self):
        tool = load_tool()
        self.assertEqual(set(tool.ART), set(EXPECTED))
        for name, rows in tool.ART.items():
            data = (ROOT / "assets/appearance/objects" / f"{name}.png").read_bytes()
            self.assertEqual(tool.render(rows), data, name)
            self.assertLessEqual(len(set("".join(rows)) - {"."}), 10, name)

    # {
    #   責務: [test_placements_stay_inside_maps: 全マップの置物が定義を持ち、マップからはみ出さず、IDが重複しないことを確認します]
    #   処理: [1: 全マップのmap.jsonを読み、各置物の全マスを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_placements_stay_inside_maps(self):
        definitions = json.loads((ROOT / "data/objects/objects.json").read_text(encoding="utf-8"))["objects"]
        placed_maps = []
        for map_file in sorted((ROOT / "data/maps").glob("*/map.json")):
            world = json.loads(map_file.read_text(encoding="utf-8"))
            objects = world.get("objects", [])
            if objects:
                placed_maps.append(map_file.parent.name)
            self.assertEqual(len({o["id"] for o in objects}), len(objects), map_file.parent.name)
            for item in objects:
                size = definitions[item["object_id"]]
                self.assertTrue(0 <= item["x"] <= world["width"] - size["width"], item["id"])
                self.assertTrue(size["height"] - 1 <= item["y"] < world["height"], item["id"])
            # 置物は他のイベントと同じマスに置けません。目印を消したイベント（marker が none）だけは例外で、調べ物として重ねられます。
            blocked_cells = {(int(e["x"]), int(e["y"])) for e in world.get("events", []) if str(e.get("marker", "")) != "none"}
            for item in objects:
                self.assertNotIn((item["x"], item["y"]), blocked_cells, item["id"])
        self.assertEqual(placed_maps, ["kazami_hill", "komorebi_orchard", "wasuremono_field"])


# {
#   責務: [ObjectProbeTests: 置物の矩形と層、失敗時の表示、配置、歩行などの不変を実Godotのprobeで検査します。GodotのパスがなければSKIPします]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real field object probe")
class ObjectProbeTests(unittest.TestCase):
    # {
    #   責務: [_workspace: 検査ごとに、tmp_pathの下へ作業用のコンテンツと保存先を用意します]
    #   処理: [
    #     1: tmp_pathの下にdataとassetsを複製し、専用の保存先を作ります
    #     2: 専用の保存先に初期の状態と空の所持品を書きます
    #   ]
    #   引数: [
    #     self: テストケース
    #     tmp_path: pytestの一時フォルダ（Path）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    @pytest.fixture(autouse=True)
    def _workspace(self, tmp_path):
        self.tmp_path = tmp_path
        self.content = tmp_path / "content"
        shutil.copytree(ROOT / "data", self.content / "data")
        shutil.copytree(ROOT / "assets", self.content / "assets")
        self.saves = tmp_path / "gd-saves"
        self.profile = self.saves / "default"
        from kadoka_quest.data.state import DEFAULT_STATE

        state = json.loads(json.dumps(DEFAULT_STATE, ensure_ascii=False))
        state.pop("inventory")
        self._write("state.json", state)
        self._write("items/items.json", {"schema_version": 1, "items": {}, "gold": 0})
        self.broken = tmp_path / "broken"
        definitions = {
            name: {"name": name, "width": 1, "height": 1, "image_path": f"appearance/{name}.png"}
            for name in ("good", "missing", "wrong_size")
        }
        (self.broken / "data/objects").mkdir(parents=True)
        (self.broken / "data/objects/objects.json").write_text(
            json.dumps({"schema_version": 1, "objects": definitions}), encoding="utf-8"
        )
        (self.broken / "assets/appearance").mkdir(parents=True)
        tool = load_tool()
        (self.broken / "assets/appearance/good.png").write_bytes(tool.render(["k" * 16] * 16))
        (self.broken / "assets/appearance/wrong_size.png").write_bytes(tool.render(["k" * 8] * 8))

    # {
    #   責務: [_write: 専用の保存先の相対パスへJSONを書きます]
    #   処理: [1: 専用の保存先の親フォルダを作り、UTF-8のJSONを書きます]
    #   引数: [
    #     self: テストケース
    #     relative: 専用の保存先からの相対パス（str）
    #     value: 書くJSON互換の値（Any）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def _write(self, relative, value):
        path = self.profile / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(value, ensure_ascii=False), encoding="utf-8")

    # {
    #   責務: [run_probe: 置物probeを実Godotで実行し、結果行を復号して辞書として返します]
    #   処理: [
    #     1: 資源をimportしてからprobeを実行し、SCRIPT ERRORが無く終了コードが0であることを確認します
    #     2: 標準出力からKADOKA_FIELD_OBJECT_RESULT=で始まる結果行を探し、無ければ失敗させます
    #     3: 結果行のBase64をUTF-8のJSONとして復号して返します
    #   ]
    #   引数: [
    #     self: テストケース
    #     save_root: 保存先として渡す値。Noneなら専用の保存先（str | None）
    #     expect_code: 期待する終了コード（int）
    #   ]
    #   戻り値: [result: probeが出力した結果（dict）]
    # }
    def run_probe(self, save_root=None, expect_code=0):
        godot = str(GODOT)
        gdscript = str(ROOT / "gdscript")
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves) if save_root is None else save_root,
            KADOKA_GDSCRIPT_SAVE_NAME="default",
            KADOKA_BROKEN_ROOT=str(self.broken),
            # Godotの利用者フォルダをテスト用の一時フォルダへ向け、実利用者のフォルダを汚さないようにします。
            APPDATA=str(self.tmp_path / "appdata"),
        )
        imported = subprocess.run(
            [godot, "--headless", "--path", gdscript, "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        result = subprocess.run(
            [godot, "--headless", "--path", gdscript, "--script", "res://tests/run_field_object_probe.gd"],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-2000:])
        self.assertEqual(result.returncode, expect_code, result.stdout[-2000:] + result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_FIELD_OBJECT_RESULT=")]
        self.assertTrue(lines, "結果行がありません（途中で止まった可能性）: " + result.stdout[-1200:] + result.stderr[-1200:])
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [test_field_object_probe_covers_drawing_failures_and_maps: 置物の描画の一覧と失敗時の扱い、全マップの不変が実Godotで全て通ることを確認します]
    #   処理: [1: probeを実行し、失敗が無いことと検査数を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_field_object_probe_covers_drawing_failures_and_maps(self):
        payload = self.run_probe()
        self.assertEqual(payload["failures"], [])
        self.assertTrue(payload["ok"])
        self.assertGreater(payload["checks"], 150)


if __name__ == "__main__":
    unittest.main()
