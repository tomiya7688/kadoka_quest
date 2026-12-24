"""回復施設（宿屋）が味方のHP・MPを全快にし、保存・読込で保たれることを確認します（Issue 359）。"""

# {
#   責務: [test_gdscript_inn_heal: 全快の純粋関数と、実Godotのフィールドでの宿屋イベントを検査します]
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
#   責務: [InnHealTests: 宿屋の全快を実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real inn heal check")
class InnHealTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_gd: 資源をimportしてから指定のGDScriptを実行し、標準出力と終了コードを返します]
    #   処理: [1: import後に専用セーブ領域でスクリプトを実行します]
    #   引数: [
    #     self: テストケース
    #     script: res://からのスクリプトパス（str）
    #   ]
    #   戻り値: [result: 実行結果（CompletedProcess）]
    # }
    def run_gd(self, script):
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
    #   責務: [run_probe: 宿屋のprobeを実行し、結果の辞書を返します]
    #   処理: [1: 終了コードと結果行を検査して復号します]
    #   引数: [self: テストケース]
    #   戻り値: [result: probeの結果（dict）]
    # }
    def run_probe(self):
        result = self.run_gd("res://tests/run_inn_heal_probe.gd")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_INN_HEAL_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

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
    #   責務: [test_heal_updates_clears_all_saved_and_ignores_unsaved: 全快の更新が保存済みの全員を消し、未保存や不正な項目に触れないことを確認します]
    #   処理: [1: 純粋関数を実行するGDScriptを実行し、出力を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_heal_updates_clears_all_saved_and_ignores_unsaved(self):
        script = ROOT / "gdscript" / "tests" / "run_inn_heal_contract_probe.gd"
        self.assertTrue(script.exists())
        result = self.run_gd("res://tests/run_inn_heal_contract_probe.gd")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_INN_CONTRACT_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload["all"], {"a": None, "b": None})
        self.assertEqual(payload["empty"], {})
        self.assertEqual(payload["invalid_only"], {})
        self.assertEqual(payload["applied"], {"b": {"hp": 5, "mp": 1}})

    # {
    #   責務: [test_inn_heals_saves_and_persists_across_load: 宿屋で保存済みの減ったHP・MPが全快になり、保存・再戦で保たれることを確認します]
    #   処理: [1: m1だけ保存値を持つセーブでprobeを実行し、保存内容・表示・再戦開始値・二回目の使用を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_inn_heals_saves_and_persists_across_load(self):
        seeded = self.seed_party(party_resources={"m1": {"hp": 3, "mp": 0}})
        payload = self.run_probe()
        self.assertEqual(payload["inn"]["id"], "greenwood_inn")
        self.assertEqual(payload["saved_before"]["party_resources"], {"m1": {"hp": 3, "mp": 0}})
        self.assertEqual(payload["status_first"], "宿屋で休んだ。体力が回復した。")
        saved = payload["saved_after"]
        self.assertEqual(saved["party_resources"], {}, "保存値が消えて全快に戻る")
        for key in ("revive_point", "current_party"):
            self.assertEqual(saved[key], seeded[key], "宿屋の保存で他の項目を変えない: " + key)
        # 版1の旧セーブは保存で版2へ移り、本編の印（偽）が足されます。ほかの印は残ります。
        self.assertEqual(saved["schema_version"], 2)
        self.assertEqual(saved["flags"], {**seeded["flags"], "story.main_complete": False}, "宿屋の保存で他の印を変えない")
        for member_id in ("m1", "m2"):
            self.assertIsNone(saved["party_resources"].get(member_id), "保存済みの資源が消えて null になる: " + member_id)
        self.assertTrue(payload["opened"], payload)
        self.assertEqual(set(payload["battle_start"]), {"m1", "m2"})
        for member in payload["battle_start"].values():
            self.assertEqual(member["hp"], member["max_hp"], "読み直した保存から全快で始まる")
            self.assertEqual(member["mp"], member["max_mp"])
        self.assertEqual(payload["status_second"], "宿屋で休んだ。体力が回復した。", "何度でも使える")

    # {
    #   責務: [test_all_fallen_party_has_no_encounter_until_inn: 全員が戦闘不能なら野生戦が起こらず、宿屋で休むと全快で出られることを確認します]
    #   処理: [1: 二体ともHP0のセーブでprobeを実行し、遭遇の拒否・案内・保存の不変・宿屋後の開始値を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_all_fallen_party_has_no_encounter_until_inn(self):
        down = {"m1": {"hp": 0, "mp": 0}, "m2": {"hp": 0, "mp": 2}}
        self.seed_party(party_resources=down)
        result = self.run_gd("res://tests/run_inn_revive_probe.gd")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_INN_REVIVE_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertFalse(payload["opened_down"], payload)
        self.assertTrue(payload["no_scene"], payload)
        self.assertEqual(payload["status_down"], "戦える仲間がいません。")
        self.assertEqual(payload["saved_down"]["party_resources"], down)
        self.assertTrue(payload["opened_after"], payload)
        self.assertEqual(set(payload["battle_start"]), {"m1", "m2"})
        for member in payload["battle_start"].values():
            self.assertGreater(member["max_hp"], 0)
            self.assertEqual(member["hp"], member["max_hp"])
            self.assertEqual(member["mp"], member["max_mp"])

    # {
    #   責務: [test_existing_save_at_inn_position_still_loads: 宿屋の位置（22,8）にある既存セーブが、占有で拒否されず読み込めることを確認します]
    #   処理: [1: greenwoodの（22,8）にいるセーブでprobeを実行し、使用前の保存内容が読めることと、宿屋イベントが通行を塞がないことを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_existing_save_at_inn_position_still_loads(self):
        self.seed_party(map_id="greenwood", player={"x": 22, "y": 8}, party_resources={"m1": {"hp": 3, "mp": 0}})
        payload = self.run_probe()
        self.assertFalse(payload["inn"].get("blocking", False), "宿屋の位置は以前から通行できるため塞がない")
        self.assertEqual(payload["saved_before"].get("player"), {"x": 22, "y": 8}, "blocked_positionで拒否されず読める")
        self.assertEqual(payload["saved_after"]["party_resources"], {})


if __name__ == "__main__":
    unittest.main()
