"""Issue #333 root_bind（ねっこしばり）のPython正本とGodot実機プローブのテスト。"""

# {
#   責務: [test_skill_root_bind: root_bindの単体拘束判定・直接ダメージ0・耐性反映・麻痺/眠り/速度バフとの独立性・Godot実機動作を検証します]
#   フィールド: []
# }
from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
from types import SimpleNamespace
import unittest

import test_battle_status_cure as status_fixture
from kadoka_quest.core.status_effects import has_status

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE", "")


# {
#   責務: [_root_bind_skill: 正規skills.jsonからroot_bindの定義を読み出します]
#   処理: [1: data/skills/skills.jsonをUTF-8で読み、idがroot_bindの項目を返します]
#   引数: []
#   戻り値: [result: root_bindのスキル定義（dict）]
# }
def _root_bind_skill() -> dict:
    data = json.loads((ROOT / "data/skills/skills.json").read_text(encoding="utf-8-sig"))
    return next(item for item in data["skills"] if item["id"] == "root_bind")


# {
#   責務: [RootBindPythonTests: Python正本におけるroot_bindの挙動を検証します]
#   フィールド: []
# }
class RootBindPythonTests(unittest.TestCase):
    # {
    #   責務: [test_canonical_definition: 正規skills.jsonのroot_bind定義を確認します]
    #   処理: [1: id・display_name・kind・power非保持・status_effectの期待値を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_canonical_definition(self):
        skill = _root_bind_skill()
        self.assertEqual(skill["display_name"], "ねっこしばり")
        self.assertEqual(skill["kind"], "status")
        self.assertNotIn("power", skill)
        self.assertEqual(skill.get("target", "enemy"), "enemy")
        self.assertEqual(skill["status_effect"]["id"], "bind")
        self.assertEqual(skill["status_effect"]["display_name"], "拘束")
        self.assertGreater(skill["status_effect"]["chance"], 0.0)

    # {
    #   責務: [test_single_enemy_bind_without_damage_or_speed_change: 敵単体へ拘束を付与し、HPダメージ0かつ速度倍率を変えないことを確認します]
    #   処理: [1: 味方と敵2体で実行し、低HP割合の敵1体のみ拘束が付与されHPと速度倍率が変わらないことを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_single_enemy_bind_without_damage_or_speed_change(self):
        skill = _root_bind_skill()
        engine = status_fixture.make_engine([0.0])
        actor = status_fixture.make_combatant("actor", [skill], hp=100)
        actor.mp = 20
        enemy_primary = status_fixture.make_combatant("enemy_primary", [], hp=100)
        enemy_primary.hp = 80
        enemy_other = status_fixture.make_combatant("enemy_other", [], hp=100)

        engine._take_action(actor, [enemy_primary, enemy_other], [actor])

        self.assertTrue(has_status(enemy_primary.status_effects, "bind"))
        self.assertFalse(has_status(enemy_other.status_effects, "bind"))
        self.assertFalse(has_status(actor.status_effects, "bind"))
        self.assertEqual((actor.hp, enemy_primary.hp, enemy_other.hp), (100, 80, 100))
        self.assertEqual(actor.mp, 20 - int(skill["mp_cost"]))
        self.assertEqual(enemy_primary.speed_multiplier, 1.0)
        self.assertFalse(has_status(enemy_primary.status_effects, "paralysis"))
        self.assertFalse(has_status(enemy_primary.status_effects, "sleep"))

    # {
    #   責務: [test_resistances_reflected: weak/normal/strong/immuneとresistancesフォールバックが付与判定へ反映されることを確認します]
    #   処理: [1: chance=0.6に対してroll=0.45で、weak(0.75)・normal(0.6)は成功しstrong(0.3)・immune(0.0)は失敗することを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_resistances_reflected(self):
        skill = _root_bind_skill()
        cases = [
            ({"bind": "weak"}, {}, True),
            ({}, {"bind": "normal"}, True),
            ({}, {"bind": "strong"}, False),
            ({"bind": "immune"}, {"bind": "weak"}, False),
        ]
        for status_res, elem_res, expected in cases:
            with self.subTest(status_res=status_res, elem_res=elem_res):
                engine = status_fixture.make_engine([0.45])
                target = status_fixture.make_combatant("target", [], hp=100)
                target.status_resistances = status_res
                target.resistances = elem_res

                applied = engine._try_apply_status(target, skill["status_effect"])

                self.assertEqual(applied, expected)
                self.assertEqual(has_status(target.status_effects, "bind"), expected)
                self.assertEqual(target.hp, 100)

    # {
    #   責務: [test_distinct_from_paralysis_and_sleep: 既に麻痺・眠り状態の対象にも独立したbind状態として付与できることを確認します]
    #   処理: [1: paralysisとsleepを持つ対象へroot_bindを適用し、3状態が独立して併存することを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_distinct_from_paralysis_and_sleep(self):
        skill = _root_bind_skill()
        engine = status_fixture.make_engine([0.1])
        target = status_fixture.make_combatant("target", [], hp=100, status_effects=["paralysis", "sleep"])

        applied = engine._try_apply_status(target, skill["status_effect"])

        self.assertTrue(applied)
        self.assertTrue(has_status(target.status_effects, "paralysis"))
        self.assertTrue(has_status(target.status_effects, "sleep"))
        self.assertTrue(has_status(target.status_effects, "bind"))

    # {
    #   責務: [test_stub_without_resistance_attributes_does_not_fail: 耐性属性を持たないSimpleNamespaceスタブでAttributeErrorにならないことを確認します]
    #   処理: [1: status_resistances/resistancesを持たない対象へ_try_apply_statusを呼び、通常耐性として拘束が付与されることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_stub_without_resistance_attributes_does_not_fail(self):
        skill = _root_bind_skill()
        engine = status_fixture.make_engine([0.1])
        stub = SimpleNamespace(name="stub", status_effects=[])
        applied = engine._try_apply_status(stub, skill["status_effect"])
        self.assertTrue(applied)
        self.assertTrue(has_status(stub.status_effects, "bind"))


# {
#   責務: [RootBindGodotTests: 実Godotでroot_bindの単体拘束付与・耐性反映・無ダメージを検証します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for real Godot root_bind probe")
class RootBindGodotTests(unittest.TestCase):
    # {
    #   責務: [test_godot_root_bind_probe: 実Godotスクリプトを実行し、終了コード0と成功出力を確認します]
    #   処理: [1: gdscript/tests/run_root_bind_probe.gdをheadlessで起動し、失敗一覧が空であることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_godot_root_bind_probe(self):
        command = [
            GODOT,
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "-s",
            "res://tests/run_root_bind_probe.gd",
        ]
        completed = subprocess.run(command, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
        self.assertEqual(completed.returncode, 0, f"stdout:\n{completed.stdout}\nstderr:\n{completed.stderr}")
        self.assertIn("KADOKA_ROOT_BIND_OK", completed.stdout)
