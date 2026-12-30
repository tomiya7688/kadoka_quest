"""汎用毒属性単体魔法「毒光線」（poison_beam）のPython正本とGodot実装を検証します。"""

# {
#   責務: [test_skill_poison_beam: poison_beamのデータ契約・耐性別ダメージ/毒付与・Godotプローブを検証する]
#   フィールド: []
# }
from __future__ import annotations

import json
import os
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT / "src"))

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.combatant import Combatant
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.core.status_effects import has_status

import test_gdscript_roster as fixture
from test_gdscript_bootstrap import run_godot


# {
#   責務: [FixedRng: ダメージ揺らぎと状態付与判定値を固定するテスト用乱数]
#   フィールド: [roll: random()が返す固定値（float）]
# }
class FixedRng:
    # {
    #   責務: [__init__: 状態付与判定用の固定乱数値を保持する]
    #   処理: [1: rollをインスタンス属性へ保存する]
    #   引数: [
    #     self: FixedRng
    #     roll: random()の戻り値（float）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def __init__(self, roll: float = 0.0) -> None:
        self.roll = roll

    # {
    #   責務: [uniform: ダメージ揺らぎを等倍固定で返す]
    #   処理: [1: 1.0を返す]
    #   引数: [
    #     _low: 下限（float）
    #     _high: 上限（float）
    #   ]
    #   戻り値: [result: 1.0（float）]
    # }
    @staticmethod
    def uniform(_low: float, _high: float) -> float:
        return 1.0

    # {
    #   責務: [random: 状態付与判定用の固定乱数値を返す]
    #   処理: [1: 保持したrollを返す]
    #   引数: [self: FixedRng]
    #   戻り値: [result: 固定乱数値（float）]
    # }
    def random(self) -> float:
        return self.roll


# {
#   責務: [load_poison_beam: skills.jsonからpoison_beam定義を読み込む]
#   処理: [1: skills一覧からidがpoison_beamの定義を1件返す]
#   引数: []
#   戻り値: [result: poison_beamスキル定義（dict）]
# }
def load_poison_beam() -> dict:
    data = json.loads((PROJECT_ROOT / "data" / "skills" / "skills.json").read_text(encoding="utf-8"))
    matches = [skill for skill in data["skills"] if skill.get("id") == "poison_beam"]
    if len(matches) != 1:
        raise AssertionError(f"Expected exactly one poison_beam definition, got {len(matches)}")
    return matches[0]


# {
#   責務: [make_combatant: 毒光線テスト用の最小戦闘個体を構築する]
#   処理: [1: 指定HP・魔力・属性耐性・状態耐性を持つCombatantを生成する]
#   引数: [
#     name: 個体名（str）
#     hp: 初期HP（int）
#     magic: 魔力（int）
#     resistances: 属性耐性辞書（dict[str, str] | None）
#     status_resistances: 状態耐性辞書（dict[str, str] | None）
#   ]
#   戻り値: [result: 戦闘個体（Combatant）]
# }
def make_combatant(
    name: str,
    *,
    hp: int = 100,
    magic: int = 40,
    resistances: dict[str, str] | None = None,
    status_resistances: dict[str, str] | None = None,
) -> Combatant:
    record = MonsterRecord({"id": name, "species_id": "test", "name": name, "level": 1}, {})
    combatant = Combatant(
        record=record,
        stats={"hp": 100, "mp": 20, "attack": 10, "defense": 10, "magic": magic, "speed": 10},
        skills=[],
        resistances=resistances or {},
        status_resistances=status_resistances or {},
    )
    combatant.hp = hp
    combatant.mp = 20
    return combatant


# {
#   責務: [make_engine: 固定乱数を持つ最小BattleEngineを構築する]
#   処理: [1: rng・log・data_loaderだけを設定したBattleEngineを返す]
#   引数: [roll: random()が返す固定値（float）]
#   戻り値: [result: BattleEngine]
# }
def make_engine(roll: float) -> BattleEngine:
    engine = BattleEngine.__new__(BattleEngine)
    engine.rng = FixedRng(roll)
    engine.log = []
    engine.data_loader = SimpleNamespace(species_definition=lambda _species_id: {})
    return engine


