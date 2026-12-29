"""ひっかく（scratch）のデータ定義・基礎火力比較・出血耐性別付与判定のテスト。"""

# {
#   責務: [test_skill_scratch: scratchスキルの定義整合性とPython戦闘エンジンでの物理火力・出血付与判定を検証する]
#   フィールド: []
# }
from __future__ import annotations

import json
import random
from pathlib import Path
from types import SimpleNamespace

import pytest

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.status_effects import has_status, status_apply_chance
from kadoka_quest.data.data_validator import DataValidator
from kadoka_quest.data.repository import GameRepository
from kadoka_quest.paths import DATA_ROOT


# {
#   責務: [_TestCombatant: hp連動のaliveプロパティを持つテスト用の最小Combatant相当個体]
#   フィールド: []
# }
class _TestCombatant(SimpleNamespace):
    # {
    #   責務: [alive: 現在HPが1以上かどうかを返す]
    #   処理: [1: self.hp > 0 を返す]
    #   引数: [self: テスト用戦闘個体]
    #   戻り値: [result: 生存中ならTrue（bool）]
    # }
    @property
    def alive(self) -> bool:
        return self.hp > 0


# {
#   責務: [_make_combatant: テスト用の最小Combatant相当の戦闘個体を構築する]
#   処理: [1: 名前・HP・MP・攻撃・防御・状態耐性・スキル一覧を持つ_TestCombatantを返す]
#   引数: [
#     name: 個体表示名（str）
#     hp: 最大および現在HP（int）
#     mp: 最大および現在MP（int）
#     attack: 攻撃力（int）
#     defense: 防御力（int）
#     status_resistances: 状態異常耐性辞書（dict[str, str] | None）
#     skills: 使用可能スキル定義一覧（list[dict] | None）
#   ]
#   戻り値: [combatant: BattleEngineのアクション処理に渡せるテスト用個体（_TestCombatant）]
# }
def _make_combatant(
    name: str,
    *,
    hp: int = 200,
    mp: int = 30,
    attack: int = 60,
    defense: int = 30,
    status_resistances: dict[str, str] | None = None,
    skills: list[dict] | None = None,
) -> _TestCombatant:
    return _TestCombatant(
        name=name,
        hp=hp,
        mp=mp,
        stats={"hp": hp, "mp": mp, "attack": attack, "defense": defense, "magic": 20, "speed": 10},
        defense=defense,
        guard=1.0,
        evade_physical=False,
        evade_physical_source=None,
        evade_element=None,
        physical_locked=0,
        attack_multiplier=1.0,
        speed_multiplier=1.0,
        timed_buff_turns={},
        timed_buff_baselines={},
        counter_ready=False,
        protect_ally=False,
        resistances={},
        status_resistances=dict(status_resistances or {}),
        status_effects=[],
        skills=list(skills or []),
        equipment=None,
        action_history=[],
        record=SimpleNamespace(species_id="slime", level=5, ai={"tactic": "balanced"}),
    )


# {
#   責務: [_make_engine: 固定乱数と指定スキル選択を持つテスト用BattleEngineを構築する]
#   処理: [1: GameRepositoryと固定値randomおよび単一スキルを返すinferenceを設定したBattleEngineを返す]
#   引数: [
#     skill: 行動選択時に必ず返すスキル定義辞書（dict）
#     status_roll: 状態付与判定時に返す0以上1未満の値（float）
#   ]
#   戻り値: [engine: _take_actionを直接検証できるBattleEngine]
# }
def _make_engine(skill: dict, status_roll: float = 0.5) -> BattleEngine:
    repo = GameRepository()
    engine = BattleEngine(repo, [], [], rng=random.Random(0), learning_enabled=False)
    # 揺らぎは1.0に固定し、乱数判定(random())だけを指定値へ固定してクリティカルや付与判定を制御する。
    engine.rng.uniform = lambda a, b: 1.0  # type: ignore[method-assign]
    engine.rng.random = lambda: status_roll  # type: ignore[method-assign]
    engine.inference = SimpleNamespace(choose=lambda *args, **kwargs: skill)
    return engine


# {
#   責務: [_skill_by_id: data/skills/skills.jsonから指定IDのスキル定義を取得する]
#   処理: [1: skills.jsonを読み込みIDをキーとした辞書から対象エントリを返す]
#   引数: [skill_id: 取得するスキルID（str）]
#   戻り値: [skill: スキル定義辞書（dict）]
# }
def _skill_by_id(skill_id: str) -> dict:
    skills_doc = json.loads((DATA_ROOT / "skills" / "skills.json").read_text(encoding="utf-8"))
    by_id = {entry["id"]: entry for entry in skills_doc["skills"]}
    return by_id[skill_id]


