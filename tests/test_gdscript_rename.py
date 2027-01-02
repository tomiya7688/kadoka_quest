"""個体の名前変更を、実Godotのprobeで確認します。"""

# {
#   責務: [test_gdscript_rename: 個体の名前の表示・保存・検証・拒否を実Godotで確認します]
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
PREFIX = "KADOKA_RENAME_RESULT="


# {
#   責務: [GDScriptRenameTests: 専用の保存先で名前変更のprobeを実行し、結果とファイルの変化を確認します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real rename probe")
class GDScriptRenameTests(unittest.TestCase):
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
        fixture_path = self.content / "rename-probe.json"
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
                "res://tests/run_rename_probe.gd",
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
    #   責務: [test_rename_changes_only_name_in_monster_json: 名前の変更がmonster.jsonの名前だけを変え、ai.jsonと他の項目を保つことを確認します]
    #   処理: [
    #     1: 名前・Lv・＋を持つ個体を用意し、optionsでダイジェストを読みます
    #     2: 前後に空白のある名前で変更し、整えた名前と結果の文を確かめます
    #     3: monster.jsonの他の項目とai.json・state.jsonが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_rename_changes_only_name_in_monster_json(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a", "ball_slime", name="個体a", level=7, plus_choices=["hp_plus"])
        before = self.files()
        digest = self.run_probe([{"kind": "options", "id": "a"}])[0]["digest"]
        results = self.run_probe(
            [
                {"kind": "rename", "id": "a", "digest": digest, "text": "  まるたん  "},
                {"kind": "monster", "id": "a"},
            ]
        )
        self.assertTrue(results[0]["ok"], results[0])
        self.assertEqual(results[0]["name"], "まるたん")
        self.assertTrue(results[0]["saved"])
        self.assertEqual(results[0]["message"], "まるたん に名前を変えました。")
        after = self.files()
        written = json.loads(after["monsters/a/monster.json"])
        original = json.loads(before["monsters/a/monster.json"])
        self.assertEqual(written["name"], "まるたん")
        for key, value in original.items():
            if key != "name":
                self.assertEqual(written[key], value, key)
        self.assertEqual(after["monsters/a/ai.json"], before["monsters/a/ai.json"])
        self.assertEqual(after["state.json"], before["state.json"])

    # {
    #   責務: [test_same_name_is_not_rewritten: 同じ名前では書かずに、そのままであることを返すことを確認します]
    #   処理: [
    #     1: 個体を用意し、今と同じ名前で変更を求めます
    #     2: 書かずに成功し、名前はそのままの文が返り、ファイルが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_same_name_is_not_rewritten(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a", name="個体a")
        before = self.files()
        digest = self.run_probe([{"kind": "options", "id": "a"}])[0]["digest"]
        result = self.run_probe([{"kind": "rename", "id": "a", "digest": digest, "text": "個体a"}])[0]
        self.assertTrue(result["ok"], result)
        self.assertFalse(result["saved"])
        self.assertEqual(result["message"], "名前はそのままです。")
        self.assertEqual(self.files(), before)

    # {
    #   責務: [test_invalid_names_are_refused_without_writing: 空・空白だけ・制御文字・長すぎる名前を拒否し、ファイルを変えないことを確認します]
    #   処理: [
    #     1: 個体を用意し、4種類の不正な名前で変更を求めます
    #     2: どれも失敗し、それぞれの理由が返ることを確かめます
    #     3: 上限ちょうどの名前だけは保存され、他のファイルが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_invalid_names_are_refused_without_writing(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a", name="個体a")
        before = self.files()
        digest = self.run_probe([{"kind": "options", "id": "a"}])[0]["digest"]
        results = self.run_probe(
            [
                {"kind": "rename", "id": "a", "digest": digest, "text": ""},
                {"kind": "rename", "id": "a", "digest": digest, "text": "   "},
                {"kind": "rename", "id": "a", "digest": digest, "text": "あ\u0001い"},
                {"kind": "rename", "id": "a", "digest": digest, "text": "あ" * 13},
                {"kind": "rename", "id": "a", "digest": digest, "text": "あ" * 12},
            ]
        )
        self.assertFalse(results[0]["ok"])
        self.assertEqual(results[0]["message"], "名前を入力してください。")
        self.assertFalse(results[1]["ok"])
        self.assertEqual(results[1]["message"], "名前を入力してください。")
        self.assertFalse(results[2]["ok"])
        self.assertIn("使えない文字", results[2]["message"])
        self.assertFalse(results[3]["ok"])
        self.assertIn("12文字まで", results[3]["message"])
        # 上限ちょうどは保存できます。
        self.assertTrue(results[4]["ok"], results[4])
        written = json.loads(self.files()["monsters/a/monster.json"])
        self.assertEqual(written["name"], "あ" * 12)
        for name, data in before.items():
            if name != "monsters/a/monster.json":
                self.assertEqual(self.files()[name], data, name)

    # {
    #   責務: [test_stale_digest_and_unknown_id_are_refused: 古いダイジェスト・存在しない個体では書かないことを確認します]
    #   処理: [
    #     1: 個体を用意し、別の名前で1回変更してから古いダイジェストで再変更します
    #     2: 存在しない個体IDでも変更を求めます
    #     3: どちらも失敗し、ファイルが1回目の結果のままであることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_stale_digest_and_unknown_id_are_refused(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a", name="個体a")
        digest = self.run_probe([{"kind": "options", "id": "a"}])[0]["digest"]
        results = self.run_probe(
            [
                {"kind": "rename", "id": "a", "digest": digest, "text": "一度目"},
                {"kind": "rename", "id": "a", "digest": digest, "text": "二度目"},
                {"kind": "rename", "id": "zz", "digest": digest, "text": "誰か"},
            ]
        )
        self.assertTrue(results[0]["ok"], results[0])
        self.assertFalse(results[1]["ok"])
        self.assertIn("外部で変更された", results[1]["message"])
        self.assertFalse(results[2]["ok"])
        self.assertIn("仲間が見つかりません", results[2]["message"])
        written = json.loads(self.files()["monsters/a/monster.json"])
        self.assertEqual(written["name"], "一度目")

    # {
    #   責務: [test_pasted_name_with_spaces_is_passed_whole: 画面の入力欄へ前後に空白のある12文字の名前を入れて決定すると、切り詰められず全部が渡ることを確認します]
    #   処理: [
    #     1: 個体を用意し、前後に2文字ずつ空白がある12文字の名前を入力欄へ挿入します
    #     2: 入力欄の文字と、決定で通知された名前が挿入した文字列と同じことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_pasted_name_with_spaces_is_passed_whole(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a", name="個体a")
        text = "  " + "あ" * 12 + "  "
        result = self.run_probe([{"kind": "view", "id": "a", "text": text}])[0]
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["input"], text)
        self.assertEqual(result["chosen"], [text])

    # {
    #   責務: [test_rename_without_save_is_refused: セーブがまだ無い時は理由を返し、ファイルを作らないことを確認します]
    #   処理: [1: セーブを作らずに名前の表示と変更を求め、失敗することとファイルが無いことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_rename_without_save_is_refused(self):
        results = self.run_probe(
            [
                {"kind": "options", "id": "a"},
                {"kind": "rename", "id": "a", "digest": "", "text": "だめ"},
            ]
        )
        self.assertFalse(results[0]["ok"])
        self.assertEqual(results[0]["message"], "まだ冒険を保存していないため、名前を変えられません。")
        self.assertFalse(results[1]["ok"])
        self.assertEqual(results[1]["message"], "まだ冒険を保存していないため、名前を変えられません。")
        self.assertFalse((self.profile / "state.json").exists())


if __name__ == "__main__":
    unittest.main()
