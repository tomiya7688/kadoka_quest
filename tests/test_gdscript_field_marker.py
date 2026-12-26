"""地図の目印（決め方・絵のデータ・既存マップ・実Godotの宝箱の表示）を確認します（Issue 382）。"""

# {
#   責務: [test_gdscript_field_marker: 目印の絵のデータ、既存マップの指定、実Godotの目印probeを確認する検査です]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import shutil
import subprocess
import unittest

import pytest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
GODOT = fixture.GODOT

# 設計書の一覧にある絵の名前。欠けると目印の決め方が成り立たないため、全部あることを確認します。
REQUIRED_SPRITES = (
    "sign",
    "note",
    "chest",
    "chest_used",
    "tree",
    "tree_used",
    "person",
    "inn",
    "shop",
    "church",
    "exit_up",
    "exit_down",
    "exit_left",
    "exit_right",
    "rock",
    "spring",
    "ledger",
    "unknown",
    "bench",
    "big_tree",
)


# {
#   責務: [MarkerDataTests: 目印の絵のデータと既存マップの指定を、実ファイルから読んで確認します]
#   フィールド: []
# }
class MarkerDataTests(unittest.TestCase):
    # {
    #   責務: [test_marker_data_matches_design: 絵のデータが設計どおり（16×16、色はpaletteの中だけ、必要な名前が揃う）であることを確認します]
    #   処理: [
    #     1: data/markers/markers.jsonを読み、schema_versionとpaletteの色の書式を確認します
    #     2: 全ての絵が16行×16文字で、使う文字が「.」かpaletteにあることを確認します
    #     3: 設計書の一覧の名前と、取得済みの絵（chest_used・tree_used）が揃っていることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_marker_data_matches_design(self):
        document = json.loads((ROOT / "data/markers/markers.json").read_text(encoding="utf-8"))
        self.assertEqual(document["schema_version"], 1)
        palette = document["palette"]
        for key, color in palette.items():
            self.assertEqual(len(key), 1, key)
            self.assertNotEqual(key, ".", "透明の文字は使えない")
            self.assertRegex(color, r"^#[0-9a-fA-F]{6}$", key)
        for name, rows in document["sprites"].items():
            self.assertIn(len(rows), (16, 48), name)
            for row in rows:
                self.assertEqual(len(row), len(rows), name)
                self.assertTrue(set(row) <= set(palette) | {"."}, name + ": " + row)
        for name in REQUIRED_SPRITES:
            self.assertIn(name, document["sprites"], name)

    # {
    #   責務: [test_big_tree_keeps_leaves_above_and_trunk_in_the_centre: 検証: 大きな木の絵は48×48で、下の16行は中央の16列の幹と根元だけ、葉は上の32行に収まること]
    #   処理: [
    #     1: big_tree が48行×48文字であることを確かめます
    #     2: 下の16行（32〜47行）で、中央の16列（16〜31）以外が透明であることを確かめます
    #     3: 下の16行に葉（v・n）が無いことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_big_tree_keeps_leaves_above_and_trunk_in_the_centre(self):
        rows = json.loads((ROOT / "data/markers/markers.json").read_text(encoding="utf-8"))["sprites"]["big_tree"]
        self.assertEqual(len(rows), 48)
        self.assertTrue(all(len(row) == 48 for row in rows))
        for y in range(32, 48):
            for x in range(48):
                if not 16 <= x <= 31:
                    self.assertEqual(rows[y][x], ".", f"({x},{y})は透明")
                self.assertNotIn(rows[y][x], "vn", f"({x},{y})に葉は描かない")
        self.assertTrue(any(ch in "bl" for row in rows[32:] for ch in row), "下の段には幹がある")

    # {
    #   責務: [test_map_markers_name_known_sprites: 既存マップのイベントの marker が、絵の名前か「none」であることを確認します]
    #   処理: [
    #     1: 全マップのmap.jsonを読み、イベントのmarkerを集めます
    #     2: 各markerが絵の名前か「none」であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_map_markers_name_known_sprites(self):
        sprites = json.loads((ROOT / "data/markers/markers.json").read_text(encoding="utf-8"))["sprites"]
        for map_file in sorted((ROOT / "data/maps").glob("*/map.json")):
            events = json.loads(map_file.read_text(encoding="utf-8"))["events"]
            for event in events:
                if "marker" in event:
                    self.assertTrue(
                        event["marker"] == "none" or event["marker"] in sprites,
                        f"{map_file.parent.name}/{event['id']}: {event['marker']}",
                    )


# {
#   責務: [MarkerProbeTests: 目印の決め方・絵のデータ・既存マップ・実Godotの宝箱の表示を実Godotのprobeで検査します。GodotのパスがなければSKIPします]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real field marker probe")
class MarkerProbeTests(unittest.TestCase):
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
    #   責務: [run_probe: 目印probeを実Godotで実行し、結果行を復号して辞書として返します]
    #   処理: [
    #     1: 資源をimportしてからprobeを実行し、SCRIPT ERRORが無く終了コードが0であることを確認します
    #     2: 標準出力からKADOKA_FIELD_MARKER_RESULT=で始まる結果行を探し、無ければ失敗させます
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
            [godot, "--headless", "--path", gdscript, "--script", "res://tests/run_field_marker_probe.gd"],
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
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_FIELD_MARKER_RESULT=")]
        self.assertTrue(lines, "結果行がありません（途中で止まった可能性）: " + result.stdout[-1200:] + result.stderr[-1200:])
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [test_field_marker_probe_covers_decision_data_maps_and_screen: 目印の決め方・絵のデータ・既存マップ・宝箱の表示が実Godotで全て通ることを確認します]
    #   処理: [
    #     1: 作業用のコンテンツでprobeを実行します
    #     2: 失敗が無いこと、検査数が十分なことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_field_marker_probe_covers_decision_data_maps_and_screen(self):
        payload = self.run_probe()
        self.assertEqual(payload["failures"], [])
        self.assertTrue(payload["ok"])
        self.assertGreater(payload["checks"], 60)

    # {
    #   責務: [test_probe_stops_without_absolute_save_root: 保存先が空のとき、何も書かずに失敗（終了コード1）で終えることを確認します]
    #   処理: [
    #     1: 保存先を空にしてprobeを実行します
    #     2: 終了コードが1で、保存先が絶対パスでないという失敗が1件残ることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_probe_stops_without_absolute_save_root(self):
        payload = self.run_probe(save_root="", expect_code=1)
        self.assertFalse(payload["ok"])
        self.assertEqual(len(payload["failures"]), 1, payload["failures"])
        self.assertIn("絶対パス", payload["failures"][0])


if __name__ == "__main__":
    unittest.main()
