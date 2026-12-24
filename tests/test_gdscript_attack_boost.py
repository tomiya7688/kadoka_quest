"""攻撃力強化の特技を実Godotで検査し、同じ条件の数値をPython正本と照合します。"""

# {
#   責務: [test_gdscript_attack_boost: 付与・使い切り・対象・画面の検査とPythonとのダメージ一致を確認します]
#   フィールド: []
# }
from __future__ import annotations

import copy
import itertools
import json
import subprocess
import unittest
from unittest import mock

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.combatant import Combatant
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.data.repository import GameRepository

import test_gdscript_roster as fixture
from test_gdscript_bootstrap import run_godot

ROOT = fixture.ROOT
VENOM = {
    "id": "probe_venom",
    "display_name": "どくづき",
    "kind": "physical",
    "power": 1.3,
    "mp_cost": 1,
    "status_effect": {"id": "poison", "display_name": "どく", "chance": 0.0},
}


# {
#   責務: [make_cases: 端数の出る攻撃力と倍率、会心、乱数、ぼうぎょ、装備の組を作ります]
#   処理: [1: 組を直積し、防御力と揺らぎは順番に切り替えます]
#   引数: []
#   戻り値: [result: 比較条件の列（list）]
# }
def make_cases():
    pairs = [(7, "focus"), (7, "baishiru"), (13, "cheer"), (3, "cheer"), (101, "focus"), (25, "baishiru")]
    cases = []
    product = itertools.product(pairs, ("attack", "physical", "status"), (0.0, 0.999), (False, True), (False, True))
    for index, ((attack, boost), path, roll, guard, gear) in enumerate(product):
        skill_id = {"attack": "attack", "physical": "body_bash", "status": "probe_venom"}[path]
        equipment = {}
        if gear:
            equipment = {
                "allowed_species_ids": ["slime"],
                "fixed_bonus_damage": 3,
                "skill_modifiers": {skill_id: {"power_multiplier": 1.5}},
            }
        cases.append(
            {
                "attack": attack,
                "boost": boost,
                "path": path,
                "skill_id": skill_id,
                "roll": roll,
                "guard": guard,
                "equipment": equipment,
                "defense": (0, 10)[(index // 2) % 2],
                "variance": (0.92, 1.0, 1.08)[index % 3],
            }
        )
    return cases


# {
#   責務: [AttackBoostTests: 実Godotの攻撃力強化を検査します]
#   フィールド: [setUp: 共用の専用内容フォルダの準備]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real attack boost actions")
class AttackBoostTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [python_case: 正本の_take_actionで強化の後に二回攻撃した数値を返します]
    #   処理: [1: AIの選択と乱数だけを固定し、倍率とダメージは実装をそのまま使います]
    #   引数: [
    #     self: テストケース
    #     case: 比較条件（dict）
    #   ]
    #   戻り値: [result: 二回分の実効攻撃力・残りHP・倍率（list）]
    # }
    def python_case(self, case):
        engine = BattleEngine(GameRepository(ROOT / "data"), [], [], learning_enabled=False)
        document = json.loads((ROOT / "data/skills/skills.json").read_text(encoding="utf-8"))
        definitions = {item["id"]: item for item in [*document["skills"], VENOM]}

        # {
        #   責務: [combatant: 比較用の満資源の戦闘個体を作ります]
        #   処理: [1: 能力値を固定してCombatantを構築します]
        #   引数: [
        #     identifier: 個体ID（str）
        #     attack: 攻撃力（int）
        #     defense: 防御力（int）
        #   ]
        #   戻り値: [result: 戦闘個体（Combatant）]
        # }
        def combatant(identifier, attack, defense):
            identity = {"id": identifier, "species_id": "slime", "name": identifier}
            stats = {"hp": 1000, "mp": 50, "attack": attack, "defense": defense, "magic": 10, "speed": 10}
            entry = Combatant(MonsterRecord(identity, {}), stats, [], {})
            entry.hp, entry.mp = 1000, 50
            return entry

        actor = combatant("a1", case["attack"], 5)
        target = combatant("e1", 20, case["defense"])
        actor.equipment = copy.deepcopy(case["equipment"])
        engine.learning.learn, engine.rng = mock.Mock(), mock.Mock()
        engine.rng.random.return_value = case["roll"]
        engine.rng.uniform.return_value = case["variance"]
        engine.inference.choose = mock.Mock(return_value=definitions[case["boost"]])
        engine._take_action(actor, [target], [actor])
        engine.inference.choose = mock.Mock(return_value=definitions[case["skill_id"]])
        observed = []
        for _ in range(2):
            attack = int(actor.stats["attack"] * actor.attack_multiplier)
            target.guard = 0.5 if case["guard"] else 1.0
            engine._take_action(actor, [target], [actor])
            observed.append({"attack": attack, "hp": target.hp, "multiplier": actor.attack_multiplier})
        return observed

    # {
    #   責務: [test_real_godot_attack_boost: probeの検査とPythonとの数値一致を確認します]
    #   処理: [
    #     1: 資源importの後に要求ファイルを渡してprobeを実行します
    #     2: 失敗が無いことと、全条件がPythonと一致することを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_attack_boost(self):
        cases = make_cases()
        request = self.content / "attack_boost_request.json"
        request.write_text(json.dumps({"venom": VENOM, "cases": cases}, ensure_ascii=False), encoding="utf-8")
        imported = subprocess.run(
            [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        result = run_godot("res://tests/run_attack_boost_probe.gd", self.content, request)
        self.assertEqual(result["failures"], [])
        self.assertEqual(len(result["results"]), len(cases))
        for case, observed in zip(cases, result["results"]):
            with self.subTest(case=case):
                self.assertEqual(observed, self.python_case(case))


if __name__ == "__main__":
    unittest.main()
