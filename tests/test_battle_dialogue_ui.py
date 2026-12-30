"""Python版の戦闘エンジンにおける条件付きセリフ接続と種族データを検証します。"""

# {
#   責務: [test_battle_dialogue_ui: まる・かどかの被弾セリフ表示と条件不成立・未設定種族の非表示を検査する]
#   フィールド: []
# }
from __future__ import annotations

from pathlib import Path
import random
import sys
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT / "src"))

from kadoka_quest.core.ai import default_ai
from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.data.repository import GameRepository


# {
#   責務: [BattleDialogueUiTests: BattleEngineの被弾ログと種族データの整合性を検証する]
#   フィールド: []
# }
class BattleDialogueUiTests(unittest.TestCase):
    # {
    #   責務: [setUp: 実データリポジトリを初期化する]
    #   処理: [1: PROJECT_ROOT/data を使う GameRepository を保持する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        self.repository = GameRepository(PROJECT_ROOT / "data")

    # {
    #   責務: [_make_engine: 攻撃側と防御側でBattleEngineを組み立てる]
    #   処理: [1: 指定種族の個体レコードを生成し、学習無効・固定乱数でBattleEngineを作る]
    #   引数: [
    #     self: テストケース
    #     attacker_species: 攻撃側の種族ID（str）
    #     defender_species: 防御側の種族ID（str）
    #     attacker_level: 攻撃側のレベル（int）
    #     defender_level: 防御側のレベル（int）
    #   ]
    #   戻り値: [result: 構築したBattleEngine（BattleEngine）]
    # }
    def _make_engine(
        self,
        attacker_species: str,
        defender_species: str,
        attacker_level: int = 5,
        defender_level: int = 1,
    ) -> BattleEngine:
        attacker = MonsterRecord(
            {
                "id": attacker_species,
                "name": attacker_species,
                "species_id": attacker_species,
                "level": attacker_level,
                "plus_choices": [],
                "equipment_id": None,
            },
            default_ai(),
        )
        defender = MonsterRecord(
            {
                "id": defender_species,
                "name": defender_species,
                "species_id": defender_species,
                "level": defender_level,
                "plus_choices": [],
                "equipment_id": None,
            },
            default_ai(),
        )
        return BattleEngine(
            self.repository,
            [attacker],
            [defender],
            rng=random.Random(1),
            learning_enabled=False,
        )

    # {
    #   責務: [test_maru_and_kadoka_species_have_take_hit_dialogues: 種族データに被弾セリフが設定されていることを確認する]
    #   処理: [1: maru と kadoka の species.json から battle_dialogues を確認する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_maru_and_kadoka_species_have_take_hit_dialogues(self) -> None:
        maru = self.repository.get_species("maru").definition
        kadoka = self.repository.get_species("kadoka").definition
        self.assertEqual(
            maru.get("battle_dialogues"),
            [{"id": "take_hit_default", "event": "take_hit", "min_damage": 1, "text": "うわーーーーなのだ"}],
        )
        self.assertEqual(
            kadoka.get("battle_dialogues"),
            [{"id": "take_hit_default", "event": "take_hit", "min_damage": 1, "text": "いたい"}],
        )

    # {
    #   責務: [test_maru_take_hit_dialogue_is_logged: まる被弾時に「うわーーーーなのだ」がログへ出ることを確認する]
    #   処理: [1: まるへ通常攻撃を当て、ログにセリフ行が含まれることを検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_maru_take_hit_dialogue_is_logged(self) -> None:
        engine = self._make_engine("slime", "maru")
        skill = {"id": "attack", "display_name": "こうげき", "kind": "physical", "element": "physical", "power": 1.0}
        engine._attack(engine.allies[0], engine.enemies[0], skill)
        self.assertTrue(any("うわーーーーなのだ" in line for line in engine.log), engine.log)

    # {
    #   責務: [test_kadoka_take_hit_dialogue_is_logged: かどか被弾時に「いたい」がログへ出ることを確認する]
    #   処理: [1: かどかへ通常攻撃を当て、ログにセリフ行が含まれることを検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_kadoka_take_hit_dialogue_is_logged(self) -> None:
        engine = self._make_engine("slime", "kadoka")
        skill = {"id": "attack", "display_name": "こうげき", "kind": "physical", "element": "physical", "power": 1.0}
        engine._attack(engine.allies[0], engine.enemies[0], skill)
        self.assertTrue(any("いたい" in line for line in engine.log), engine.log)

    # {
    #   責務: [test_zero_damage_and_unset_species_do_not_log_dialogue: ダメージ0と未設定種族ではセリフが出ないことを確認する]
    #   処理: [1: 無効属性攻撃(ダメージ0)のまると、未設定種族(slime)でセリフ行が出ないことを検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_zero_damage_and_unset_species_do_not_log_dialogue(self) -> None:
        # まるはダメージ0（HPが既に0で実減少0）では min_damage: 1 に一致せず非表示
        engine = self._make_engine("slime", "maru")
        engine.enemies[0].hp = 0
        skill = {"id": "attack", "display_name": "こうげき", "kind": "physical", "element": "physical", "power": 1.0}
        engine._attack(engine.allies[0], engine.enemies[0], skill)
        self.assertFalse(any("うわーーーーなのだ" in line for line in engine.log), engine.log)

        # 未設定種族（slime）は被弾してもセリフ行を出さない
        unset_engine = self._make_engine("maru", "slime")
        unset_engine._attack(unset_engine.allies[0], unset_engine.enemies[0], skill)
        self.assertFalse(any("「" in line for line in unset_engine.log), unset_engine.log)


if __name__ == "__main__":
    unittest.main()
