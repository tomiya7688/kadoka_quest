# {
#   責務: [battle_credit: 戦闘の勝敗を、個体自身の行動ごとの寄与量に比例して配る純粋な計算を定義する]
#   フィールド: []
# }
from __future__ import annotations

from dataclasses import dataclass
from typing import Iterable, Sequence


@dataclass(frozen=True)
class ActionRecord:
    # {
    #   責務: [ActionRecord: 一行動の寄与量と文脈を、個体ごとに保持する不変の記録を表す]
    #   フィールド: [
    #     actor_id: 行動した個体のID（str）
    #     skill_id: 実行したコマンド（スキル）のID（str）
    #     contribution: 評価で求めた寄与量（float）
    #     context_tags: 行動時点の文脈タグ（tuple[str, ...]）
    #   ]
    # }
    actor_id: str
    skill_id: str
    contribution: float
    context_tags: tuple[str, ...] = ()


# {
#   責務: [distribute_outcome: 個体ごとに、勝敗の値を寄与量の比率で各行動へ配る]
#   処理: [
#     1: 個体ごとに寄与量の絶対値の合計を求める
#     2: 各行動の報酬を、勝敗の値と寄与量の比率の積とする（符号は寄与量に従う）
#     3: 合計が0の個体は報酬を0とする
#   ]
#   引数: [
#     records: 戦闘中の行動記録（Sequence[ActionRecord]）
#     outcome: 勝敗の値（勝ち1.0・負け-1.0・未決着0.0 など）（float）
#   ]
#   戻り値: [rewards: 記録と同じ順序の報酬の一覧（list[float]）。入力は変更しない]
# }
def distribute_outcome(records: Sequence[ActionRecord], outcome: float) -> list[float]:
    magnitude: dict[str, float] = {}
    for record in records:
        magnitude[record.actor_id] = magnitude.get(record.actor_id, 0.0) + abs(record.contribution)
    rewards: list[float] = []
    for record in records:
        total = magnitude[record.actor_id]
        if total <= 0.0:
            rewards.append(0.0)
            continue
        rewards.append(outcome * record.contribution / total)
    return rewards


# {
#   責務: [actor_records: 記録の一覧から、指定した個体の行動だけを順に取り出す]
#   処理: [1: actor_id が一致する記録を元の順序で返す]
#   引数: [
#     records: 戦闘中の行動記録（Iterable[ActionRecord]）
#     actor_id: 取り出す個体のID（str）
#   ]
#   戻り値: [selected: 該当する記録の一覧（list[ActionRecord]）]
# }
def actor_records(records: Iterable[ActionRecord], actor_id: str) -> list[ActionRecord]:
    return [record for record in records if record.actor_id == actor_id]
