# {
#   責務: [test_combatant_init: Combatant初期化時のHP/MPの0保持とNone補完を検証します]
#   フィールド: []
# }
from __future__ import annotations

import unittest

from kadoka_quest.core.combatant import Combatant
from kadoka_quest.core.monster import MonsterRecord


# {
#   責務: [make_record: テスト用の最小限のMonsterRecordを生成します]
#   処理: [1: 固定ID・種族・名前・レベルを持つMonsterRecordを返します]
#   引数: []
#   戻り値: [result: テスト用MonsterRecord（MonsterRecord）]
# }
def make_record() -> MonsterRecord:
    return MonsterRecord(
        {"id": "test-1", "species_id": "test", "name": "テスト個体", "level": 1},
        {},
    )


# {
#   責務: [CombatantInitTests: CombatantのHP/MP初期値処理の振る舞いを検証します]
#   フィールド: []
# }
class CombatantInitTests(unittest.TestCase):
    # {
    #   責務: [test_explicit_zero_hp_is_preserved_and_not_alive: 明示的なhp=0が保持され生存判定がFalseになることを検証します]
    #   処理: [1: hp=0でCombatantを生成し、hp・mp・aliveを検証します]
    #   引数: [self: テストケース本体]
    #   戻り値: [result: なし（None）]
    # }
    def test_explicit_zero_hp_is_preserved_and_not_alive(self) -> None:
        combatant = Combatant(
            record=make_record(),
            stats={"hp": 50, "mp": 20, "attack": 10, "defense": 5, "magic": 5, "speed": 10},
            skills=[],
            resistances={},
            hp=0,
        )
        self.assertEqual(combatant.hp, 0)
        self.assertEqual(combatant.mp, 20)
        self.assertFalse(combatant.alive)

    # {
    #   責務: [test_explicit_zero_mp_is_preserved: 明示的なmp=0が保持されることを検証します]
    #   処理: [1: mp=0でCombatantを生成し、hp・mp・aliveを検証します]
    #   引数: [self: テストケース本体]
    #   戻り値: [result: なし（None）]
    # }
    def test_explicit_zero_mp_is_preserved(self) -> None:
        combatant = Combatant(
            record=make_record(),
            stats={"hp": 50, "mp": 20, "attack": 10, "defense": 5, "magic": 5, "speed": 10},
            skills=[],
            resistances={},
            mp=0,
        )
        self.assertEqual(combatant.hp, 50)
        self.assertEqual(combatant.mp, 0)
        self.assertTrue(combatant.alive)

    # {
    #   責務: [test_omitted_hp_and_mp_default_to_stats_max: hp/mp未指定時にstatsの最大値で初期化されることを検証します]
    #   処理: [1: hp/mpを省略してCombatantを生成し、statsの最大値と一致することを検証します]
    #   引数: [self: テストケース本体]
    #   戻り値: [result: なし（None）]
    # }
    def test_omitted_hp_and_mp_default_to_stats_max(self) -> None:
        combatant = Combatant(
            record=make_record(),
            stats={"hp": 50, "mp": 20, "attack": 10, "defense": 5, "magic": 5, "speed": 10},
            skills=[],
            resistances={},
        )
        self.assertEqual(combatant.hp, 50)
        self.assertEqual(combatant.mp, 20)
        self.assertTrue(combatant.alive)

    # {
    #   責務: [test_explicit_positive_hp_and_mp_are_preserved: 正のhp/mpを明示した際にその値が保持されることを検証します]
    #   処理: [1: hp=12, mp=7でCombatantを生成し、その値がそのまま保持されることを検証します]
    #   引数: [self: テストケース本体]
    #   戻り値: [result: なし（None）]
    # }
    def test_explicit_positive_hp_and_mp_are_preserved(self) -> None:
        combatant = Combatant(
            record=make_record(),
            stats={"hp": 50, "mp": 20, "attack": 10, "defense": 5, "magic": 5, "speed": 10},
            skills=[],
            resistances={},
            hp=12,
            mp=7,
        )
        self.assertEqual(combatant.hp, 12)
        self.assertEqual(combatant.mp, 7)
        self.assertTrue(combatant.alive)


if __name__ == "__main__":
    unittest.main()
