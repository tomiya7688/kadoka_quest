"""わるぐち（bad_mouth）のデータ定義・Python正本・とりつく比較のテスト。"""

# {
#   責務: [test_skill_bad_mouth: bad_mouthスキルの定義整合性とPython戦闘エンジンでのMP妨害挙動を検証する]
#   フィールド: []
# }
from __future__ import annotations

import json
import random
from types import SimpleNamespace

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.data.data_validator import DataValidator
from kadoka_quest.data.repository import GameRepository
from kadoka_quest.paths import DATA_ROOT


# {
#   責務: [_make_combatant: テスト用の最小Combatant相当の戦闘個体を構築する]
#   処理: [1: 名前・魔力・HP・MP・最大MP・属性耐性・スキル一覧を持つSimpleNamespaceを返す]
#   引数: [
#     name: 個体表示名（str）
#     hp: 最大および現在HP（int）
#     mp: 現在MP（int）
#     max_mp: 最大MP。未指定ならmpと同値（int | None）
#     magic: 魔力値（int）
#     resistances: 属性耐性辞書（dict[str, str] | None）
#     skills: 使用可能スキル定義一覧（list[dict] | None）
#   ]
#   戻り値: [combatant: BattleEngineのアクション処理に渡せるテスト用個体（SimpleNamespace）]
# }
def _make_combatant(
    name: str,
    *,
    hp: int = 120,
    mp: int = 30,
    max_mp: int | None = None,
    magic: int = 50,
    resistances: dict[str, str] | None = None,
    skills: list[dict] | None = None,
) -> SimpleNamespace:
    effective_max_mp = mp if max_mp is None else max_mp
    return SimpleNamespace(
        name=name,
        hp=hp,
        mp=mp,
        stats={"hp": hp, "mp": effective_max_mp, "attack": 20, "defense": 30, "magic": magic, "speed": 10},
        defense=30,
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
        resistances=dict(resistances or {}),
        status_resistances={},
        status_effects=[],
        skills=list(skills or []),
        equipment=None,
        action_history=[],
        record=SimpleNamespace(species_id="slime", level=5, ai={"tactic": "balanced"}),
        alive=True,
    )


# {
#   責務: [_make_engine: 指定スキルを必ず選択するテスト用BattleEngineを構築する]
#   処理: [1: 固定乱数と単一スキルを返すinferenceを持つBattleEngineを返す]
#   引数: [chosen_skill: 行動時に返すスキル定義（dict）]
#   戻り値: [engine: 検証用BattleEngineインスタンス（BattleEngine）]
# }
def _make_engine(chosen_skill: dict) -> BattleEngine:
    repo = GameRepository()
    engine = BattleEngine(repo, [], [], rng=random.Random(42), learning_enabled=False)
    engine.inference = SimpleNamespace(choose=lambda *args, **kwargs: chosen_skill)
    return engine


# {
#   責務: [_skills_by_id: data/skills/skills.jsonをID辞書で読み込む]
#   処理: [1: スキル定義JSONを読み込んでidをキーにした辞書を返す]
#   引数: []
#   戻り値: [by_id: スキルIDと定義辞書の対応（dict[str, dict]）]
# }
def _skills_by_id() -> dict[str, dict]:
    skills_doc = json.loads((DATA_ROOT / "skills" / "skills.json").read_text(encoding="utf-8"))
    return {entry["id"]: entry for entry in skills_doc["skills"]}


# {
#   責務: [test_bad_mouth_data_definition_and_possess_unchanged: bad_mouth定義の妥当性とpossessの維持を確認する]
#   処理: [
#     1: DataValidatorでエラーがないことを確認する
#     2: bad_mouthがmp_damage・わるぐちでpossessより低いmp_powerとmp_costであることを確認する
#     3: possessの性能が変更されていないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_bad_mouth_data_definition_and_possess_unchanged() -> None:
    issues = DataValidator(DATA_ROOT).validate()
    assert issues == [], f"DataValidator failed: {issues}"

    by_id = _skills_by_id()
    assert "bad_mouth" in by_id
    bad_mouth = by_id["bad_mouth"]
    possess = by_id["possess"]

    assert bad_mouth["display_name"] == "わるぐち"
    assert bad_mouth["kind"] == "mp_damage"
    assert bad_mouth["element"] == "mental"
    assert "power" not in bad_mouth
    assert "status_effect" not in bad_mouth
    assert float(bad_mouth["mp_power"]) < float(possess["mp_power"])
    assert int(bad_mouth["mp_cost"]) < int(possess["mp_cost"])

    assert possess["display_name"] == "とりつく"
    assert possess["kind"] == "drain_mp"
    assert possess["mp_power"] == 0.14
    assert possess["mp_cost"] == 5


