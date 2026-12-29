"""かえんの息（fire_breath）のデータ定義・Python正本・耐性差・全体対象のテスト。"""

# {
#   責務: [test_fire_breath: fire_breathスキルの定義整合性とPython戦闘エンジンでの全体ブレス挙動を検証する]
#   フィールド: []
# }
from __future__ import annotations

import json
import random
from pathlib import Path
from types import SimpleNamespace

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.data.data_validator import DataValidator
from kadoka_quest.data.repository import GameRepository
from kadoka_quest.paths import DATA_ROOT


# {
#   責務: [_make_combatant: テスト用の最小Combatant相当の戦闘個体を構築する]
#   処理: [1: 名前・魔力・HP・MP・属性耐性・スキル一覧を持つSimpleNamespaceを返す]
#   引数: [
#     name: 個体表示名（str）
#     hp: 最大および現在HP（int）
#     mp: 最大および現在MP（int）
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
    magic: int = 40,
    resistances: dict[str, str] | None = None,
    skills: list[dict] | None = None,
) -> SimpleNamespace:
    return SimpleNamespace(
        name=name,
        hp=hp,
        mp=mp,
        stats={"hp": hp, "mp": mp, "attack": 20, "defense": 30, "magic": magic, "speed": 10},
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
#   責務: [test_fire_breath_data_definition_and_validation: data/skills/skills.jsonのfire_breath定義とプロジェクト検証通過を確認する]
#   処理: [
#     1: DataValidatorでdata配下を検証してエラーがないことを確認する
#     2: fire_breathがbreath・fire・all_enemiesかつfireballより低威力で定義されていることを確認する
#     3: 既存8種モンスターに未割当であり、fireballはmagicのまま維持されていることを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_fire_breath_data_definition_and_validation() -> None:
    issues = DataValidator(DATA_ROOT).validate()
    assert issues == [], f"DataValidator failed: {issues}"

    skills_doc = json.loads((DATA_ROOT / "skills" / "skills.json").read_text(encoding="utf-8"))
    by_id = {entry["id"]: entry for entry in skills_doc["skills"]}

    assert "fire_breath" in by_id
    breath = by_id["fire_breath"]
    fireball = by_id["fireball"]

    assert breath["display_name"] == "かえんの息"
    assert breath["kind"] == "breath"
    assert breath["target"] == "all_enemies"
    assert breath["element"] == "fire"
    assert float(breath["power"]) < float(fireball["power"])
    assert fireball["kind"] == "magic"

    # 既存モンスター種族のlearnsetへ無理に割り当てていないことを確認する。
    for species_skills in Path(DATA_ROOT / "species").glob("*/skills.json"):
        doc = json.loads(species_skills.read_text(encoding="utf-8"))
        learned = {entry["skill_id"] for entry in doc.get("learnset", [])}
        assert "fire_breath" not in learned, f"{species_skills} should not learn fire_breath yet"


# {
#   責務: [test_fire_breath_hits_all_enemies_with_fire_resistance_differences: 複数敵全体へのブレス攻撃と炎耐性差を確認する]
#   処理: [
#     1: 炎弱点・通常・炎耐性・無効・吸収の複数敵を用意してfire_breathを実行する
#     2: 全対象へ処理が行われ、weak > normal > strong > immune(0) かつ absorb で回復することを確認する
#     3: MPが1回分だけ消費されることを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_fire_breath_hits_all_enemies_with_fire_resistance_differences() -> None:
    repo = GameRepository()
    skills_doc = json.loads((DATA_ROOT / "skills" / "skills.json").read_text(encoding="utf-8"))
    fire_breath = next(entry for entry in skills_doc["skills"] if entry["id"] == "fire_breath")

    engine = BattleEngine(repo, [], [], rng=random.Random(42), learning_enabled=False)
    # 揺らぎを1.0に固定して耐性倍率差だけを厳密に確認する。
    engine.rng.uniform = lambda a, b: 1.0  # type: ignore[method-assign]
    engine.inference = SimpleNamespace(choose=lambda *args, **kwargs: fire_breath)

    actor = _make_combatant("ドラゴン", hp=150, mp=20, magic=40, skills=[fire_breath])
    weak = _make_combatant("弱点スライム", hp=120, resistances={"fire": "weak"})
    normal = _make_combatant("通常スライム", hp=120, resistances={"fire": "normal"})
    strong = _make_combatant("耐性スライム", hp=120, resistances={"fire": "strong"})
    immune = _make_combatant("無効スライム", hp=120, resistances={"fire": "immune"})
    absorb = _make_combatant("吸収スライム", hp=120, resistances={"fire": "absorb"})
    absorb.hp = 60

    engine._take_action(actor, [weak, normal, strong, immune, absorb], [actor])

    assert actor.mp == 20 - int(fire_breath["mp_cost"])
    weak_dmg = 120 - weak.hp
    normal_dmg = 120 - normal.hp
    strong_dmg = 120 - strong.hp
    immune_dmg = 120 - immune.hp
    absorb_heal = absorb.hp - 60

    assert weak_dmg > normal_dmg > strong_dmg > 0
    assert immune_dmg == 0
    assert absorb_heal > 0
    assert actor.action_history == ["fire_breath"]
