"""牧場台帳から個体のAIを変える操作（行動指針の切り替え・初期化）を実Godotで確認します。"""

# {
#   責務: [test_gdscript_ai_edit: 個体のAIの表示・行動指針の切り替え・初期化が実GodotでPython正本と同じ結果になることを確認します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest

import test_gdscript_roster as fixture

from kadoka_quest.core.ai import TACTICS, default_ai

ROOT = fixture.ROOT
GODOT = fixture.GODOT
PREFIX = "KADOKA_AI_EDIT_RESULT="
LABELS = {"balanced": "バランス", "aggressive": "積極的", "careful": "慎重", "variety": "多彩"}


# {
#   責務: [GDScriptAiEditTests: 専用の保存先でAI変更のprobeを実行し、結果とファイルの変化を確認します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real AI edit probe")
class GDScriptAiEditTests(unittest.TestCase):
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
        fixture_path = self.content / "ai-edit-probe.json"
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
                "res://tests/run_ai_edit_probe.gd",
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
    #   責務: [test_cycle_walks_all_tactics_and_writes_only_ai_json: 行動指針が一周する順に切り替わり、ai.jsonだけが変わることを確認します]
    #   処理: [
    #     1: 個体を用意し、続けて切り替えた結果とPythonの順序を照合します
    #     2: 結果の文と保存されたIDを確かめます
    #     3: 個体のmonster.jsonとstate.jsonが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_cycle_walks_all_tactics_and_writes_only_ai_json(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a")
        before = self.files()
        chain = self.run_probe([{"kind": "cycle_chain", "id": "a", "count": len(TACTICS)}])[0]
        options = chain[0]
        self.assertTrue(options["ok"], options)
        self.assertEqual(options["tactic"], "balanced")
        self.assertEqual(options["tactic_label"], "バランス")
        self.assertEqual(options["profile"], "normal")
        self.assertEqual(options["name"], "個体a")
        current = "balanced"
        for result in chain[1:]:
            current = TACTICS[(TACTICS.index(current) + 1) % len(TACTICS)]
            self.assertTrue(result["ok"], result)
            self.assertEqual(result["tactic"], current)
            self.assertEqual(result["message"], f"個体a の行動指針を {LABELS[current]} に変更しました。")
        # 一周して元の行動指針へ戻り、保存されたAIも最後の指針になります。
        self.assertEqual(chain[-1]["tactic"], "balanced")
        stored = json.loads((self.profile / "monsters/a/ai.json").read_text(encoding="utf-8"))
        self.assertEqual(stored["tactic"], "balanced")
        after = self.files()
        self.assertEqual(after["monsters/a/monster.json"], before["monsters/a/monster.json"])
        self.assertEqual(after["state.json"], before["state.json"])

    # {
    #   責務: [test_stale_digest_refuses_without_writing: 古いダイジェストでは切り替えも初期化も書かないことを確認します]
    #   処理: [
    #     1: 同じダイジェストで2回切り替え、1回目だけが成功することを確かめます
    #     2: 同じダイジェストでの初期化も拒否されることを確かめます
    #     3: ai.jsonが1回目の結果のままであることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_stale_digest_refuses_without_writing(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a")
        digest = self.run_probe([{"kind": "options", "id": "a"}])[0]["digest"]
        results = self.run_probe(
            [
                {"kind": "cycle", "id": "a", "digest": digest},
                {"kind": "cycle", "id": "a", "digest": digest},
                {"kind": "reset", "id": "a", "digest": digest},
            ]
        )
        self.assertTrue(results[0]["ok"], results[0])
        self.assertFalse(results[1]["ok"])
        self.assertIn("外部で変更された", results[1]["message"])
        self.assertFalse(results[2]["ok"])
        self.assertIn("外部で変更された", results[2]["message"])
        stored = json.loads((self.profile / "monsters/a/ai.json").read_text(encoding="utf-8"))
        self.assertEqual(stored["tactic"], "aggressive")

    # {
    #   責務: [test_reset_restores_learned_ai_and_keeps_monster_fields: AIの初期化が学習を消し、名前・Lv・＋・装備を残すことを確認します]
    #   処理: [
    #     1: 学習したAIと、名前・Lv・＋を持つ個体を用意します
    #     2: 初期化を実行し、Pythonのdefault_aiと同じ内容になることを確かめます
    #     3: 続けて初期化すると、書かずに初期状態であることを返すことを確かめます
    #     4: monster.jsonが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_reset_restores_learned_ai_and_keeps_monster_fields(self):
        self.seed_state(current_party=["a"])
        self.seed_record("a", "ball_slime", name="まるたん", level=7, plus_choices=["hp_plus", "hp_plus"])
        learned = default_ai("support", "careful")
        learned["battles"] = 12
        learned["actions"] = 40
        learned["action_preferences"] = {"attack": 0.4}
        learned["kind_preferences"]["heal"] = 0.9
        self.write("monsters/a/ai.json", learned)
        before = self.files()
        digest = self.run_probe([{"kind": "options", "id": "a"}])[0]["digest"]
        results = self.run_probe(
            [
                {"kind": "reset", "id": "a", "digest": digest},
                {"kind": "ai", "id": "a"},
            ]
        )
        self.assertTrue(results[0]["ok"], results[0])
        self.assertTrue(results[0]["saved"])
        self.assertEqual(results[0]["message"], "まるたん のAIだけ初期化しました。名前・Lv・＋・装備は維持されています。")
        # 行動指針は残したまま、それ以外は種族のAI傾向に合わせた初期状態へ戻ります。
        self.assertEqual(results[1]["value"], default_ai("support", "careful"))
        after = self.files()
        self.assertEqual(after["monsters/a/monster.json"], before["monsters/a/monster.json"])
        monster = json.loads(after["monsters/a/monster.json"])
        self.assertEqual(
            (monster["name"], monster["level"], monster["plus_choices"]),
            ("まるたん", 7, ["hp_plus", "hp_plus"]),
        )
        # 初期状態での初期化は書かずに、そのことを返します。
        again = self.run_probe([{"kind": "reset", "id": "a", "digest": results[0]["digest"]}])[0]
        self.assertTrue(again["ok"], again)
        self.assertFalse(again["saved"])
        self.assertEqual(again["message"], "まるたん のAIはすでに初期状態です。")
        self.assertEqual(self.files()["monsters/a/ai.json"], after["monsters/a/ai.json"])

    # {
    #   責務: [test_maru_species_reset_uses_species_profile: 種族ごとのAI傾向で初期化されることを確認します]
    #   処理: [
    #     1: 種族maruの個体を用意し、別の傾向の学習AIを持たせます
    #     2: 初期化して、Pythonのdefault_ai(maru)と同じ内容になることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_maru_species_reset_uses_species_profile(self):
        self.seed_state(current_party=["m"])
        self.seed_record("m", "maru", name="まる")
        learned = default_ai("normal", "aggressive")
        learned["battles"] = 3
        self.write("monsters/m/ai.json", learned)
        digest = self.run_probe([{"kind": "options", "id": "m"}])[0]["digest"]
        results = self.run_probe(
            [{"kind": "reset", "id": "m", "digest": digest}, {"kind": "ai", "id": "m"}]
        )
        self.assertTrue(results[0]["ok"], results[0])
        self.assertEqual(results[1]["value"], default_ai("maru", "aggressive"))

    # {
    #   責務: [test_missing_or_invalid_ai_reports_reason_without_writing: AIが無い・壊れている時に理由を返し、何も書かないことを確認します]
    #   処理: [
    #     1: 行動指針が数値の個体を用意し、表示と存在しないIDの理由を確かめます
    #     2: ai.jsonが欠けている個体では、読めない仲間がいる理由で断ることを確かめます
    #     3: 保存先のファイルが変わらないことをどちらでも確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_or_invalid_ai_reports_reason_without_writing(self):
        self.seed_state(current_party=["b"])
        self.seed_record("b")
        broken = default_ai("normal")
        broken["tactic"] = 3
        self.write("monsters/b/ai.json", broken)
        before = self.files()
        results = self.run_probe([{"kind": "options", "id": "b"}, {"kind": "options", "id": "zz"}])
        self.assertFalse(results[0]["ok"])
        self.assertIn("AIを読めません", results[0]["message"])
        self.assertIn("行動指針は文字列です", results[0]["message"])
        self.assertFalse(results[1]["ok"])
        self.assertIn("仲間が見つかりません", results[1]["message"])
        self.assertEqual(self.files(), before)
        (self.profile / "monsters/b/ai.json").unlink()
        before = self.files()
        missing = self.run_probe([{"kind": "options", "id": "b"}])[0]
        self.assertFalse(missing["ok"])
        self.assertIn("読めない仲間がいるためAIを変えられません", missing["message"])
        self.assertEqual(self.files(), before)


if __name__ == "__main__":
    unittest.main()
