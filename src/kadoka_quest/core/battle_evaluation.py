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
    # 欠けた重みは中立の0.5、欠けた観測は0として扱う。
    damage = float(weights.get("damage", 0.5))
    survival = float(weights.get("survival", 0.5))
    support = float(weights.get("support", 0.5))
    mp_care = float(weights.get("mp_care", 0.5))
    total = (
        damage * float(observation.get("enemy_hp_loss_ratio", 0.0))
        + survival
        * (float(observation.get("ally_hp_gain_ratio", 0.0)) + float(observation.get("prevented_damage_ratio", 0.0)))
        + support * float(observation.get("support_ratio", 0.0))
        - mp_care * float(observation.get("mp_spent_ratio", 0.0))
    )
    return max(-1.0, min(1.0, total))
