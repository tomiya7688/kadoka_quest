# {
#   責務: [ai: AIの公開機能・宣言を定義する]
#   フィールド: []
# }
from __future__ import annotations

import copy
import math
import random
from typing import Any, Iterable

from kadoka_quest.core.battle_inference import BattleInference
from kadoka_quest.core.battle_learning import BattleLearning


TACTICS = ("balanced", "aggressive", "careful", "variety")
DEFAULT_COMMAND_OBEDIENCE = 0.75
_INFERENCE = BattleInference()
_LEARNING = BattleLearning()


# {
#   責務: [clamp_command_obedience: 命令従属度を0.0〜1.0の範囲へ正規化し、欠損や不正値は既定値へ戻す]
#   処理: [
#     1: None・真偽値・数値変換不能・非有限値を既定値へフォールバックする
#     2: 有限な数値を0.0〜1.0の範囲へ丸めて返す
#   ]
#   引数: [
#     value: 正規化対象の命令従属度（Any）
#     default: 欠損・不正値時に使う既定値（float）
#   ]
#   戻り値: [result: 0.0〜1.0に収めた命令従属度（float）]
# }
def clamp_command_obedience(value: Any, default: float = DEFAULT_COMMAND_OBEDIENCE) -> float:
    if value is None or isinstance(value, bool):
        return default
    try:
        parsed = float(value)
    except (TypeError, ValueError):
        return default
    if not math.isfinite(parsed):
        return default
    return max(0.0, min(1.0, parsed))


# {
#   責務: [get_command_obedience: 個体AI辞書から命令従属度を読み取り、未設定時は既定値0.75を返す]
#   処理: [1: 辞書でなければ既定値を返し、辞書ならcommand_obedienceを0.0〜1.0へ正規化して返す]
#   引数: [
#     ai: 個体AI辞書またはNone（dict[str, Any] | None）
#   ]
#   戻り値: [result: 正規化済みの命令従属度（float）]
# }
def get_command_obedience(ai: dict[str, Any] | None) -> float:
    if not isinstance(ai, dict):
        return DEFAULT_COMMAND_OBEDIENCE
    return clamp_command_obedience(ai.get("command_obedience"), DEFAULT_COMMAND_OBEDIENCE)


# {
#   責務: [default_ai: 個体AIの初期辞書を組み立てる]
#   処理: [1: プロファイル別の嗜好・戦術・既定の命令従属度を含むAI辞書を返す]
#   引数: [
#     profile: プロファイル（str）
#     tactic: tactic（str）
#     command_obedience: 命令従属度の初期値（float）
#   ]
#   戻り値: [result: 個体AIの初期辞書（dict[str, Any]）]
# }
def default_ai(
    profile: str = "normal",
    tactic: str = "balanced",
    command_obedience: float = DEFAULT_COMMAND_OBEDIENCE,
) -> dict[str, Any]:
    profile_bias = {
        "normal": {},
        "support": {"heal": 0.2, "buff": 0.15},
        "trickster": {"drain_mp": 0.2, "evade": 0.15},
        "dice": {"random": 0.25},
        "maru": {"field": 0.4, "random": 0.3},
        "kadoka": {"field": 0.25, "defend": 0.1},
    }.get(profile, {})
    return {
        "schema_version": 1,
        "profile": profile,
        "tactic": tactic if tactic in TACTICS else "balanced",
        "command_obedience": clamp_command_obedience(command_obedience),
        "weights": {
            "damage": 0.5,
            "survival": 0.5,
            "support": 0.5,
            "mp_care": 0.5,
        },
        "kind_preferences": dict(profile_bias),
        "action_preferences": {},
        "context_preferences": {},
        "context_actions": {},
        "battles": 0,
        "actions": 0,
    }


# {
#   責務: [ai_from_dict: 保存済みのai.json辞書を後方互換で読み込み、欠損したcommand_obedience等を補完する]
#   処理: [
#     1: 既存のキーを保持しつつ、欠損した基本キーをdefault_aiの既定値で補完する
#     2: command_obedienceを0.0〜1.0へ正規化して設定する
#   ]
#   引数: [
#     data: 読み込んだAI辞書またはNone（dict[str, Any] | None）
#   ]
#   戻り値: [result: 補完済みの独立したAI辞書（dict[str, Any]）]
# }
def ai_from_dict(data: dict[str, Any] | None) -> dict[str, Any]:
    if not isinstance(data, dict):
        return default_ai()
    profile = str(data.get("profile", "normal"))
    tactic = str(data.get("tactic", "balanced"))
    base = default_ai(profile, tactic, get_command_obedience(data))
    merged = copy.deepcopy(data)
    for key, value in base.items():
        if key not in merged or merged[key] is None:
            merged[key] = value
    merged["command_obedience"] = get_command_obedience(data)
    return merged


# {
#   責務: [ai_to_dict: 個体AI辞書を保存用のプレーン辞書へ変換し、command_obedienceを正規化する]
#   処理: [1: 入力辞書を複製し、command_obedienceを0.0〜1.0の範囲へ整えて返す]
#   引数: [
#     ai: 保存対象のAI辞書またはNone（dict[str, Any] | None）
#   ]
#   戻り値: [result: JSON保存可能なプレーンAI辞書（dict[str, Any]）]
# }
def ai_to_dict(ai: dict[str, Any] | None) -> dict[str, Any]:
    return ai_from_dict(ai)


# {
#   責務: [choose_skill: スキルを選択する]
#   処理: [1: スキルを選択する]
#   引数: [
#     ai: AI（dict[str, Any]）
#     skills: スキル一覧（Iterable[dict[str, Any]]）
#     hp_ratio: HP・ratio（float）
#     ally_missing_hp_ratio: 味方・missing・HP・ratio（float）
#     mp_ratio: MP・ratio（float）
#     rng: 乱数供給元（random.Random）
#     context_tags: 判断用コンテキスト・tags（Iterable[str]）
#   ]
#   戻り値: [result: スキルを選択するための結果（dict[str, Any] | None）]
# }
def choose_skill(
    ai: dict[str, Any],
    skills: Iterable[dict[str, Any]],
    hp_ratio: float,
    ally_missing_hp_ratio: float,
    mp_ratio: float,
    rng: random.Random,
    context_tags: Iterable[str] = (),
) -> dict[str, Any] | None:
    return _INFERENCE.choose(ai, skills, hp_ratio, ally_missing_hp_ratio, mp_ratio, rng, context_tags)


# {
#   責務: [learn_from_action: from・actionを学習を反映する]
#   処理: [1: from・actionを学習を反映する]
#   引数: [
#     ai: AI（dict[str, Any]）
#     skill_id: スキル・識別子（str）
#     reward: 報酬（float）
#     context_tags: 判断用コンテキスト・tags（Iterable[str]）
#   ]
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
def learn_from_action(
    ai: dict[str, Any],
    skill_id: str,
    reward: float,
    context_tags: Iterable[str] = (),
) -> None:
    _LEARNING.learn(ai, skill_id, reward, context_tags)


