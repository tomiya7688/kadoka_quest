# {
#   責務: [test_skill_focus: 「ためる」のデータ契約と次ターン限定の効果・消費タイミングを検証します]
#   フィールド: []
# }
from __future__ import annotations

import json
import unittest
from pathlib import Path
from unittest import mock

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.combatant import Combatant
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.data.data_validator import DataValidator
from kadoka_quest.data.repository import GameRepository

ROOT = Path(__file__).resolve().parents[1]


# {
#   責務: [_make_combatant: ためる検証用の満資源の戦闘個体を作ります]
#   処理: [1: 指定した攻撃力と防御力でCombatantを初期化します]
#   引数: [
#     identifier: 個体ID（str）
#     attack: 基礎攻撃力（int）
#     defense: 基礎防御力（int）
#   ]
#   戻り値: [result: 戦闘個体（Combatant）]
# }
def _make_combatant(identifier: str, attack: int = 20, defense: int = 10) -> Combatant:
    identity = {"id": identifier, "species_id": "slime", "name": identifier}
    stats = {"hp": 1000, "mp": 50, "attack": attack, "defense": defense, "magic": 10, "speed": 10}
    entry = Combatant(MonsterRecord(identity, {}), stats, [], {})
    entry.hp, entry.mp = 1000, 50
    return entry


# {
#   責務: [FocusSkillTests: 「ためる」のデータ定義・適用・解除タイミングを検証します]
#   フィールド: []
# }
class FocusSkillTests(unittest.TestCase):
    # {
    #   責務: [setUp: スキル定義辞書と検証用のBattleEngineを準備します]
    #   処理: [1: data/skills/skills.jsonを読み込み、乱数と学習を固定します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        document = json.loads((ROOT / "data/skills/skills.json").read_text(encoding="utf-8"))
        self.skills = {item["id"]: item for item in document["skills"]}
        self.engine = BattleEngine(GameRepository(ROOT / "data"), [], [], learning_enabled=False)
        self.engine.learning.learn = mock.Mock()
        self.engine.rng = mock.Mock()
        self.engine.rng.random.return_value = 0.999
        self.engine.rng.uniform.return_value = 1.0

    # {
    #   責務: [test_focus_definition_marks_next_turn: focusが自己対象・攻撃1.5倍・next_turn指定であることを検証します]
    #   処理: [1: skills.json内のfocus定義とDataValidatorの通過を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_focus_definition_marks_next_turn(self) -> None:
        focus = self.skills["focus"]
        self.assertEqual(focus["display_name"], "ためる")
        self.assertEqual(focus["target"], "self")
        self.assertEqual(focus["attack_multiplier"], 1.5)
        self.assertEqual(focus["duration_mode"], "next_turn")
        self.assertNotIn("duration_mode", self.skills["cheer"])
        self.assertNotIn("duration_mode", self.skills["baishiru"])
        issues = DataValidator(ROOT / "data").validate()
        self.assertEqual(issues, [])

    # {
    #   責務: [test_focus_applies_next_turn_and_clears_after_attack: 使用ターンは不消費、次の番で1.5倍適用、その次の番は1.0倍であることを検証します]
    #   処理: [1: focus→通常攻撃→通常攻撃を順に実行し、倍率とダメージを比較します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_focus_applies_next_turn_and_clears_after_attack(self) -> None:
        actor = _make_combatant("a1", attack=20, defense=5)
        target = _make_combatant("e1", attack=10, defense=10)
        actor.skills = [self.skills["focus"], self.skills["attack"]]

        self.engine.inference.choose = mock.Mock(return_value=self.skills["focus"])
        self.engine._take_action(actor, [target], [actor])
        self.assertEqual(actor.attack_multiplier, 1.5)
        self.assertTrue(actor.attack_multiplier_expires_after_action)

        hp_before_boosted = target.hp
        self.engine.inference.choose = mock.Mock(return_value=self.skills["attack"])
        self.engine._take_action(actor, [target], [actor])
        boosted_damage = hp_before_boosted - target.hp
        self.assertEqual(actor.attack_multiplier, 1.0)
        self.assertFalse(actor.attack_multiplier_expires_after_action)

        hp_before_plain = target.hp
        self.engine._take_action(actor, [target], [actor])
        plain_damage = hp_before_plain - target.hp
        self.assertGreater(boosted_damage, plain_damage)
        self.assertEqual(actor.attack_multiplier, 1.0)

    # {
    #   責務: [test_focus_expires_after_non_attack_action: 次の番で防御・回復・魔法を選んでも行動後に解除されることを検証します]
    #   処理: [1: focusの次の番に非物理スキルを実行し、倍率が1.0へ戻ることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_focus_expires_after_non_attack_action(self) -> None:
        for skill_id in ("defend", "small_heal", "fireball"):
            with self.subTest(skill_id=skill_id):
                actor = _make_combatant("a1")
                target = _make_combatant("e1")
                self.engine.inference.choose = mock.Mock(return_value=self.skills["focus"])
                self.engine._take_action(actor, [target], [actor])
                self.assertEqual(actor.attack_multiplier, 1.5)

                self.engine.inference.choose = mock.Mock(return_value=self.skills[skill_id])
                self.engine._take_action(actor, [target], [actor])
                self.assertEqual(actor.attack_multiplier, 1.0)
                self.assertFalse(actor.attack_multiplier_expires_after_action)

    # {
    #   責務: [test_focus_recast_keeps_next_turn_and_cheer_persists: focus再使用時は持ち越し、cheerは非物理行動後も維持することを検証します]
    #   処理: [1: focus再使用とcheer後のdefendで倍率の残り方を比較します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_focus_recast_keeps_next_turn_and_cheer_persists(self) -> None:
        actor = _make_combatant("a1")
        target = _make_combatant("e1")
        self.engine.inference.choose = mock.Mock(return_value=self.skills["focus"])
        self.engine._take_action(actor, [target], [actor])
        self.engine._take_action(actor, [target], [actor])
        self.assertEqual(actor.attack_multiplier, 1.5)
        self.assertTrue(actor.attack_multiplier_expires_after_action)

        cheered = _make_combatant("a2")
        self.engine.inference.choose = mock.Mock(return_value=self.skills["cheer"])
        self.engine._take_action(cheered, [target], [cheered])
        self.assertEqual(cheered.attack_multiplier, 1.2)
        self.assertFalse(cheered.attack_multiplier_expires_after_action)
        self.engine.inference.choose = mock.Mock(return_value=self.skills["defend"])
        self.engine._take_action(cheered, [target], [cheered])
        self.assertEqual(cheered.attack_multiplier, 1.2)

    # {
    #   責務: [test_validator_rejects_invalid_duration_mode: 不正なduration_modeをDataValidatorが検出することを検証します]
    #   処理: [1: 定義に未知のduration_modeを与えて_validate_skillsを呼び出します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_validator_rejects_invalid_duration_mode(self) -> None:
        validator = DataValidator(ROOT / "data")
        validator._validate_skills(
            {"focus": {"id": "focus", "kind": "buff", "mp_cost": 2, "duration_mode": "always"}},
            ROOT / "data/skills/skills.json",
            {"buff"},
            set(),
        )
        self.assertIn("skill.duration_mode_unknown", [issue["code"] for issue in validator.issues])


if __name__ == "__main__":
    unittest.main()
