"""戦闘後の味方の現在HP・MPが保存・読込で持ち越されることを、実Godotのフィールドで確認します。"""

# {
#   責務: [test_gdscript_party_hp: 戦闘後HP持ち越し（Issue 370）の保存・再戦・後方互換を検査します]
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
#   責務: [PartyHpTests: 戦闘後のHP・MP保存を実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real party HP check")
class PartyHpTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_probe: 資源をimportしてからprobeを実行し、結果の辞書を返します]
    #   処理: [1: import後に専用セーブ領域でprobeを実行し、終了コードと出力の結果行を検査して復号します。probeが戦闘の未決着（error）や勝者なしを報告したら失敗にします]
    #   引数: [self: 専用の内容フォルダを持つテストケース]
    #   戻り値: [result: probeの結果（dict）]
    # }
    def run_probe(self):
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
        )
        result = subprocess.run(
            [godot, "--headless", "--path", str(ROOT / "gdscript"), "--script", "res://tests/run_party_hp_probe.gd"],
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
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_PARTY_HP_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertNotIn("error", payload, payload)
        self.assertIn(payload["winner"], ("allies", "enemies"), "戦闘が決着していません: " + str(payload["winner"]))
        return payload

    # {
    #   責務: [seed_party: 二体のパーティを持つ検証用セーブを作ります]
    #   処理: [1: 個体m1・m2を作り、指定の追加項目つきのstate.jsonを作ります]
    #   引数: [
    #     self: テストケース
    #     extra: state.jsonへ足す項目（dict）
    #   ]
    #   戻り値: [result: 作ったstate（dict）]
    # }
    def seed_party(self, **extra):
        self.seed_record("m1")
        self.seed_record("m2")
        return self.seed_state(current_party=["m1", "m2"], **extra)

    # {
    #   責務: [test_old_save_without_hp_starts_full_then_keeps_hp_after_battle: HP項目の無い旧セーブが全快で始まり、戦闘後のHP・MPが保存されて再戦へ持ち越されることを確認します]
    #   処理: [1: 旧形式のセーブで一回戦い、保存内容・他の項目の保持・二回目の開始値を照合する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_old_save_without_hp_starts_full_then_keeps_hp_after_battle(self):
        seeded = self.seed_party()
        self.assertNotIn("party_resources", seeded)
        payload = self.run_probe()
        self.assertTrue(payload["opened_first"], payload)
        self.assertEqual(payload["party_resources_before"], {})
        for member in payload["first_start"].values():
            self.assertEqual(member["hp"], member["max_hp"], "旧セーブは能力値の全快で始まる")
            self.assertEqual(member["mp"], member["max_mp"])
        self.assertEqual(payload["winner"], "allies", payload)
        saved = payload["saved_after_finish"]
        for key in ("revive_point", "player", "map_id", "current_party"):
            self.assertEqual(saved[key], seeded[key], "戦闘後の保存で他の項目を変えない: " + key)
        # 版1の旧セーブは保存で版2へ移り、本編の印（偽）が足されます。ほかの印は残ります。
        self.assertEqual(saved["schema_version"], 2)
        self.assertEqual(saved["flags"], {**seeded["flags"], "story.main_complete": False}, "戦闘後の保存で他の印を変えない")
        self.assertEqual(set(saved["party_resources"]), {"m1", "m2"})
        for member_id, member in payload["first_end"].items():
            self.assertEqual(saved["party_resources"][member_id], {"hp": member["hp"], "mp": member["mp"]})
        self.assertEqual(saved["party_resources"], payload["snapshot_after_finish"])
        self.assertTrue(payload["closed"], payload)
        self.assertTrue(payload["opened_second"], payload)
        for member_id, member in payload["second_start"].items():
            expected = saved["party_resources"][member_id]
            self.assertEqual({"hp": member["hp"], "mp": member["mp"]}, expected, "再戦は保存したHP・MPで始まる")

    # {
    #   責務: [test_saved_hp_is_used_and_invalid_entries_are_ignored: 保存済みHPで戦闘が始まり、不正な項目は全快として扱われることを確認します]
    #   処理: [1: m1に正常値、m2に不正値を保存した状態で戦闘を開始し、開始値を照合する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_saved_hp_is_used_and_invalid_entries_are_ignored(self):
        self.seed_party(party_resources={"m1": {"hp": 3, "mp": 0}, "m2": {"hp": -4, "mp": "x"}})
        payload = self.run_probe()
        self.assertEqual(payload["party_resources_before"], {"m1": {"hp": 3, "mp": 0}})
        first = payload["first_start"]
        self.assertEqual({"hp": first["m1"]["hp"], "mp": first["m1"]["mp"]}, {"hp": 3, "mp": 0})
        self.assertEqual(first["m2"]["hp"], first["m2"]["max_hp"])
        self.assertEqual(first["m2"]["mp"], first["m2"]["max_mp"])
        saved = payload["saved_after_finish"]["party_resources"]
        self.assertLessEqual(saved["m1"]["hp"], 3, "戦闘後も減ったHPが残る")
        end = payload["first_end"]["m1"]
        self.assertEqual(saved["m1"], {"hp": end["hp"], "mp": end["mp"]}, "戦闘の終わりの値をそのまま保存する")
        second = payload["second_start"]
        self.assertEqual({"hp": second["m1"]["hp"], "mp": second["m1"]["mp"]}, saved["m1"])

    # {
    #   責務: [test_fallen_member_stays_down_without_turn_or_experience: 倒れた先頭の仲間がHP0のまま持ち越され、番が来ず、経験値を得ず、残りの仲間で勝てることを確認します]
    #   処理: [1: m1をHP0で保存して戦い、開始値・番の来た味方・保存値・経験値・再戦の開始値を照合する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_fallen_member_stays_down_without_turn_or_experience(self):
        self.seed_party(party_resources={"m1": {"hp": 0, "mp": 0}})
        payload = self.run_probe()
        self.assertTrue(payload["opened_first"], payload)
        self.assertEqual(payload["first_start"]["m1"]["hp"], 0)
        self.assertTrue(payload["actors"], payload)
        self.assertEqual(set(payload["actors"]), {"m2"}, "倒れた仲間に番は来ない")
        self.assertEqual(payload["winner"], "allies", payload)
        self.assertEqual(payload["saved_after_finish"]["party_resources"]["m1"], {"hp": 0, "mp": 0})
        self.assertEqual(payload["second_start"]["m1"]["hp"], 0, "読み直しても倒れたまま")
        fallen = json.loads((self.profile / "monsters" / "m1" / "monster.json").read_text(encoding="utf-8"))
        standing = json.loads((self.profile / "monsters" / "m2" / "monster.json").read_text(encoding="utf-8"))
        self.assertEqual((fallen["level"], fallen["experience"]), (42, 17), "倒れた仲間は経験値を得ない")
        self.assertNotEqual((standing["level"], standing["experience"]), (42, 17), "立っている仲間は得る")


if __name__ == "__main__":
    unittest.main()
