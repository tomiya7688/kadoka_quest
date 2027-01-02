"""速度強化スキル行動の実MP消費・対象選択・期間保持を実GodotとPython正本で比較します。"""

# {
#   責務: [test_gdscript_speed_skill_action: ピオラ行動の数値互換・同値順・抽選値保持・拒否後の資源保持・独立コピーを検証します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import copy
import importlib.util
import math
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import test_gdscript_combatant as combatant
import test_gdscript_roster as fixture
import test_gdscript_turn_order as turn
from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.combatant import Combatant
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.data.repository import GameRepository

CASTER = turn.key("allies", "caster")


# {
#   責務: [unit: 指定ID・速度・MPの満資源個体を作ります]
#   処理: [1: 共用の比較個体へ最大HP/MPを揃えます]
#   引数: [
#     identifier: 個体ID
#     speed: 基本素早さ
#     mp: 最大かつ現在のMP
#   ]
#   戻り値: [result: 六キー資源snapshot（dict）]
# }
def unit(identifier, speed=10, mp=20):
    snapshot = turn.member(identifier, speed, hp=100)
    snapshot["stats"].update(hp=100, mp=mp)
    snapshot["mp"] = mp
    return snapshot


# {
#   責務: [make_case: 術者が最速で最初に行動する満資源ケースを作ります]
#   処理: [1: 味方三体と敵一体、習得・初期倍率・明示順を独立コピーで組み立てます]
#   引数: [
#     steps: 明示操作列（list）
#     multipliers: 味方の初期倍率。省略時は全員1（dict）
#     skills: 追加定義を含むスキル文書。省略時は正規一覧（dict）
#     learned: 術者の習得ID（list）
#   ]
#   戻り値: [result: プローブ専用ケース（dict）]
# }
def make_case(steps, multipliers=None, skills=None, learned=("piora",)):
    allies = [unit("caster", 40), unit("slow", 5), unit("mid", 8), unit("fast", 30)]
    enemies = [unit("foe", 1)]
    base = {"caster": 1.0, "slow": 1.0, "mid": 1.0, "fast": 1.0, **(multipliers or {})}
    document = skills or json.loads((fixture.ROOT / "data/skills/skills.json").read_text(encoding="utf-8"))
    return {
        "allies": allies,
        "enemies": enemies,
        "skills": copy.deepcopy(document),
        "learned": {"allies": {"caster": list(learned)}},
        "multipliers": {"allies": base, "enemies": {"foe": 1.0}},
        "order": turn.participants(allies, enemies),
        "steps": [{"kind": "next"}, *steps],
    }


