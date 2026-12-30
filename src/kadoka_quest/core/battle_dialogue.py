# {
#   責務: [battle_dialogue: 種族データ等の戦闘セリフ条件契約の定義・検証とGUI非依存の評価を行う]
#   フィールド: [
#     STRING_CONDITION_KEYS: 文字列一致で判定する条件キー一覧
#     NUMERIC_CONDITION_KEYS: 数値閾値で判定する条件キー一覧
#     CONDITION_KEYS: サポートする全条件キー一覧
#   ]
# }
from __future__ import annotations

import math
from typing import Any, Mapping

STRING_CONDITION_KEYS: tuple[str, ...] = ("event", "skill_id", "element", "species_id")
NUMERIC_CONDITION_KEYS: tuple[str, ...] = (
    "min_damage",
    "max_damage",
    "min_damage_ratio",
    "max_hp_ratio",
)
CONDITION_KEYS: tuple[str, ...] = STRING_CONDITION_KEYS + NUMERIC_CONDITION_KEYS


# {
#   責務: [_is_finite_number: 値がboolではない有限の数値かを判定する]
#   処理: [1: boolを除外したint/floatかつfiniteであるかを確認する]
#   引数: [value: 判定対象の値（Any）]
#   戻り値: [result: 有限数値ならTrue（bool）]
# }
def _is_finite_number(value: Any) -> bool:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return False
    return math.isfinite(float(value))


# {
#   責務: [_normalize_text: 文字列を前後空白除去して正規化する]
#   処理: [1: str型であればstripした値を返し、それ以外は空文字を返す]
#   引数: [value: 対象の値（Any）]
#   戻り値: [result: 正規化した文字列（str）]
# }
def _normalize_text(value: Any) -> str:
    if not isinstance(value, str):
        return ""
    return value.strip()


# {
#   責務: [_priority_value: エントリの優先度値を有限数値として取得する]
#   処理: [1: priorityが有限数値ならfloat化し、それ以外は0.0を返す]
#   引数: [entry: セリフエントリ辞書（Mapping[str, Any]）]
#   戻り値: [result: 優先度値（float）]
# }
def _priority_value(entry: Mapping[str, Any]) -> float:
    raw = entry.get("priority", 0)
    if _is_finite_number(raw):
        return float(raw)
    return 0.0


# {
#   責務: [extract_conditions: セリフエントリから有効な条件キー辞書を抽出する]
#   処理: [
#     1: エントリ直下の条件キーを収集する
#     2: when辞書が存在する場合はwhen内の条件キーで上書き統合する
#   ]
#   引数: [entry: セリフエントリ辞書（Mapping[str, Any]）]
#   戻り値: [result: 抽出された条件辞書（dict[str, Any]）]
# }
def extract_conditions(entry: Mapping[str, Any]) -> dict[str, Any]:
    conditions: dict[str, Any] = {}
    for key in CONDITION_KEYS:
        if key in entry and entry[key] is not None:
            conditions[key] = entry[key]
    when = entry.get("when")
    if isinstance(when, Mapping):
        for key in CONDITION_KEYS:
            if key in when and when[key] is not None:
                conditions[key] = when[key]
    return conditions


# {
#   責務: [matches_condition: 単一のセリフエントリがbattle eventに一致するか判定する]
#   処理: [
#     1: textが空または非文字列なら不一致とする
#     2: 文字列条件キー（event/skill_id/element/species_id）の完全一致を確認する
#     3: 数値条件キー（min_damage/max_damage/min_damage_ratio/max_hp_ratio）の閾値一致を確認する
#   ]
#   引数: [
#     entry: セリフエントリ辞書（Mapping[str, Any]）
#     event: 判定対象のbattle event辞書（Mapping[str, Any]）
#   ]
#   戻り値: [result: 全条件に一致したらTrue（bool）]
# }
def matches_condition(entry: Mapping[str, Any], event: Mapping[str, Any]) -> bool:
    if not isinstance(entry, Mapping) or not isinstance(event, Mapping):
        return False
    if not _normalize_text(entry.get("text")):
        return False

    conditions = extract_conditions(entry)

    # 文字列一致条件（指定されたものだけAND判定）
    for key in STRING_CONDITION_KEYS:
        if key not in conditions:
            continue
        expected = _normalize_text(conditions[key])
        if not expected:
            return False
        actual = _normalize_text(event.get(key))
        if actual != expected:
            return False

    # 数値閾値条件（境界値を含むAND判定）
    numeric_checks = (
        ("min_damage", "damage", "min"),
        ("max_damage", "damage", "max"),
        ("min_damage_ratio", "damage_ratio", "min"),
        ("max_hp_ratio", "actor_hp_ratio", "max"),
    )
    for cond_key, event_key, mode in numeric_checks:
        if cond_key not in conditions:
            continue
        threshold = conditions[cond_key]
        actual_num = event.get(event_key)
        if not _is_finite_number(threshold) or not _is_finite_number(actual_num):
            return False
        if mode == "min" and float(actual_num) < float(threshold):
            return False
        if mode == "max" and float(actual_num) > float(threshold):
            return False

    return True


