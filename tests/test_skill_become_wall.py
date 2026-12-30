# {
#   責務: [test_skill_become_wall: 防御スキル「壁になる」（become_wall）のPython正本と実Godotプローブを検証する]
#   フィールド: []
# }
from __future__ import annotations

import json
from pathlib import Path
import random
import shutil
import subprocess
import sys
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT / "src"))

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.combatant import Combatant
from kadoka_quest.core.monster import MonsterRecord
from types import SimpleNamespace

import test_gdscript_roster as fixture
from test_gdscript_bootstrap import run_godot


DATA_ROOT = PROJECT_ROOT / "data"

ATTACK = {
    "id": "attack",
    "display_name": "こうげき",
    "kind": "physical",
    "power": 1.0,
    "mp_cost": 0,
}
FIRE_BREATH = {
    "id": "fire_breath",
    "display_name": "かえんの息",
    "kind": "breath",
    "target": "all_enemies",
    "power": 0.55,
    "element": "fire",
    "mp_cost": 6,
}


# {
#   責務: [FirstUsableInference: 常に先頭の使用可能スキルを返すテスト用推論器]
#   フィールド: []
# }
class FirstUsableInference:
    # {
    #   責務: [choose: 先頭のスキルを返す]
    #   処理: [1: skillsが空でなければ先頭要素を返す]
    #   引数: [
    #     _ai: AI設定
    #     skills: 使用可能なスキル一覧
    #     _args: 追加引数
    #   ]
    #   戻り値: [result: 選択したスキルまたはNone]
    # }
    @staticmethod
    def choose(_ai, skills, *_args):
        return skills[0] if skills else None


# {
#   責務: [_become_wall_definition: 正規skills.jsonからbecome_wall定義を読み取る]
#   処理: [1: data/skills/skills.jsonを走査してid一致を返す]
#   引数: []
#   戻り値: [result: become_wallスキル定義（dict）]
# }
def _become_wall_definition() -> dict:
    document = json.loads((DATA_ROOT / "skills" / "skills.json").read_text(encoding="utf-8"))
    return next(skill for skill in document["skills"] if skill["id"] == "become_wall")


# {
#   責務: [_make_combatant: テスト用の戦闘個体を生成する]
#   処理: [1: 指定のスキル・HP・速度でCombatantを作成する]
#   引数: [
#     name: 個体名（str）
#     skills: スキル一覧（list[dict]）
#     hp: 初期HP（int）
#     speed: 素早さ（int）
#   ]
#   戻り値: [result: Combatantインスタンス]
# }
def _make_combatant(name: str, skills: list[dict], *, hp: int = 100, speed: int = 10) -> Combatant:
    record = MonsterRecord({"id": name, "species_id": "test", "name": name, "level": 1}, {})
    combatant = Combatant(
        record=record,
        stats={"hp": 100, "mp": 20, "attack": 20, "defense": 5, "magic": 10, "speed": speed},
        skills=skills,
        resistances={},
    )
    combatant.hp = hp
    return combatant


# {
#   責務: [_make_engine: テスト用のBattleEngineを生成する]
#   処理: [1: 学習無効・先頭スキル選択の最小構成エンジンを作る]
#   引数: []
#   戻り値: [result: BattleEngineインスタンス]
# }
def _make_engine() -> BattleEngine:
    engine = BattleEngine.__new__(BattleEngine)
    engine.rng = random.Random(7)
    engine.learning_enabled = False
    engine.inference = FirstUsableInference()
    engine.log = []
    engine.round_number = 0
    engine.outcome = None
    engine.data_loader = SimpleNamespace(species_definition=lambda _species_id: {})
    return engine


