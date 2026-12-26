"""戦闘後のHP・MPの保存が失敗した時の残りと書直しを、実Godotのフィールドで確認します（Issue #421）。"""

# {
#   責務: [test_gdscript_hp_retry: 本当に保存を失敗させ、次の戦闘・宿屋・道具・読込の扱いを検査します]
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
#   責務: [HpRetryTests: HP・MPの保存の失敗と書直しを実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real HP retry check")
class HpRetryTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_probe: 二体のパーティを作り、資源をimportしてから指定場面のprobeを実行します]
    #   処理: [1: セーブを作り、import後にprobeを実行し、終了コードと結果行を検査して復号します]
    #   引数: [
    #     self: テストケース
    #     scenario: 場面の名前（str）
    #     extra: state.jsonへ足す項目（dict）
    #   ]
    #   戻り値: [result: probeの結果（dict）]
    # }
    def run_probe(self, scenario, **extra):
        self.seed_record("m1")
        self.seed_record("m2")
        self.seed_state(current_party=["m1", "m2"], **extra)
        self.write("items/items.json", {"schema_version": 1, "items": {"apple": 1}})
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_SAVE_DIR=str(self.legacy),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
        )
        for arguments in (
            ["--editor", "--import", "--quit"],
            ["--script", "res://tests/run_hp_retry_probe.gd", "--", scenario],
        ):
            result = subprocess.run(
                [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), *arguments],
                cwd=self.content,
                env=environment,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=120,
                check=False,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_HP_RETRY_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertTrue(payload["opened"], payload)
        return payload

    # {
    #   責務: [assert_fallen_in_next_battle: 保存できなくても、倒れた仲間がHP0で次の戦闘に入ることを確認します]
    #   処理: [1: 保存が失敗している事と、二回目の戦闘の開始値を照合します]
    #   引数: [
    #     self: テストケース
    #     payload: probeの結果（dict）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def assert_fallen_in_next_battle(self, payload):
        self.assertIn("HP・MPの保存失敗", payload["status"])
        self.assertEqual(payload["saved_after_first"], {})
        self.assertTrue(payload["opened_second"], payload)
        self.assertEqual(payload["second_start"]["m2"]["hp"], 0, payload)
        first = payload["second_start"]["m1"]
        self.assertEqual(first["hp"], first["max_hp"] - 5, payload)

    # {
    #   責務: [test_victory_keeps_unsaved_hp: 勝利の保存が失敗し続けても次の戦闘へ値が持ち越されることを確認します]
    #   処理: [1: victoryの場面を実行して照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_victory_keeps_unsaved_hp(self):
        self.assert_fallen_in_next_battle(self.run_probe("victory"))

    # {
    #   責務: [test_escape_keeps_unsaved_hp: 逃走の保存が失敗し続けても次の戦闘へ値が持ち越されることを確認します]
    #   処理: [1: escapeの場面を実行して照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_escape_keeps_unsaved_hp(self):
        self.assert_fallen_in_next_battle(self.run_probe("escape"))

    # {
    #   責務: [test_defeat_starts_full_when_delete_fails: 全滅の保存値の削除が失敗しても、次の戦闘が全快で始まることを確認します]
    #   処理: [1: 減った保存値を持つセーブで全滅させ、二回目の開始値を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_defeat_starts_full_when_delete_fails(self):
        down = {"m1": {"hp": 3, "mp": 0}, "m2": {"hp": 1, "mp": 0}}
        payload = self.run_probe("defeat", party_resources=down)
        self.assertIn("HP・MPの保存失敗", payload["status"])
        self.assertEqual(payload["saved_after_first"], down)
        self.assertTrue(payload["opened_second"], payload)
        for member in payload["second_start"].values():
            self.assertEqual((member["hp"], member["mp"]), (member["max_hp"], member["max_mp"]), payload)

    # {
    #   責務: [test_later_write_saves_and_clears_pending: 後の書直しが成功すると保存内容に反映され、残りが空になることを確認します]
    #   処理: [1: 決着時と戻る時だけ失敗させ、次の戦闘の前の書直しを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_later_write_saves_and_clears_pending(self):
        payload = self.run_probe("recover")
        self.assertIn("HP・MPの保存失敗", payload["status"])
        self.assertEqual(payload["saved_after_first"], {})
        self.assertEqual(payload["saved_after_second"]["m2"]["hp"], 0, payload)
        self.assertEqual(payload["second_start"]["m2"]["hp"], 0, payload)
        self.assertTrue(payload["pending_empty"], payload)

    # {
    #   責務: [test_inn_is_refused_until_pending_is_written: 書けない間は宿屋を拒否し、書ければ休めることを確認します]
    #   処理: [1: innの場面を実行し、拒否の文言・保存の不変・回復後の空を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_inn_is_refused_until_pending_is_written(self):
        payload = self.run_probe("inn")
        self.assertIn("回復できません: HP・MPの保存失敗", payload["refused_status"])
        self.assertEqual(payload["refused_saved"], {})
        self.assertEqual(payload["rested_status"], "休んだ。")
        self.assertEqual(payload["rested_saved"], {})
        self.assertTrue(payload["pending_empty"], payload)

    # {
    #   責務: [test_item_is_refused_until_pending_is_written: 書けない間は道具を減らさず拒否し、書ければ使えることを確認します]
    #   処理: [1: itemの場面を実行し、所持数・保存内容・残りを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_item_is_refused_until_pending_is_written(self):
        payload = self.run_probe("item")
        self.assertFalse(payload["refused_members"]["ok"], payload)
        self.assertFalse(payload["refused"]["ok"], payload)
        self.assertIn("保存できていません", payload["refused"]["message"])
        self.assertEqual(payload["refused_items"]["apple"], 1)
        self.assertTrue(payload["used"]["ok"], payload)
        self.assertEqual(payload["used_items"].get("apple", 0), 0)
        self.assertEqual(payload["used_saved"]["m2"]["hp"], 0, payload)
        self.assertIn("m1", payload["used_saved"])
        self.assertTrue(payload["pending_empty"], payload)

    # {
    #   責務: [test_loading_a_save_discards_pending: セーブを読み込むと残りが消え、保存値から始まることを確認します]
    #   処理: [1: loadの場面を実行し、二回目の開始値と残りを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_loading_a_save_discards_pending(self):
        payload = self.run_probe("load")
        self.assertTrue(payload["loaded"], payload)
        for member in payload["second_start"].values():
            self.assertEqual(member["hp"], member["max_hp"], payload)
        self.assertTrue(payload["pending_empty"], payload)


if __name__ == "__main__":
    unittest.main()
