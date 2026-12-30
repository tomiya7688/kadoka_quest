"""Issue #26 release_toxin（毒素を出す）のPython正本とGodot実機プローブのテスト。"""

# {
#   責務: [test_skill_release_toxin: release_toxinの全体毒判定・直接ダメージ0・耐性反映・Godot実機動作を検証します]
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
#   責務: [_release_toxin_skill: 正規skills.jsonからrelease_toxinの定義を読み出します]
#   処理: [1: data/skills/skills.jsonをUTF-8で読み、idがrelease_toxinの項目を返します]
#   引数: []
#   戻り値: [result: release_toxinのスキル定義（dict）]
# }
def _release_toxin_skill() -> dict:
    data = json.loads((ROOT / "data/skills/skills.json").read_text(encoding="utf-8-sig"))
    return next(item for item in data["skills"] if item["id"] == "release_toxin")


# {
#   責務: [ReleaseToxinPythonTests: Python正本におけるrelease_toxinの挙動を検証します]
#   フィールド: []
# }
class ReleaseToxinPythonTests(unittest.TestCase):
    # {
    #   責務: [test_canonical_definition: 正規skills.jsonのrelease_toxin定義を確認します]
    #   処理: [1: id・display_name・kind・target・status_effectの期待値を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_canonical_definition(self):
        skill = _release_toxin_skill()
        self.assertEqual(skill["display_name"], "毒素を出す")
        self.assertEqual(skill["kind"], "status")
        self.assertEqual(skill["target"], "all")
        self.assertEqual(skill["status_effect"]["id"], "poison")
        self.assertGreater(skill["status_effect"]["chance"], 0.0)

    # {
    #   責務: [test_all_living_combatants_evaluated_without_damage: 敵味方の全生存個体（使用者含む）が判定され、直接ダメージが0であることを確認します]
    #   処理: [1: 味方2（うち1人使用者）と敵2（うち1人死亡）で実行し、生存者のみ毒付与かつHP不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_all_living_combatants_evaluated_without_damage(self):
        skill = _release_toxin_skill()
        engine = status_fixture.make_engine([0.0, 0.0, 0.0, 0.0])
        actor = status_fixture.make_combatant("actor", [skill], hp=100)
        actor.mp = 20
        ally = status_fixture.make_combatant("ally", [], hp=100)
        enemy_alive = status_fixture.make_combatant("enemy_alive", [], hp=100)
        enemy_dead = status_fixture.make_combatant("enemy_dead", [], hp=100)
        enemy_dead.hp = 0

        engine._take_action(actor, [enemy_alive, enemy_dead], [actor, ally])

        self.assertTrue(has_status(actor.status_effects, "poison"))
        self.assertTrue(has_status(ally.status_effects, "poison"))
        self.assertTrue(has_status(enemy_alive.status_effects, "poison"))
        self.assertFalse(has_status(enemy_dead.status_effects, "poison"))
        self.assertEqual((actor.hp, ally.hp, enemy_alive.hp, enemy_dead.hp), (100, 100, 100, 0))
        self.assertEqual(actor.mp, 20 - int(skill["mp_cost"]))

    # {
    #   責務: [test_resistances_reflected_per_target: weak/normal/strong/immuneとresistancesフォールバックが個別判定へ反映されることを確認します]
    #   処理: [1: chance=0.6に対してroll=0.45で、weak(0.75)・normal(0.6)のみ成功しstrong(0.3)・immune(0.0)が失敗することを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_resistances_reflected_per_target(self):
        skill = _release_toxin_skill()
        engine = status_fixture.make_engine([0.45, 0.45, 0.45, 0.45])
        actor = status_fixture.make_combatant("weak_actor", [skill], hp=100)
        actor.mp = 20
        actor.status_resistances = {"poison": "weak"}
        ally_normal = status_fixture.make_combatant("normal_ally", [], hp=100)
        ally_normal.status_resistances = {}
        ally_normal.resistances = {"poison": "normal"}
        enemy_strong = status_fixture.make_combatant("strong_enemy", [], hp=100)
        enemy_strong.status_resistances = {}
        enemy_strong.resistances = {"poison": "strong"}
        enemy_immune = status_fixture.make_combatant("immune_enemy", [], hp=100)
        enemy_immune.status_resistances = {"poison": "immune"}
        enemy_immune.resistances = {"poison": "weak"}

        engine._take_action(actor, [enemy_strong, enemy_immune], [actor, ally_normal])

        self.assertTrue(has_status(actor.status_effects, "poison"))
        self.assertTrue(has_status(ally_normal.status_effects, "poison"))
        self.assertFalse(has_status(enemy_strong.status_effects, "poison"))
        self.assertFalse(has_status(enemy_immune.status_effects, "poison"))
        self.assertEqual((actor.hp, ally_normal.hp, enemy_strong.hp, enemy_immune.hp), (100, 100, 100, 100))

    # {
    #   責務: [test_stub_without_resistance_attributes_does_not_fail: 耐性属性を持たないSimpleNamespaceスタブでAttributeErrorにならないことを確認します]
    #   処理: [1: status_resistances/resistancesを持たない対象へ_try_apply_statusを呼び、通常耐性として付与されることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_stub_without_resistance_attributes_does_not_fail(self):
        skill = _release_toxin_skill()
        engine = status_fixture.make_engine([0.1])
        stub = SimpleNamespace(name="stub", status_effects=[])
        applied = engine._try_apply_status(stub, skill["status_effect"])
        self.assertTrue(applied)
        self.assertTrue(has_status(stub.status_effects, "poison"))


# {
#   責務: [ReleaseToxinGodotTests: 実Godotでrelease_toxinの全体付与・耐性反映・無ダメージを検証します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for real Godot release_toxin probe")
class ReleaseToxinGodotTests(unittest.TestCase):
    # {
    #   責務: [test_godot_release_toxin_probe: 実Godotスクリプトを実行し、終了コード0と成功出力を確認します]
    #   処理: [1: gdscript/tests/run_release_toxin_probe.gdをheadlessで起動し、失敗一覧が空であることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_godot_release_toxin_probe(self):
        command = [
            GODOT,
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "-s",
            "res://tests/run_release_toxin_probe.gd",
        ]
        completed = subprocess.run(command, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
        self.assertEqual(completed.returncode, 0, f"stdout:\n{completed.stdout}\nstderr:\n{completed.stderr}")
        self.assertIn("KADOKA_RELEASE_TOXIN_OK", completed.stdout)
