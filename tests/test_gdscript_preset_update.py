"""編成プリセットの上書き保存を、実Godotのprobeで確認します。"""

# {
#   責務: [test_gdscript_preset_update: 選択中のプリセットへ下書きを上書きする動きと、拒否時の不変を実Godotで確認します]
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
GODOT = fixture.GODOT
PREFIX = "KADOKA_PRESET_UPDATE_RESULT="


# {
#   責務: [GDScriptPresetUpdateTests: 専用の保存先でプリセット上書きのprobeを実行し、結果とファイルを確認します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real preset update probe")
class GDScriptPresetUpdateTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    write = fixture.GDScriptRosterTests.write
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    saved_files = fixture.GDScriptRosterTests.saved_files

    # {
    #   責務: [files: 保存先の相対パスを区切り文字によらず同じ形へそろえて返します]
    #   処理: [1: 共通の一覧を複製し、Windowsの区切り文字をスラッシュへ置き換えます]
    #   引数: [self: テストケース]
    #   戻り値: [result: 相対パスをキーとするbyte列の辞書（dict[str, bytes]）]
    # }
    def files(self):
        return {name.replace("\\", "/"): data for name, data in self.saved_files().items()}

    # {
    #   責務: [run_probe: 専用の保存先を指定して実Godotのprobeを実行し、操作ごとの結果を取り出します]
    #   処理: [
    #     1: 内容・保存先・セーブ名と操作の並びを要求ファイルへ書き、実Godotのprobeを起動します
    #     2: スクリプトエラーが無いことと終了コード0を確かめます
    #     3: 結果行を復号して返します
    #   ]
    #   引数: [
    #     self: テストケース
    #     steps: probeで順に実行する操作（list[dict]）
    #   ]
    #   戻り値: [result: 操作ごとの結果（list）]
    # }
    def run_probe(self, steps):
        fixture_path = self.content / "preset-probe.json"
        request = {
            "content_root": str(self.content),
            "save_root": str(self.saves),
            "name": "default",
            "actions": steps,
        }
        fixture_path.write_text(json.dumps(request, ensure_ascii=False), encoding="utf-8")
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_preset_update_probe.gd",
                "--",
                str(fixture_path),
            ],
            cwd=self.content,
            env=environment,
            text=True,
            encoding="utf-8",
            errors="replace",
            capture_output=True,
            timeout=120,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1200:])
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith(PREFIX)]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr[-1200:])
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [test_update_replaces_members_and_keeps_name_and_other_files: 上書きが選んだファイルの内容だけを変え、名前と他のプリセットを保つことを確認します]
    #   処理: [
    #     1: 個体2体とプリセット2件を用意します
    #     2: 1件目の内容を別の編成で上書きし、名前とファイル名が変わらないことを確かめます
    #     3: 2件目のプリセットと個体・stateが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_update_replaces_members_and_keeps_name_and_other_files(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a")
        self.seed_record("b")
        self.write("parties/party.json", {"schema_version": 1, "name": "初期編成", "members": ["a", None, None, None]})
        self.write("parties/other.json", {"schema_version": 1, "name": "別編成", "members": ["b", None, None, None]})
        before = self.files()
        results = self.run_probe(
            [
                {"kind": "update", "filename": "party.json", "members": ["b", "a", None, None]},
                {"kind": "catalog"},
            ]
        )
        self.assertTrue(results[0]["ok"], results[0])
        self.assertEqual(results[0]["filename"], "party.json")
        self.assertEqual(results[0]["name"], "初期編成")
        after = self.files()
        written = json.loads(after["parties/party.json"])
        self.assertEqual(written, {"schema_version": 1, "name": "初期編成", "members": ["b", "a", None, None]})
        for name, data in before.items():
            if name != "parties/party.json":
                self.assertEqual(after[name], data, name)
        entries = {entry["filename"]: entry for entry in results[1]["entries"]}
        self.assertEqual(entries["party.json"]["members"], ["b", "a", None, None])
        self.assertEqual(entries["other.json"]["members"], ["b", None, None, None])

    # {
    #   責務: [test_missing_file_and_invalid_members_are_refused_without_writing: 無いファイル・知らない個体・重複を拒否し、何も書かないことを確認します]
    #   処理: [
    #     1: 個体2体とプリセット1件を用意します
    #     2: 存在しないファイル、知らない個体ID、同じ個体の重複、5枠を順に試します
    #     3: どれも失敗し、保存先のファイルが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_file_and_invalid_members_are_refused_without_writing(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a")
        self.seed_record("b")
        self.write("parties/party.json", {"schema_version": 1, "name": "初期編成", "members": ["a", None, None, None]})
        before = self.files()
        results = self.run_probe(
            [
                {"kind": "update", "filename": "nothing.json", "members": ["a", None, None, None]},
                {"kind": "update", "filename": "party.json", "members": ["zz", None, None, None]},
                {"kind": "update", "filename": "party.json", "members": ["a", "a", None, None]},
                {"kind": "update", "filename": "party.json", "members": ["a", "b", "a", "b"]},
                {"kind": "update", "filename": "party.json", "members": ["a", "b", "a", "b", "a"]},
                {"kind": "update", "filename": "party.json", "members": ["a", "__invalid__"]},
            ]
        )
        self.assertFalse(results[0]["ok"])
        self.assertIn("上書きするプリセットがありません", results[0]["message"])
        for index in range(1, len(results)):
            self.assertFalse(results[index]["ok"], results[index])
            self.assertTrue(results[index].get("message"), results[index])
        self.assertEqual(self.files(), before)

    # {
    #   責務: [test_update_without_save_is_refused: セーブがまだ無い時は上書きせず、理由を返すことを確認します]
    #   処理: [1: セーブを作らずに上書きを求め、失敗することとファイルが作られないことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_update_without_save_is_refused(self):
        result = self.run_probe([{"kind": "update", "filename": "party.json", "members": []}])[0]
        self.assertFalse(result["ok"])
        self.assertTrue(result.get("message"))
        self.assertFalse((self.profile / "state.json").exists())


if __name__ == "__main__":
    unittest.main()
