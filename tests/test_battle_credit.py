"""寄与の評価と勝敗の配分が、個体の重みと符号に従うことを確認します。"""

# {
#   責務: [test_battle_credit: 評価の重み依存と、勝敗配分の合計・符号・ゼロ寄与の扱いを検査します]
#   フィールド: []
# }
from __future__ import annotations

import unittest

from kadoka_quest.core.battle_credit import ActionRecord, actor_records, distribute_outcome
from kadoka_quest.core.battle_evaluation import evaluate_contribution


# {
#   責務: [EvaluationTests: 寄与の評価が重みに従い有界であることを確認するテストです]
#   フィールド: []
# }
class EvaluationTests(unittest.TestCase):
    """重みによって寄与の大きさが変わり、結果は有界であることを確認します。"""

    # {
    #   責務: [test_weights_change_contribution: 同じ結果でも個体の重みで寄与が変わることを確認します]
    #   処理: [1: 攻撃型と支援型の重みで同じ与ダメージを評価し、攻撃型の方が大きいことを確認する]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_weights_change_contribution(self) -> None:
        observation = {"enemy_hp_loss_ratio": 0.4}
        attacker = evaluate_contribution({"damage": 0.9, "survival": 0.1}, observation)
        supporter = evaluate_contribution({"damage": 0.1, "survival": 0.9}, observation)
        self.assertGreater(attacker, supporter)

    # {
    #   責務: [test_contribution_is_bounded: 大きすぎる観測でも寄与は -1.0〜1.0 に収まることを確認します]
    #   処理: [1: 大きな与ダメージと回復を評価し、上限を確認する]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_contribution_is_bounded(self) -> None:
        value = evaluate_contribution(
            {"damage": 1.0, "survival": 1.0, "support": 1.0},
            {"enemy_hp_loss_ratio": 5.0, "ally_hp_gain_ratio": 5.0},
        )
        self.assertEqual(value, 1.0)


# {
#   責務: [CreditTests: 勝敗の配分が比率・符号・ゼロ寄与の扱いを保つことを確認するテストです]
#   フィールド: []
# }
class CreditTests(unittest.TestCase):
    """勝敗の配分が、個体ごとの合計と符号を保つことを確認します。"""

    # {
    #   責務: [test_outcome_split_is_proportional: 勝ちの値は個体ごとの寄与比率で配られ、合計の絶対値は勝敗の値を超えないことを確認します]
    #   処理: [1: 同じ個体の二行動を配分し、比率と合計を確認する]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_outcome_split_is_proportional(self) -> None:
        records = [
            ActionRecord("a", "attack", 0.6),
            ActionRecord("a", "defend", 0.2),
        ]
        rewards = distribute_outcome(records, 1.0)
        self.assertAlmostEqual(rewards[0], 0.75)
        self.assertAlmostEqual(rewards[1], 0.25)
        self.assertLessEqual(sum(abs(value) for value in rewards), 1.0 + 1e-9)

    # {
    #   責務: [test_negative_contribution_gets_negative_share: 寄与が負の行動は負の報酬になることを確認します]
    #   処理: [1: 正と負の寄与を含む個体の配分で符号を確認する]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_negative_contribution_gets_negative_share(self) -> None:
        rewards = distribute_outcome(
            [ActionRecord("a", "attack", 0.5), ActionRecord("a", "possess", -0.5)],
            1.0,
        )
        self.assertGreater(rewards[0], 0.0)
        self.assertLess(rewards[1], 0.0)

    # {
    #   責務: [test_zero_contribution_gets_no_reward: 寄与の合計が0の個体は報酬0になり、他の個体の配分を変えないことを確認します]
    #   処理: [1: 寄与0の個体と通常の個体を並べて配分する]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_zero_contribution_gets_no_reward(self) -> None:
        rewards = distribute_outcome(
            [ActionRecord("a", "wait", 0.0), ActionRecord("b", "attack", 0.3)],
            -1.0,
        )
        self.assertEqual(rewards[0], 0.0)
        self.assertAlmostEqual(rewards[1], -1.0)

    # {
    #   責務: [test_actor_records_keeps_order: 個体ごとの取り出しが元の順序を保つことを確認します]
    #   処理: [1: 二個体の記録から一方を取り出し、順序を確認する]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_actor_records_keeps_order(self) -> None:
        records = [ActionRecord("a", "x", 0.1), ActionRecord("b", "y", 0.2), ActionRecord("a", "z", 0.3)]
        self.assertEqual([record.skill_id for record in actor_records(records, "a")], ["x", "z"])


if __name__ == "__main__":
    unittest.main()