# {
#   責務: [BecomeWallSkillTests: Python正本のbecome_wall定義と戦闘ルールを検証する]
#   フィールド: []
# }
class BecomeWallSkillTests(unittest.TestCase):
    # {
    #   責務: [test_data_definition: data/skills/skills.jsonのbecome_wall定義が要件通りであることを確認する]
    #   処理: [1: 表示名・kind・damage_multiplier・draw_attacksを検査する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_data_definition(self) -> None:
        skill = _become_wall_definition()
        self.assertEqual(skill["display_name"], "壁になる")
        self.assertEqual(skill["kind"], "defend")
        self.assertEqual(skill["damage_multiplier"], 1.0)
        self.assertIs(skill["draw_attacks"], True)

    # {
    #   責務: [test_redirects_single_target_attack_to_user: 複数味方時に敵の単体攻撃が使用者へ集中することを確認する]
    #   処理: [1: wallがbecome_wallを使用後、attackerの単体攻撃が低HPのallyではなくwallへ当たることを確認する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_redirects_single_target_attack_to_user(self) -> None:
        engine = _make_engine()
        ally = _make_combatant("ally", [ATTACK], hp=30)
        wall = _make_combatant("wall", [_become_wall_definition()])
        attacker = _make_combatant("attacker", [ATTACK])

        engine._take_action(wall, [attacker], [ally, wall])
        self.assertTrue(wall.draw_attacks)
        self.assertEqual(wall.guard, 1.0)

        ally_before = ally.hp
        wall_before = wall.hp
        engine._take_action(attacker, [ally, wall], [attacker])

        self.assertEqual(ally.hp, ally_before)
        self.assertLess(wall.hp, wall_before)
        self.assertTrue(any("wallが攻撃を引きつけた。" in line for line in engine.log))

    # {
    #   責務: [test_area_attack_is_not_redirected: 全体攻撃（fire_breath）の対象が変更されないことを確認する]
    #   処理: [1: wallがdraw_attacks状態でもfire_breathはallyとwallの両方へ命中することを確認する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_area_attack_is_not_redirected(self) -> None:
        engine = _make_engine()
        ally = _make_combatant("ally", [ATTACK], hp=80)
        wall = _make_combatant("wall", [_become_wall_definition()], hp=80)
        attacker = _make_combatant("attacker", [FIRE_BREATH])

        engine._take_action(wall, [attacker], [ally, wall])
        resolved = engine._resolve_attack_target(ally, [ally, wall], FIRE_BREATH)
        self.assertIs(resolved, ally)

        ally_before = ally.hp
        wall_before = wall.hp
        engine._take_action(attacker, [ally, wall], [attacker])

        self.assertLess(ally.hp, ally_before)
        self.assertLess(wall.hp, wall_before)

    # {
    #   責務: [test_self_intended_target_processed_normally: 使用者自身が本来の対象だった場合も通常通り処理されることを確認する]
    #   処理: [1: 本来対象がwallの単体攻撃で、対象変更ログを出さずwallが被弾しallyが無傷であることを確認する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_self_intended_target_processed_normally(self) -> None:
        engine = _make_engine()
        wall = _make_combatant("wall", [_become_wall_definition()], hp=30)
        ally = _make_combatant("ally", [ATTACK], hp=100)
        attacker = _make_combatant("attacker", [ATTACK])

        engine._take_action(wall, [attacker], [wall, ally])
        engine.log.clear()
        wall_before = wall.hp
        ally_before = ally.hp
        engine._take_action(attacker, [wall, ally], [attacker])

        self.assertLess(wall.hp, wall_before)
        self.assertEqual(ally.hp, ally_before)
        self.assertFalse(any("攻撃を引きつけた。" in line for line in engine.log))

    # {
    #   責務: [test_draw_attacks_expires_at_round_end: 次ターンには標的集中効果が残らないことを確認する]
    #   処理: [1: run_round終了時にdraw_attacksがFalseへ戻っていることを確認する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_draw_attacks_expires_at_round_end(self) -> None:
        engine = _make_engine()
        ally = _make_combatant("ally", [_become_wall_definition()], speed=20)
        enemy = _make_combatant("enemy", [ATTACK], speed=10)
        engine.allies = [ally]
        engine.enemies = [enemy]

        engine.run_round()

        self.assertFalse(ally.draw_attacks)
        self.assertEqual(ally.guard, 1.0)


# {
#   責務: [BecomeWallGodotTests: 実Godot環境でbecome_wallの単体集中・全体非対象・本人対象・次ターン解除を検証する]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real become_wall probes")
class BecomeWallGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [_add_probe_species: 一時の内容フォルダにbecome_wallとfire_breathを習得した検査用種族を追加する]
    #   処理: [1: slimeをベースにprobe_wall/probe_breath種族ファイルを複製し、skills.jsonだけ差し替える]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def _add_probe_species(self) -> None:
        species_root = self.content / "data" / "species"
        for species_id, skill_id in [("probe_wall", "become_wall"), ("probe_breath", "fire_breath")]:
            dest = species_root / species_id
            shutil.copytree(species_root / "slime", dest)
            species_json = json.loads((dest / "species.json").read_text(encoding="utf-8"))
            species_json["id"] = species_id
            (dest / "species.json").write_text(json.dumps(species_json, ensure_ascii=False), encoding="utf-8")
            (dest / "skills.json").write_text(
                json.dumps({"schema_version": 1, "learnset": [{"level": 1, "skill_id": skill_id}]}, ensure_ascii=False),
                encoding="utf-8",
            )

    # {
    #   責務: [test_real_godot_become_wall: 実Godotでbecome_wallプローブが全件成功することを確認する]
    #   処理: [1: 検査用種族を用意しGodotでimport後にrun_become_wall_probe.gdを実行する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_become_wall(self) -> None:
        self._add_probe_species()
        imported = subprocess.run(
            [str(fixture.GODOT), "--headless", "--path", str(PROJECT_ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        result = run_godot("res://tests/run_become_wall_probe.gd", self.content, self.saves)
        self.assertEqual(result, {"ok": True, "failures": []})


if __name__ == "__main__":
    unittest.main()
