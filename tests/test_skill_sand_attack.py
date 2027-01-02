"""すなかけ（sand_attack）と暗闇（blind）のPython正本動作を検証します。"""

# {
#   責務: [test_skill_sand_attack: sand_attackの命中低下・有限ターン解除・直接ダメージ0・耐性反映を確認します]
#   フィールド: []
# }
from __future__ import annotations

import json
import unittest
from pathlib import Path

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.status_effects import (
    BLIND_ACCURACY_MULTIPLIER,
    status_accuracy_multiplier,
    tick_status_durations,
)
from kadoka_quest.data.repository import GameRepository

import test_battle_status_cure as fixture

ROOT = Path(__file__).resolve().parents[1]


# {
#   責務: [_AttackRng: 乱数列と固定の分散値を返すテスト用乱数器です]
#   フィールド: [
#     _values: random()が順に返す浮動小数点数（list[float]）
#     _index: 次に返す位置（int）
#   ]
# }
class _AttackRng:
    # {
    #   責務: [__init__: 固定乱数列を保持します]
    #   処理: [1: valuesをコピーして位置を0へ初期化します]
    #   引数: [
    #     self: テスト用乱数器
    #     values: random()が順に返す浮動小数点数（list[float]）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def __init__(self, values: list[float]) -> None:
        self._values = list(values)
        self._index = 0

    # {
    #   責務: [random: 次の固定乱数を返します]
    #   処理: [1: 範囲内なら現在位置を返し、超過時は0.5を返します]
    #   引数: [self: テスト用乱数器]
    #   戻り値: [result: 0以上1未満の乱数（float）]
    # }
    def random(self) -> float:
        value = self._values[self._index] if self._index < len(self._values) else 0.5
        self._index += 1
        return value

    # {
    #   責務: [uniform: 固定のダメージ分散倍率1.0を返します]
    #   処理: [1: 上下限を受け取りつつ1.0を返します]
    #   引数: [
    #     self: テスト用乱数器
    #     _low: 下限（float）
    #     _high: 上限（float）
    #   ]
    #   戻り値: [result: 1.0（float）]
    # }
    def uniform(self, _low: float, _high: float) -> float:
        return 1.0