# {
#   責務: [evaluate_battle_dialogues: 種族データのbattle_dialoguesからeventに一致する候補一覧を返す]
#   処理: [
#     1: battle_dialoguesが未設定またはリスト以外なら空リストを返す
#     2: 条件に一致したエントリをコピーして収集する
#     3: priority降順で安定ソートして返す
#   ]
#   引数: [
#     species_data: 種族定義辞書またはNone（Mapping[str, Any] | None）
#     event: battle event辞書（Mapping[str, Any]）
#   ]
#   戻り値: [result: 一致したセリフ候補リスト（list[dict[str, Any]]）]
# }
def evaluate_battle_dialogues(
    species_data: Mapping[str, Any] | None,
    event: Mapping[str, Any],
) -> list[dict[str, Any]]:
    if not isinstance(species_data, Mapping):
        return []
    definitions = species_data.get("battle_dialogues")
    if not isinstance(definitions, list):
        return []
    matched: list[dict[str, Any]] = []
    for entry in definitions:
        if isinstance(entry, Mapping) and matches_condition(entry, event):
            matched.append(dict(entry))
    # priorityが同じ場合は元の定義順を保持する安定ソート
    matched.sort(key=_priority_value, reverse=True)
    return matched


# {
#   責務: [select_battle_dialogue: 条件一致候補から先頭のセリフ1件を返す]
#   処理: [1: evaluate_battle_dialoguesの先頭要素を返し、候補がなければNoneを返す]
#   引数: [
#     species_data: 種族定義辞書またはNone（Mapping[str, Any] | None）
#     event: battle event辞書（Mapping[str, Any]）
#   ]
#   戻り値: [result: 先頭の一致エントリまたはNone（dict[str, Any] | None）]
# }
def select_battle_dialogue(
    species_data: Mapping[str, Any] | None,
    event: Mapping[str, Any],
) -> dict[str, Any] | None:
    candidates = evaluate_battle_dialogues(species_data, event)
    if not candidates:
        return None
    return candidates[0]


# {
#   責務: [validate_battle_dialogues_data: battle_dialogues定義の型と必須キーを検証する]
#   処理: [
#     1: Noneは未設定として問題なしとする
#     2: 配列型・各要素の辞書型・text必須・when辞書型・条件キーの型を検査する
#   ]
#   引数: [value: species.jsonのbattle_dialogues値（Any）]
#   戻り値: [result: 問題コードと説明の一覧（list[dict[str, str]]）]
# }
def validate_battle_dialogues_data(value: Any) -> list[dict[str, str]]:
    if value is None:
        return []
    if not isinstance(value, list):
        return [
            {
                "code": "species.battle_dialogues_invalid",
                "message": "battle_dialogues は配列にしてください。",
            }
        ]
    issues: list[dict[str, str]] = []
    for index, entry in enumerate(value):
        if not isinstance(entry, Mapping):
            issues.append(
                {
                    "code": "species.battle_dialogue_entry_invalid",
                    "message": f"battle_dialogues[{index}] はオブジェクトにしてください。",
                }
            )
            continue
        if not _normalize_text(entry.get("text")):
            issues.append(
                {
                    "code": "species.battle_dialogue_text_invalid",
                    "message": f"battle_dialogues[{index}] の text は空でない文字列にしてください。",
                }
            )
        if "when" in entry and entry["when"] is not None and not isinstance(entry["when"], Mapping):
            issues.append(
                {
                    "code": "species.battle_dialogue_when_invalid",
                    "message": f"battle_dialogues[{index}] の when はオブジェクトにしてください。",
                }
            )
        if "priority" in entry and entry["priority"] is not None and not _is_finite_number(entry["priority"]):
            issues.append(
                {
                    "code": "species.battle_dialogue_priority_invalid",
                    "message": f"battle_dialogues[{index}] の priority は数値にしてください。",
                }
            )
        conditions = extract_conditions(entry)
        for key in STRING_CONDITION_KEYS:
            if key in conditions and not _normalize_text(conditions[key]):
                issues.append(
                    {
                        "code": "species.battle_dialogue_condition_invalid",
                        "message": f"battle_dialogues[{index}] の {key} は空でない文字列にしてください。",
                    }
                )
        for key in NUMERIC_CONDITION_KEYS:
            if key in conditions and not _is_finite_number(conditions[key]):
                issues.append(
                    {
                        "code": "species.battle_dialogue_condition_invalid",
                        "message": f"battle_dialogues[{index}] の {key} は有限の数値にしてください。",
                    }
                )
    return issues