# {
#   責務: [test_scratch_data_definition_and_validation: scratch定義とプロジェクト検証通過・既存種族未割当を確認する]
#   処理: [
#     1: DataValidatorでdata配下にエラーがないことを確認する
#     2: scratchが物理・表示名「ひっかく」・roll/body_bashより低威力・低確率bleeding付与であることを確認する
#     3: 既存種族のlearnsetへ変更を加えていないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_scratch_data_definition_and_validation() -> None:
    issues = DataValidator(DATA_ROOT).validate()
    assert issues == [], f"DataValidator failed: {issues}"

    scratch = _skill_by_id("scratch")
    roll = _skill_by_id("roll")
    body_bash = _skill_by_id("body_bash")

    assert scratch["display_name"] == "ひっかく"
    assert scratch["kind"] == "physical"
    assert float(scratch["power"]) < float(roll["power"])
    assert float(scratch["power"]) < float(body_bash["power"])
    assert int(scratch["mp_cost"]) == 2
    assert scratch["status_effect"]["id"] == "bleeding"
    assert scratch["status_effect"]["display_name"] == "出血"
    assert 0.0 < float(scratch["status_effect"]["chance"]) < 0.25

    for species_skills in Path(DATA_ROOT / "species").glob("*/skills.json"):
        doc = json.loads(species_skills.read_text(encoding="utf-8"))
        learned = {entry["skill_id"] for entry in doc.get("learnset", [])}
        assert "scratch" not in learned


# {
#   責務: [test_scratch_damage_lower_than_pure_physical_skills: 同一条件でscratchの物理火力がroll/body_bashより少し低いことを確認する]
#   処理: [
#     1: 同じ能力値の術者・対象に対してscratch・roll・body_bashを同じ固定乱数で実行する
#     2: scratchの実ダメージが0より大きく、rollおよびbody_bashより低いことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_scratch_damage_lower_than_pure_physical_skills() -> None:
    damages: dict[str, int] = {}
    for skill_id in ("scratch", "roll", "body_bash"):
        skill = _skill_by_id(skill_id)
        actor = _make_combatant("攻撃側", skills=[skill])
        target = _make_combatant("防御側", status_resistances={"bleeding": "immune"})
        engine = _make_engine(skill, status_roll=0.5)
        engine._take_action(actor, [target], [actor])
        damages[skill_id] = 200 - target.hp

    assert damages["scratch"] > 0
    assert damages["scratch"] < damages["roll"]
    assert damages["scratch"] < damages["body_bash"]


# {
#   責務: [test_scratch_bleeding_respects_status_resistance: 出血耐性（weak/normal/strong/immune）に応じて付与判定が変わることを確認する]
#   処理: [
#     1: 基礎付与確率に各耐性倍率を掛けた閾値の直下・直上で付与の有無を確認する
#     2: immuneでは判定値0.0でも出血が付与されず無効ログが出ることを確認する
#   ]
#   引数: [
#     resistance: 検証する出血耐性区分（str）
#     roll: 乱数判定へ返す固定値（float）
#     expected: 出血が付与される期待真偽値（bool）
#   ]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.parametrize(
    ("resistance", "roll", "expected"),
    [
        ("weak", status_apply_chance(0.15, "weak") - 0.001, True),
        ("weak", status_apply_chance(0.15, "weak") + 0.001, False),
        ("normal", status_apply_chance(0.15, "normal") - 0.001, True),
        ("normal", status_apply_chance(0.15, "normal") + 0.001, False),
        ("strong", status_apply_chance(0.15, "strong") - 0.001, True),
        ("strong", status_apply_chance(0.15, "strong") + 0.001, False),
        ("immune", 0.0, False),
    ],
)
def test_scratch_bleeding_respects_status_resistance(resistance: str, roll: float, expected: bool) -> None:
    skill = _skill_by_id("scratch")
    actor = _make_combatant("攻撃側", skills=[skill])
    target = _make_combatant("防御側", status_resistances={"bleeding": resistance})
    engine = _make_engine(skill, status_roll=roll)

    engine._take_action(actor, [target], [actor])

    assert has_status(target.status_effects, "bleeding") is expected
    assert target.hp < 200
    if resistance == "immune":
        assert any("効かなかった" in line for line in engine.log)
    elif expected:
        assert any("出血状態になった" in line for line in engine.log)


# {
#   責務: [test_scratch_does_not_inflict_bleeding_on_lethal_hit: 致死ダメージで対象が倒れた場合は出血を付与しないことを確認する]
#   処理: [
#     1: 低HPの対象へ判定値0.0でscratchを実行しHP0にする
#     2: 対象が戦闘不能となり出血状態が付与されないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_scratch_does_not_inflict_bleeding_on_lethal_hit() -> None:
    skill = _skill_by_id("scratch")
    actor = _make_combatant("攻撃側", skills=[skill])
    target = _make_combatant("防御側", hp=1, status_resistances={"bleeding": "weak"})
    engine = _make_engine(skill, status_roll=0.0)

    engine._take_action(actor, [target], [actor])

    assert not target.alive
    assert not has_status(target.status_effects, "bleeding")