# {
#   責務: [test_bad_mouth_reduces_target_mp_without_hp_damage_or_absorb: MP減少・HP不変・吸収なし・状態異常なしを確認する]
#   処理: [
#     1: 術者の現在MPを最大MP未満にしてbad_mouthを使用する
#     2: 対象のMPだけが減少し、HPと状態異常は変化しないことを確認する
#     3: 術者のMPはmp_costだけ減り、吸収回復が一切起きないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_bad_mouth_reduces_target_mp_without_hp_damage_or_absorb() -> None:
    bad_mouth = _skills_by_id()["bad_mouth"]
    engine = _make_engine(bad_mouth)
    actor = _make_combatant("わるいスライム", hp=100, mp=10, max_mp=30, magic=50, skills=[bad_mouth])
    target = _make_combatant("てき", hp=120, mp=20, max_mp=20, magic=20)

    engine._take_action(actor, [target], [actor])

    expected_loss = max(1, int(50 * float(bad_mouth["mp_power"])))
    assert expected_loss == 4
    assert target.mp == 20 - expected_loss
    assert target.hp == 120
    assert target.status_effects == []
    assert actor.mp == 10 - int(bad_mouth["mp_cost"])
    assert actor.action_history == ["bad_mouth"]


# {
#   責務: [test_bad_mouth_clamps_target_mp_at_zero: MPが少ない対象でも0未満にならないことを確認する]
#   処理: [
#     1: MPが2の対象とMPが0の対象にbad_mouthを使用する
#     2: いずれもMPが0で止まり、負値にならないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_bad_mouth_clamps_target_mp_at_zero() -> None:
    bad_mouth = _skills_by_id()["bad_mouth"]
    engine = _make_engine(bad_mouth)
    actor = _make_combatant("術者", hp=100, mp=20, max_mp=20, magic=100, skills=[bad_mouth])
    low_target = _make_combatant("MP少", hp=100, mp=2, max_mp=20)
    empty_target = _make_combatant("MPゼロ", hp=100, mp=0, max_mp=20)

    engine._take_action(actor, [low_target], [actor])
    assert low_target.mp == 0
    assert low_target.hp == 100

    engine._take_action(actor, [empty_target], [actor])
    assert empty_target.mp == 0
    assert empty_target.hp == 100


# {
#   責務: [test_bad_mouth_weaker_than_possess: 同一条件でbad_mouthのMP減少量がpossessより小さいことを確認する]
#   処理: [
#     1: 同じ魔力・対象MPでbad_mouthとpossessをそれぞれ実行する
#     2: bad_mouthの方がMP減少量が少なく、HPダメージも術者MP回復もないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_bad_mouth_weaker_than_possess() -> None:
    by_id = _skills_by_id()
    bad_mouth = by_id["bad_mouth"]
    possess = by_id["possess"]

    actor_b = _make_combatant("術者B", hp=100, mp=10, max_mp=30, magic=50, skills=[bad_mouth])
    target_b = _make_combatant("敵B", hp=120, mp=30, max_mp=30)
    _make_engine(bad_mouth)._take_action(actor_b, [target_b], [actor_b])

    actor_p = _make_combatant("術者P", hp=100, mp=10, max_mp=30, magic=50, skills=[possess])
    target_p = _make_combatant("敵P", hp=120, mp=30, max_mp=30)
    _make_engine(possess)._take_action(actor_p, [target_p], [actor_p])

    loss_b = 30 - target_b.mp
    loss_p = 30 - target_p.mp
    assert loss_b < loss_p
    assert target_b.hp == 120
    assert target_p.hp < 120
    assert actor_b.mp == 10 - int(bad_mouth["mp_cost"])
    assert actor_p.mp > 10 - int(possess["mp_cost"])


# {
#   責務: [test_bad_mouth_blocked_by_immune_and_absorb: 精神耐性が無効・吸収の対象ではMPが減らないことを確認する]
#   処理: [
#     1: mental無効およびmental吸収の敵にbad_mouthを実行する
#     2: 対象のMP・HPが変化しないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_bad_mouth_blocked_by_immune_and_absorb() -> None:
    bad_mouth = _skills_by_id()["bad_mouth"]
    for resistance in ("immune", "absorb"):
        actor = _make_combatant("術者", hp=100, mp=10, max_mp=30, magic=50, skills=[bad_mouth])
        target = _make_combatant("耐性敵", hp=120, mp=20, max_mp=20, resistances={"mental": resistance})
        _make_engine(bad_mouth)._take_action(actor, [target], [actor])
        assert target.mp == 20
        assert target.hp == 120