# {
#   責務: [PoisonBeamSkillTests: poison_beamのデータ・Python正本・Godotプローブを検証する]
#   フィールド: []
# }
class PoisonBeamSkillTests(unittest.TestCase):
    # {
    #   責務: [test_skill_definition_and_project_contract: poison_beam定義とproject.jsonの整合を確認する]
    #   処理: [1: id・表示名・属性・小ダメージ・毒状態追加効果・element_ids登録を検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_skill_definition_and_project_contract(self) -> None:
        project = json.loads((PROJECT_ROOT / "data" / "project.json").read_text(encoding="utf-8"))
        self.assertIn("poison", project["validation"]["element_ids"])
        skill = load_poison_beam()
        self.assertEqual(skill["display_name"], "毒光線")
        self.assertEqual(skill["kind"], "magic")
        self.assertEqual(skill["element"], "poison")
        self.assertLess(skill["power"], 0.75)
        self.assertEqual(skill["status_effect"]["id"], "poison")
        self.assertGreater(skill["status_effect"]["chance"], 0.0)

    # {
    #   責務: [test_damage_and_status_follow_poison_element_resistance: 毒属性耐性に応じたダメージと毒付与確率を確認する]
    #   処理: [1: weak/normal/strongのそれぞれでダメージと付与確率境界を検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_damage_and_status_follow_poison_element_resistance(self) -> None:
        skill = load_poison_beam()
        cases = [
            ("weak", 25, 0.60, True),
            ("weak", 25, 0.63, False),
            ("normal", 18, 0.49, True),
            ("normal", 18, 0.51, False),
            ("strong", 10, 0.24, True),
            ("strong", 10, 0.26, False),
        ]
        for level, expected_damage, roll, expected_poisoned in cases:
            with self.subTest(level=level, roll=roll):
                engine = make_engine(roll)
                actor = make_combatant("actor")
                target = make_combatant("target", resistances={"poison": level})
                engine._attack(actor, target, skill)
                self.assertEqual(100 - target.hp, expected_damage)
                self.assertEqual(has_status(target.status_effects, "poison"), expected_poisoned)

    # {
    #   責務: [test_immune_and_absorb_block_damage_and_poison: 無効と吸収で毒が付与されないことを確認する]
    #   処理: [1: immuneでダメージ0・非付与、absorbで回復・非付与を検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_immune_and_absorb_block_damage_and_poison(self) -> None:
        skill = load_poison_beam()

        immune_engine = make_engine(0.0)
        actor = make_combatant("actor")
        immune_target = make_combatant("immune", hp=70, resistances={"poison": "immune"})
        immune_engine._attack(actor, immune_target, skill)
        self.assertEqual(immune_target.hp, 70)
        self.assertFalse(has_status(immune_target.status_effects, "poison"))

        absorb_engine = make_engine(0.0)
        absorb_target = make_combatant("absorb", hp=70, resistances={"poison": "absorb"})
        absorb_engine._attack(actor, absorb_target, skill)
        self.assertEqual(absorb_target.hp, 79)
        self.assertFalse(has_status(absorb_target.status_effects, "poison"))

    # {
    #   責務: [test_status_resistances_override_element_resistance: 個別status_resistancesの優先適用を確認する]
    #   処理: [1: resistances=weak・status_resistances=strongでダメージ1.5倍かつ確率0.25を検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_status_resistances_override_element_resistance(self) -> None:
        skill = load_poison_beam()
        engine = make_engine(0.30)
        actor = make_combatant("actor")
        target = make_combatant(
            "target",
            resistances={"poison": "weak"},
            status_resistances={"poison": "strong"},
        )
        engine._attack(actor, target, skill)
        self.assertEqual(100 - target.hp, 25)
        self.assertFalse(has_status(target.status_effects, "poison"))

    # {
    #   責務: [test_godot_poison_beam_probe: 実Godotでpoison_beamの分類と耐性別挙動を検証する]
    #   処理: [1: 一時作業領域でrun_poison_beam_probe.gdを実行して全検証成功を確認する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    @unittest.skipUnless(os.environ.get("KADOKA_GODOT_EXECUTABLE"), "Set KADOKA_GODOT_EXECUTABLE for Godot probe")
    def test_godot_poison_beam_probe(self) -> None:
        fixture.GDScriptRosterTests.setUp(self)
        result = run_godot("res://tests/run_poison_beam_probe.gd", self.content, self.saves)
        self.assertEqual(result, {"ok": True, "failures": []})