# {
#   責務: [SkillSandAttackTests: sand_attackのデータ定義とPython戦闘ルールを検証します]
#   フィールド: []
# }
class SkillSandAttackTests(unittest.TestCase):
    # {
    #   責務: [test_skill_definition_in_catalog: data/skills/skills.jsonの末尾にsand_attackが正しく定義されていることを確認します]
    #   処理: [1: skills.jsonを読み、末尾定義のkind/mp_cost/status_effectを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_skill_definition_in_catalog(self) -> None:
        skills = json.loads((ROOT / "data/skills/skills.json").read_text(encoding="utf-8"))["skills"]
        skill = skills[-1]
        self.assertEqual(skill["id"], "sand_attack")
        self.assertEqual(skill["display_name"], "すなかけ")
        self.assertEqual(skill["kind"], "status")
        self.assertEqual(skill["mp_cost"], 3)
        effect = skill["status_effect"]
        self.assertEqual(effect["id"], "blind")
        self.assertEqual(effect["display_name"], "暗闇")
        self.assertGreater(effect["chance"], 0.0)
        self.assertGreater(effect["duration"], 0)
        self.assertAlmostEqual(effect["accuracy_multiplier"], BLIND_ACCURACY_MULTIPLIER)

    # {
    #   責務: [test_accuracy_multiplier_and_finite_duration: blindで攻撃成功率が下がり、完全回避ではなく有限ターンで戻ることを確認します]
    #   処理: [
    #     1: blindの有無で明示乱数による命中・外れを比較します
    #     2: 3回のduration経過でblindが解除され命中率倍率が1.0へ戻ることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_accuracy_multiplier_and_finite_duration(self) -> None:
        normal_actor = fixture.make_combatant("normal", [])
        blind_actor = fixture.make_combatant(
            "blind",
            [],
            status_effects=[{"id": "blind", "display_name": "暗闇", "duration": 3, "accuracy_multiplier": 0.75}],
        )
        target = fixture.make_combatant("target", [])
        skill = {"id": "attack", "display_name": "こうげき", "kind": "physical", "power": 1.0}

        # 乱数0.8: 通常時は命中し、暗闇（命中率0.75）では外れる。
        miss_engine = fixture.make_engine([0.8, 0.5, 0.5])
        miss_engine.rng = _AttackRng([0.8, 0.8, 0.5])
        target.hp = target.stats["hp"]
        self.assertGreater(miss_engine._attack(normal_actor, target, skill, allow_counter=False), 0.0)
        target.hp = target.stats["hp"]
        self.assertEqual(miss_engine._attack(blind_actor, target, skill, allow_counter=False), 0.0)
        self.assertEqual(target.hp, target.stats["hp"])
        self.assertTrue(any("外れた" in line for line in miss_engine.log))

        # 乱数0.5: 暗闇でも0.75未満なら命中する（完全回避は保証しない）。
        hit_engine = fixture.make_engine([0.5, 0.5, 0.5])
        hit_engine.rng = _AttackRng([0.5, 0.5, 0.5])
        target.hp = target.stats["hp"]
        self.assertGreater(hit_engine._attack(blind_actor, target, skill, allow_counter=False), 0.0)
        self.assertLess(target.hp, target.stats["hp"])

        # 3ターン経過で期限切れになり、命中率倍率が1.0へ戻る。
        self.assertAlmostEqual(status_accuracy_multiplier(blind_actor.status_effects), 0.75)
        for expected_turns in (2, 1):
            remaining, expired = tick_status_durations(blind_actor.status_effects)
            self.assertEqual(expired, [])
            self.assertEqual(remaining[0]["duration"], expected_turns)
            blind_actor.status_effects = remaining
        remaining, expired = tick_status_durations(blind_actor.status_effects)
        self.assertEqual(remaining, [])
        self.assertEqual(expired, ["暗闇"])
        self.assertAlmostEqual(status_accuracy_multiplier(remaining), 1.0)

    # {
    #   責務: [test_sand_attack_no_direct_damage_and_respects_resistance: すなかけが直接ダメージを与えず状態耐性blindを参照することを確認します]
    #   処理: [
    #     1: immuneの敵には付与されず、normalの敵にはHP変化なしでblindが付与されます
    #     2: 3ラウンド経過後に自動解除されることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_sand_attack_no_direct_damage_and_respects_resistance(self) -> None:
        repository = GameRepository(ROOT / "data")
        sand_attack = repository.get_skills()["sand_attack"]

        ally = fixture.make_combatant("ally", [sand_attack])
        normal_enemy = fixture.make_combatant("enemy_normal", [])
        immune_enemy = fixture.make_combatant("enemy_immune", [])
        immune_enemy.status_resistances = {"blind": "immune"}

        engine = BattleEngine(repository, [], [], rng=_AttackRng([0.1, 0.1]), learning_enabled=False)
        engine.inference.choose = lambda *_args, **_kwargs: sand_attack
        engine.allies = [ally]
        engine.enemies = [normal_enemy, immune_enemy]

        hp_normal_before = normal_enemy.hp
        hp_immune_before = immune_enemy.hp
        engine._take_action(ally, [normal_enemy], [ally])
        self.assertEqual(normal_enemy.hp, hp_normal_before)
        self.assertTrue(any(effect.get("id") == "blind" for effect in normal_enemy.status_effects))

        # immune耐性は付与を拒否し、HPダメージも発生しない。
        self.assertFalse(engine._try_apply_status(immune_enemy, sand_attack["status_effect"]))
        self.assertEqual(immune_enemy.hp, hp_immune_before)
        self.assertEqual(immune_enemy.status_effects, [])

        # ラウンド末尾の経過で3回後に解除される。
        for _ in range(3):
            engine._tick_timed_statuses(normal_enemy)
        self.assertEqual(normal_enemy.status_effects, [])
        self.assertTrue(any("暗闇が解けた" in line for line in engine.log))


if __name__ == "__main__":
    unittest.main()
