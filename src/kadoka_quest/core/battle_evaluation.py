# {
#   責務: [battle_evaluation: 行動直後に個体が見えた結果を、個体の重みで寄与量に変換する純粋な評価を定義する]
#   フィールド: []
# }
from __future__ import annotations

from typing import Any, Mapping

# 評価の入力キー。行動の種類ではなく結果の量だけを表す。
OBSERVATION_KEYS = (
    "enemy_hp_loss_ratio",
    "ally_hp_gain_ratio",
    "prevented_damage_ratio",
    "support_ratio",
    "mp_spent_ratio",
)
WEIGHT_KEYS = ("damage", "survival", "support", "mp_care")


# {
#   責務: [evaluate_contribution: 一行動の観測結果と個体の重みから、寄与量を求める]
#   処理: [
#     1: 敵HP減少は damage、味方回復と防いだ量は survival、支援量は support の重みで加算する
#     2: MP消費は mp_care の重みで減点する
#     3: 結果を -1.0〜1.0 に収めて返す
#   ]
#   引数: [
#     weights: 個体の重み（damage・survival・support・mp_care）（Mapping[str, Any]）
#     observation: 行動直後に見えた結果の量（OBSERVATION_KEYSの各キー、欠けた値は0）（Mapping[str, Any]）
#   ]
#   戻り値: [contribution: 寄与量（-1.0〜1.0、float）。入力は変更しない]
# }
def evaluate_contribution(weights: Mapping[str, Any], observation: Mapping[str, Any]) -> float:
    def weight(key: str) -> float:
        return float(weights.get(key, 0.5))

    def value(key: str) -> float:
        return float(observation.get(key, 0.0))

    total = (
        weight("damage") * value("enemy_hp_loss_ratio")
        + weight("survival") * (value("ally_hp_gain_ratio") + value("prevented_damage_ratio"))
        + weight("support") * value("support_ratio")
        - weight("mp_care") * value("mp_spent_ratio")
    )
    return max(-1.0, min(1.0, total))
