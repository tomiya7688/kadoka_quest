# {
#   責務: [combatant: 元個体から分離した戦闘資源・一時効果と、有効な能力値を持つCombatantを定義します]
#   フィールド: []
# }
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.core.status_effects import status_stat_multiplier


# {
#   責務: [Combatant: 元の個体レコードと区別して戦闘中の資源・一時効果を保持します]
#   フィールド: [
#     record: 個体レコード（MonsterRecord）
#     stats: 最大HP・最大MPを含む、この戦闘個体の能力値（dict[str, int]）
#     skills: スキル一覧（list[dict[str, Any]]）
#     resistances: 属性名ごとのダメージ耐性。normal/weak/strong/immune/absorbを使います（dict[str, str]）
#     equipment: 装備（dict[str, Any] | None）
#     status_effects: この戦闘個体へ適用中の状態異常（list[dict[str, Any] | str]）
#     status_resistances: 状態異常名ごとの付与に対する耐性（dict[str, str]）
#     hp: この戦闘個体の現在HP。Noneなら初期化時に最大HPを設定します（int | None）
#     mp: この戦闘個体の現在MP。Noneなら初期化時に最大MPを設定します（int | None）
#     guard: この戦闘個体が受ける物理ダメージに掛ける防御倍率。魔法には適用しません（float）
#     full_guard: 使用ターン中に受ける全ダメージを0にする完全防御状態かどうか（bool）
#     next_turn_penalty: 次の自分の番に適用する一時ステータスペナルティ倍率辞書（dict[str, float] | None）
#     active_turn_penalty: 現在の自分の番に適用中の一時ステータスペナルティ倍率辞書（dict[str, float] | None）
#     evade_physical: 物理攻撃を回避する状態かどうか（bool）
#     evade_physical_source: 物理回避を付与したスキルID。回避ログの表現に使います（str | None）
#     evade_element: 回避する属性名。Noneなら属性回避はありません（str | None）
#     speed_multiplier: 戦闘中の素早さへ掛ける一時倍率（float）
#     attack_multiplier: 次の物理攻撃力へ掛ける一時倍率（float）
#     attack_multiplier_expires_after_action: Trueなら次の自分の番の行動後に攻撃倍率を解除します（bool）
#     physical_locked: 物理行動が禁止される残りターン数（int）
#     counter_ready: 単体攻撃による被弾後に反撃を判定する待機状態の有無（bool）
#     protect_ally: 味方の身代わり候補になるかどうか（bool）
#     draw_attacks: このターンの間、相手の単体攻撃を引きつけるかどうか（bool）
#     action_history: この戦闘個体が選択した行動IDの履歴（list[str]）
#     timed_buff_turns: 一時強化する各能力値の残りターン数（dict[str, int]）
#     timed_buff_baselines: 一時強化が切れたときに戻す能力倍率（dict[str, float]）
#     flee_rates: 野生遭遇の文脈名ごとの、行動前に敵が逃走する確率（dict[str, float]）
#     fled: 逃走済み（bool）
#     experience_reward: base/per_level/squared_divisorを持つ種族固有の撃破経験値係数。Noneなら通常報酬です（dict[str, int] | None）
#   ]
# }
@dataclass
class Combatant:
    record: MonsterRecord
    stats: dict[str, int]
    skills: list[dict[str, Any]]
    resistances: dict[str, str]
    equipment: dict[str, Any] | None = None
    status_effects: list[dict[str, Any] | str] = field(default_factory=list)
    status_resistances: dict[str, str] = field(default_factory=dict)
    hp: int | None = None
    mp: int | None = None
    guard: float = 1.0
    full_guard: bool = False
    next_turn_penalty: dict[str, float] | None = None
    active_turn_penalty: dict[str, float] | None = None
    evade_physical: bool = False
    evade_physical_source: str | None = None
    evade_element: str | None = None
    speed_multiplier: float = 1.0
    attack_multiplier: float = 1.0
    attack_multiplier_expires_after_action: bool = False
    physical_locked: int = 0
    counter_ready: bool = False
    protect_ally: bool = False
    draw_attacks: bool = False
    action_history: list[str] = field(default_factory=list)
    timed_buff_turns: dict[str, int] = field(default_factory=dict)
    timed_buff_baselines: dict[str, float] = field(default_factory=dict)
    flee_rates: dict[str, float] = field(default_factory=dict)
    fled: bool = False
    experience_reward: dict[str, int] | None = None

    # {
    #   責務: [__post_init__: 未指定（None）の初期HP/MPを、能力値にある最大HP/MPで補完します]
    #   処理: [1: hp/mpがNoneのときのみstatsの最大値を設定し、0を含む明示値はそのまま保持します]
    #   引数: [self: 戦闘用のHP/MPと能力値を所有するCombatant]
    #   戻り値: [result: なし（None）。戦闘用HP/MPを初期化します]
    # }
    def __post_init__(self) -> None:
        if self.hp is None:
            self.hp = self.stats["hp"]
        if self.mp is None:
            self.mp = self.stats["mp"]

    # {
    #   責務: [alive: HPが正で逃走していない戦闘個体だけを生存と判定します]
    #   処理: [1: 現在HPとfledを読み、生存条件を評価します]
    #   引数: [self: 戦闘中のHPと逃走状態を所有するCombatant]
    #   戻り値: [result: HPが正でfledがFalseならTrue（bool）]
    # }
    @property
    def alive(self) -> bool:
        return self.hp > 0 and not self.fled

    # {
    #   責務: [name: 元個体レコードにある表示名を返します]
    #   処理: [1: record.nameを読み取ります]
    #   引数: [self: 元個体レコードを参照するCombatant]
    #   戻り値: [result: self.record.name（str）]
    # }
    @property
    def name(self) -> str:
        return self.record.name

    # {
    #   責務: [speed: 基礎速度へ一時倍率・状態異常倍率・一時ペナルティ倍率を掛け、最低1の行動速度を求めます]
    #   処理: [1: 速度の積を0方向へ整数化して最低1へ制限します]
    #   引数: [self: 速度・一時倍率・状態異常・一時ペナルティを所有するCombatant]
    #   戻り値: [result: 行動順に使う補正後の速度（int）]
    # }
    @property
    def speed(self) -> int:
        status_multiplier = status_stat_multiplier(self.status_effects, "speed")
        penalty_multiplier = (
            float(self.active_turn_penalty.get("speed_multiplier", 1.0)) if self.active_turn_penalty else 1.0
        )
        return max(1, int(self.stats["speed"] * self.speed_multiplier * status_multiplier * penalty_multiplier))

    # {
    #   責務: [defense: 基礎防御力へ状態異常倍率を掛け、最低0の防御力を求めます]
    #   処理: [1: 防御力の積を0方向へ整数化して最低0へ制限します]
    #   引数: [self: 防御力と状態異常を所有するCombatant]
    #   戻り値: [result: 物理ダメージ計算に使う補正後防御力（int）]
    # }
    @property
    def defense(self) -> int:
        status_multiplier = status_stat_multiplier(self.status_effects, "defense")
        return max(0, int(self.stats["defense"] * status_multiplier))