# {
#   責務: [SpeedSkillActionTests: 実Godotプローブの観測を実Pythonの速度強化行動と照合します]
#   フィールド: [folder: プローブ要求JSONだけを作る専用一時領域（Path）]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real speed skill actions")
class SpeedSkillActionTests(unittest.TestCase):
    # {
    #   責務: [setUp: 実セーブと独立したプローブ要求先を用意します]
    #   処理: [1: 専用一時領域を作ります]
    #   引数: [self: 専用領域の所有者]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-speed-skill-")
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)

    # {
    #   責務: [invoke: ケースを実Godotへ渡し、診断のない観測だけを返します]
    #   処理: [1: 専用JSONを書いてプローブを実行し、解析/実行診断と非ゼロ終了を失敗にします]
    #   引数: [
    #     self: 専用領域の所有者
    #     cases: プローブ専用ケースの列（list）
    #   ]
    #   戻り値: [result: 各ケースの観測（list）]
    # }
    def invoke(self, cases):
        path = self.folder / "request.json"
        path.write_text(json.dumps({"cases": cases}), encoding="utf-8")
        process = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(fixture.ROOT / "gdscript"),
                "--script",
                "res://tests/run_speed_skill_probe.gd",
                "--",
                str(path),
            ],
            cwd=self.folder,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
        )
        self.assertEqual(process.returncode, 0, process.stderr + process.stdout)
        self.assertNotIn("SCRIPT ERROR", process.stderr)
        self.assertNotIn("ERROR:", process.stderr)
        for line in process.stdout.splitlines():
            if line.startswith("KADOKA_SPEED_SKILL_RESULT="):
                results = json.loads(base64.b64decode(line.split("=", 1)[1]))["results"]
                for result in results:
                    self.assertTrue(result["independent"])
                    self.assertTrue(result["input_preserved"])
                return results
        self.fail(process.stderr + process.stdout)

    # {
    #   責務: [python_action: 実Pythonの_take_actionでピオラを実行し、対象・倍率・期間・術者MPを返します]
    #   処理: [1: 生存友軍の列順を保ち、AI選択と乱数だけを固定して数値は実装そのものを使います]
    #   引数: [
    #     self: 比較先の所有者
    #     case: 比較するプローブケース（dict）
    #     roll: randintが返す抽選値（int）
    #     dead: 戦闘前に倒れている味方ID（tuple）
    #   ]
    #   戻り値: [result: 対象ID・速度倍率・残り期間・復元先・術者MP・randint引数（dict）]
    # }
    def python_action(self, case, roll, dead=()):
        engine = BattleEngine(GameRepository(fixture.ROOT / "data"), [], [], learning_enabled=False)
        team = []
        for snapshot in case["allies"]:
            entry = Combatant(
                MonsterRecord(copy.deepcopy(snapshot["identity"]), {"keep": [12, 34]}),
                copy.deepcopy(snapshot["stats"]),
                [],
                {},
            )
            entry.hp, entry.mp = (0 if snapshot["identity"]["id"] in dead else snapshot["hp"]), snapshot["mp"]
            entry.speed_multiplier = case["multipliers"]["allies"][snapshot["identity"]["id"]]
            team.append(entry)
        definition = next(item for item in case["skills"]["skills"] if item["id"] == "piora")
        actor = team[0]
        engine.inference.choose = mock.Mock(return_value=definition)
        engine.learning.learn, engine.rng = mock.Mock(), mock.Mock()
        engine.rng.randint.return_value = roll
        engine._take_action(actor, [], [member for member in team if member.alive])
        target = next(member for member in team if member.timed_buff_turns)
        return {
            "target": case["allies"][team.index(target)]["identity"]["id"],
            "multiplier": target.speed_multiplier,
            "turns": target.timed_buff_turns["speed_multiplier"],
            "baseline": target.timed_buff_baselines["speed_multiplier"],
            "mp": actor.mp,
            "randint": [call.args for call in engine.rng.randint.call_args_list],
        }

    # {
    #   責務: [test_lowest_multiplier_target_and_numbers_match_python: 最小倍率・同値の先頭・死亡除外・期間/MPをPythonへ照合します]
    #   処理: [1: 倍率の組合せと抽選値ごとにGodotの速度/MPを実Pythonと比較します]
    #   引数: [self: 数値互換を検証するテストケース]
    #   戻り値: [result: なし（None）。不一致はassertionで報告します]
    # }
    def test_lowest_multiplier_target_and_numbers_match_python(self):
        scenarios = [
            ({"slow": 0.9, "mid": 1.1}, 4, ()),
            ({"slow": 1.0, "mid": 1.0, "fast": 1.0}, 3, ()),
            ({"caster": 0.8, "slow": 0.8}, 6, ()),
            ({"slow": 0.8, "mid": 0.9}, 5, ("slow",)),
            ({"caster": 2.0, "slow": 1.7, "mid": 1.6, "fast": 1.8}, 3, ()),
        ]
        cases = []
        for multipliers, roll, dead in scenarios:
            steps = [{"kind": "take_damage", "target": turn.key("allies", name), "amount": 100} for name in dead]
            steps.append({"kind": "skill", "skill_id": "piora", "duration_roll": roll})
            cases.append(make_case(steps, multipliers))
        for case, (multipliers, roll, dead), observed in zip(cases, scenarios, self.invoke(cases)):
            with self.subTest(multipliers=multipliers, dead=dead):
                expected = self.python_action(case, roll, dead)
                result = observed["steps"][-1]["result"]
                self.assertTrue(result.get("executed"), result)
                self.assertEqual(result["target"], turn.key("allies", expected["target"]))
                speed = observed["steps"][-1]["speeds"]["teams"]["allies"][result["target"]["id"]]
                self.assertEqual(
                    speed,
                    {
                        "speed_multiplier": expected["multiplier"],
                        "remaining_turns": expected["turns"],
                        "baseline_multiplier": expected["baseline"],
                    },
                )
                self.assertEqual(result["duration"], roll)
                self.assertEqual(result["spent_mp"], 20 - expected["mp"])
                self.assertEqual(observed["steps"][-1]["numeric"]["teams"]["allies"][0]["mp"], expected["mp"])
                self.assertEqual(expected["randint"], [(3, 6)])
                # 行動後は予約が完了し、同じ予約の再送はできません。
                self.assertIsNone(observed["steps"][-1]["numeric"]["pending"])

    # {
    #   責務: [test_rejections_keep_resources_and_roll_is_bound_to_ticket: 不正/MP不足の拒否後に資源を保持し、抽選値を同じ行動票へ固定します]
    #   処理: [1: 不正要求・範囲外/欠落/不要な抽選値・MP不足を順に送り、MP回復後に同じ票を再試行します]
    #   引数: [self: 拒否と再試行を検証するテストケース]
    #   戻り値: [result: なし（None）。不一致はassertionで報告します]
    # }
    def test_rejections_keep_resources_and_roll_is_bound_to_ticket(self):
        low = [{"kind": "pay_mp", "target": CASTER, "cost": 18}]
        steps = [
            {"kind": "skill", "skill_id": "small_heal", "duration_roll": 4},
            {"kind": "skill", "skill_id": "piora", "duration_roll": 7},
            {"kind": "skill", "skill_id": "piora"},
            {"kind": "raw", "request": {"skill_id": "piora"}},
            {"kind": "raw", "request": {"ticket": None, "skill_id": "piora", "target": CASTER}},
            *low,
            {"kind": "skill", "skill_id": "piora", "duration_roll": 4},
            {"kind": "skill", "skill_id": "piora", "duration_roll": 5},
            {"kind": "restore_mp", "target": CASTER, "amount": 18},
            {"kind": "skill", "skill_id": "piora", "duration_roll": 5},
            {"kind": "skill", "skill_id": "piora", "duration_roll": 4.0, "json_ticket": True},
            {"kind": "skill", "skill_id": "piora", "duration_roll": 4},
        ]
        [observed] = self.invoke([make_case(steps, {"slow": 0.9})])
        results = [step["result"] for step in observed["steps"]]
        self.assertEqual(results[1]["reason"], "skill_not_learned")
        self.assertEqual(results[2]["reason"], "invalid_speed_buff_duration_roll")
        self.assertEqual(results[3]["reason"], "missing_speed_buff_duration_roll")
        self.assertEqual(results[4]["reason"], "invalid_speed_skill_request")
        self.assertFalse(results[5]["ok"])
        self.assertEqual(results[7]["reason"], "insufficient_mp")
        self.assertEqual(results[8]["reason"], "duration_roll_conflict")
        self.assertEqual(results[10]["reason"], "duration_roll_conflict")
        for index in (1, 2, 3, 4, 5, 7, 8, 10):
            self.assertFalse(results[index]["ok"])
        # 拒否では資源・速度・予約が初期のまま残ります。
        for index in (1, 2, 3, 4, 5, 7, 8, 10):
            self.assertEqual(observed["steps"][index]["numeric"]["teams"]["allies"][0]["mp"], 2 if index in (7, 8) else 20)
            self.assertEqual(observed["steps"][index]["numeric"]["pending"]["stage"], "offered")
            self.assertEqual(observed["steps"][index]["speeds"]["teams"]["allies"]["slow"]["remaining_turns"], 0)
        # MP回復後の同じ票は、先に保持した抽選値4（JSONのfloat票でも）で成功し、衝突する5は拒否されます。
        final = results[11]
        self.assertTrue(final["ok"] and final["executed"], final)
        self.assertEqual(final["duration"], 4)
        self.assertEqual(final["target"], turn.key("allies", "slow"))
        # 実行済みの票は再利用できません。
        self.assertFalse(results[12]["ok"])

    # {
    #   責務: [test_mod_self_buff_without_duration_and_unexpected_roll: 自己対象・期間なしMODと不要な抽選値の拒否を確認します]
    #   処理: [1: target=selfで期間なしの互換定義を実行し、抽選値付きの別ケースを拒否します]
    #   引数: [self: MOD互換を検証するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_mod_self_buff_without_duration_and_unexpected_roll(self):
        skills = json.loads((fixture.ROOT / "data/skills/skills.json").read_text(encoding="utf-8"))
        skills["skills"].append(
            {
                "id": "mod_self",
                "display_name": "自己加速",
                "kind": "buff",
                "speed_multiplier": 2,
                "mp_cost": 3,
                "target": "self",
            }
        )
        steps = [{"kind": "skill", "skill_id": "mod_self", "duration_roll": 3}, {"kind": "skill", "skill_id": "mod_self"}]
        observed = self.invoke([make_case(steps, skills=skills, learned=("piora", "mod_self"), multipliers={"caster": 1.1})])[
            0
        ]
        self.assertEqual(observed["steps"][1]["result"]["reason"], "unexpected_speed_buff_duration_roll")
        done = observed["steps"][2]["result"]
        self.assertTrue(done["executed"], done)
        self.assertEqual(done["target"], CASTER)
        self.assertIsNone(done["duration"])
        self.assertEqual(done["spent_mp"], 3)
        self.assertEqual(
            observed["steps"][2]["speeds"]["teams"]["allies"]["caster"],
            {"speed_multiplier": 2.0, "remaining_turns": 0, "baseline_multiplier": 2.0},
        )

    # {
    #   責務: [test_application_entry_uses_saved_records_and_legacy_start_is_unconnected: 保存個体の専用開始から速度強化を実行し、従来開始では未接続のままであることを確認します]
    #   処理: [1: 習得済みball_slimeと敵を専用開始/従来開始し、範囲期間の要求を同じ入口で成功/拒否させます]
    #   引数: [self: Application調停を検証するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_application_entry_uses_saved_records_and_legacy_start_is_unconnected(self):
        records = {
            "allies": [combatant.record("caster", "ball_slime", level=30), combatant.record("buddy", "slime", level=1)],
            "enemies": [combatant.record("foe", "slime", level=1)],
        }
        order = [turn.key("allies", "caster"), turn.key("allies", "buddy"), turn.key("enemies", "foe")]
        base = {
            "joined": True,
            "project_root": str(fixture.ROOT),
            "records": records,
            "order": order,
            "multipliers": {"allies": {"caster": 1.0, "buddy": 0.7}, "enemies": {"foe": 1.0}},
        }
        skill = {"kind": "skill", "skill_id": "piora", "duration_roll": 5}
        cases = [
            {**base, "steps": [{"kind": "next"}, {"kind": "skill", "skill_id": "piora"}, skill]},
            {**base, "legacy": True, "steps": [{"kind": "next"}, skill]},
        ]
        modern, legacy = self.invoke(cases)
        steps = [step["result"] for step in modern["steps"]]
        self.assertTrue(modern["started"]["ok"], modern["started"])
        self.assertEqual(steps[1]["reason"], "missing_speed_buff_duration_roll")
        self.assertTrue(steps[2]["executed"], steps[2])
        self.assertEqual(steps[2]["target"], turn.key("allies", "buddy"))
        self.assertEqual(
            modern["steps"][2]["speeds"]["teams"]["allies"]["buddy"],
            {"speed_multiplier": 1.5, "remaining_turns": 5, "baseline_multiplier": 0.7},
        )
        self.assertEqual(legacy["steps"][1]["result"], {"ok": False, "reason": "not_initialized"})

    # {
    #   責務: [test_performance_validator_requires_real_actions_and_fixed_states: 性能検査は実行・終端経過・全反復・MP消費・有限時間を要求します]
    #   処理: [1: 実Godotの小反復を取得し、結果の改ざんと端数反復を検証器が拒否するか確認します]
    #   引数: [self: 専用要求先を所有するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_performance_validator_requires_real_actions_and_fixed_states(self):
        path = fixture.ROOT / "tools/performance-check/script/check_gdscript_speed_skill.py"
        spec = importlib.util.spec_from_file_location("speed_skill_performance", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        request = {"performance": True, "iterations": 16, "samples": 3, "warmup": 8}
        file = self.folder / "request.json"
        file.write_text(json.dumps(request), encoding="utf-8")
        process = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(fixture.ROOT / "gdscript"),
                "--script",
                "res://tests/run_speed_skill_probe.gd",
                "--",
                str(file),
            ],
            cwd=self.folder,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
        )
        self.assertEqual(process.returncode, 0, process.stderr)
        line = next(line for line in process.stdout.splitlines() if line.startswith("KADOKA_SPEED_SKILL_RESULT="))
        observed = json.loads(base64.b64decode(line.split("=", 1)[1]))
        # 小反復は機能結果の採取だけに使い、性能合否は標準CLIの実測で別に判定します。
        candidate = {**observed, "microseconds": 1000.0}
        self.assertTrue(module.valid_result(candidate, request), observed)
        for field, value in (
            ("completed", 0),
            ("completed", True),
            ("last", {}),
            ("speeds", {}),
            ("numeric", {}),
            ("input_preserved", False),
            ("iterations", True),
            ("microseconds", float("nan")),
            ("microseconds", True),
            ("microseconds", -1),
            ("microseconds", 3001),
        ):
            self.assertFalse(module.valid_result({**candidate, field: value}, request), field)
        changed = copy.deepcopy(candidate)
        changed["speeds"]["teams"]["allies"]["member_0"]["remaining_turns"] = 4
        self.assertFalse(module.valid_result(changed, request))
        changed = copy.deepcopy(candidate)
        changed["numeric"]["teams"]["enemies"][3]["mp"] = 100
        self.assertFalse(module.valid_result(changed, request))
        self.assertTrue(math.isfinite(observed["microseconds"]))


if __name__ == "__main__":
    unittest.main()
