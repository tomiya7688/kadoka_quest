"""CommandObedienceContract (GDScript) と Python 正本契約の一致を実Godotで照合します。"""

# {
#   責務: [test_gdscript_command_obedience: 個別命令と従属度契約のGDScript実装を実Godotで実行し、Python正本と全ケース照合します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import random
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

from kadoka_quest.core.ai import default_ai, get_command_obedience
from kadoka_quest.core.battle_inference import BattleInference

GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
PREFIX = "KADOKA_COMMAND_OBEDIENCE_RESULT="
SKILLS = [
    {"id": "attack", "display_name": "こうげき", "kind": "physical", "mp_cost": 0},
    {"id": "defend", "display_name": "ぼうぎょ", "kind": "defend", "mp_cost": 0},
    {"id": "heal", "display_name": "ホイミ", "kind": "heal", "mp_cost": 4},
    {"id": "spark", "display_name": "スパーク", "kind": "magic", "mp_cost": 6},
    {"id": "piora", "display_name": "ピオラ", "kind": "buff", "mp_cost": 5},
    {"id": "field_only_skill", "display_name": "ルーラ", "kind": "buff", "mp_cost": 0, "field_only": True},
]


# {
#   責務: [ScriptedRng: 事前乱数列を順に返すテスト用乱数源を表します]
#   フィールド: [
#     _draws: 事前に引いた乱数列（list[float]）
#     _cursor: 次に返す位置（int）
#   ]
# }
class ScriptedRng:
    # {
    #   責務: [__init__: 乱数列と取り出し位置を初期化します]
    #   処理: [1: 乱数列を保持し、位置を0へ初期化します]
    #   引数: [
    #     self: 処理対象インスタンス
    #     draws: 事前に引いた乱数列（list[float]）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def __init__(self, draws: list[float]) -> None:
        self._draws = draws
        self._cursor = 0

    # {
    #   責務: [random: 次の事前乱数値を返し、位置を一つ進めます]
    #   処理: [1: 現在位置の値を返してカーソルを進めます]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [value: 次の乱数値（float）]
    # }
    def random(self) -> float:
        value = self._draws[self._cursor]
        self._cursor += 1
        return value

    # {
    #   責務: [uniform: random.uniformと同じ式で範囲内の値を返します]
    #   処理: [1: low + (high - low) * random() を返します]
    #   引数: [
    #     self: 処理対象インスタンス
    #     low: 下限（float）
    #     high: 上限（float）
    #   ]
    #   戻り値: [value: 範囲内の値（float）]
    # }
    def uniform(self, low: float, high: float) -> float:
        return low + (high - low) * self.random()

    # {
    #   責務: [choice: 事前乱数値で列から一つ選びます]
    #   処理: [1: 乱数値に列長を掛けて要素を返します]
    #   引数: [
    #     self: 処理対象インスタンス
    #     sequence: 候補の列（Sequence）
    #   ]
    #   戻り値: [value: 選ばれた要素（Any）]
    # }
    def choice(self, sequence):
        return sequence[min(int(self.random() * len(sequence)), len(sequence) - 1)]


# {
#   責務: [python_reference_resolve: Python正本と同じ命令従属・フォールバック契約を事前乱数列で評価します]
#   処理: [
#     1: MPと物理封印で使用可能スキルを絞り込む
#     2: 味方へのcommanded計画は実行可否・主人公100%・仲間obedience抽選を順に判定する
#     3: 拒否・実行不能・auto・敵はBattleInference.chooseへ委ねる
#   ]
#   引数: [case: Godotプローブへ渡す1ケース分の要求辞書（dict）]
#   戻り値: [result: decision・log_category・skill_id・target_id・obedience_rolled・obedienceを持つ期待結果（dict）]
# }
def python_reference_resolve(case: dict) -> dict:
    actor = case["actor"]
    ai = case["ai"]
    skills = case["skills"]
    situation = case["situation"]
    command_plan = case.get("command_plan")
    valid_target_ids = case.get("valid_target_ids")

    usable = [s for s in skills if int(s.get("mp_cost", 0)) <= int(actor.get("mp", 0))]
    if actor.get("physical_locked"):
        usable = [s for s in usable if s.get("kind") != "physical"]

    species_id = str(actor.get("species_id", ""))
    side = str(actor.get("side", "allies"))
    obedience = 1.0 if species_id == "hero" else get_command_obedience(ai)
    rng = ScriptedRng(list(situation["draws"]))
    inference = BattleInference()

    # {
    #   責務: [_choose_ai: BattleInferenceで通常AI選択を行う]
    #   処理: [1: 事前乱数源でスキルを1つ選ぶ]
    #   引数: []
    #   戻り値: [result: 選択されたスキルIDまたはNone（str | None）]
    # }
    def _choose_ai() -> str | None:
        chosen = inference.choose(
            ai,
            usable,
            situation["hp_ratio"],
            situation["ally_missing_hp_ratio"],
            situation["mp_ratio"],
            rng,
            situation.get("context_tags", []),
        )
        return chosen["id"] if chosen else None

    if side != "enemies" and isinstance(command_plan, dict):
        plan_actor = str(command_plan.get("actor_id", ""))
        actor_id = str(actor.get("id", ""))
        actor_matches = not plan_actor or not actor_id or plan_actor == actor_id
        if actor_matches and command_plan.get("mode") == "commanded":
            req_skill = command_plan.get("skill_id")
            commanded = next(
                (s for s in usable if not s.get("field_only") and s.get("id") == req_skill),
                None,
            )
            if commanded is None:
                return {
                    "decision": "command_fallback_unexecutable",
                    "log_category": "command_fallback",
                    "skill_id": _choose_ai(),
                    "target_id": None,
                    "obedience_rolled": False,
                    "obedience": obedience,
                }
            req_target = command_plan.get("target_id")
            if isinstance(req_target, str) and req_target:
                preferred_target = req_target if (valid_target_ids is None or req_target in valid_target_ids) else None
            else:
                preferred_target = None

            if species_id == "hero":
                return {
                    "decision": "command_accepted_hero",
                    "log_category": "command_accepted",
                    "skill_id": commanded["id"],
                    "target_id": preferred_target,
                    "obedience_rolled": False,
                    "obedience": 1.0,
                }
            roll = rng.random()
            if roll < obedience:
                return {
                    "decision": "command_accepted",
                    "log_category": "command_accepted",
                    "skill_id": commanded["id"],
                    "target_id": preferred_target,
                    "obedience_rolled": True,
                    "obedience": obedience,
                }
            return {
                "decision": "command_refused",
                "log_category": "command_refused",
                "skill_id": _choose_ai(),
                "target_id": None,
                "obedience_rolled": True,
                "obedience": obedience,
            }

    return {
        "decision": "auto",
        "log_category": "auto",
        "skill_id": _choose_ai(),
        "target_id": None,
        "obedience_rolled": False,
        "obedience": obedience,
    }


# {
#   責務: [build_cases: 全要件を網羅する決定論的なテストケース列を構築します]
#   処理: [1: 主人公・従属度0/1/中間・旧ai.json・対象優先/破棄・実行不能フォールバック・auto・敵ケースを生成する]
#   引数: []
#   戻り値: [cases: プローブ要求用のケース一覧（list[dict]）]
# }
def build_cases() -> list[dict]:
    gen = random.Random(20260716)

    # {
    #   責務: [_situation: 事前乱数列付きの戦況辞書を作る]
    #   処理: [1: 固定乱数生成器から40個の乱数を引いたsituation辞書を返す]
    #   引数: [first_draw: 先頭乱数を固定したい場合の値（float | None）]
    #   戻り値: [result: situation辞書（dict）]
    # }
    def _situation(first_draw: float | None = None) -> dict:
        draws = [round(gen.random(), 6) for _ in range(40)]
        if first_draw is not None:
            draws[0] = first_draw
        return {
            "hp_ratio": round(gen.random(), 3),
            "ally_missing_hp_ratio": round(gen.random(), 3),
            "mp_ratio": round(gen.random(), 3),
            "context_tags": ["boss"],
            "draws": draws,
        }

    legacy_ai = default_ai(profile="support", tactic="careful")
    legacy_ai.pop("command_obedience", None)

    cases = [
        # 1. 主人公: command_obedience=0.0 でも乱数を使わず100%受諾、対象優先
        {
            "actor": {"id": "hero_1", "name": "主人公", "species_id": "hero", "mp": 20, "side": "allies"},
            "ai": default_ai(command_obedience=0.0),
            "skills": SKILLS,
            "command_plan": {"actor_id": "hero_1", "mode": "commanded", "skill_id": "spark", "target_id": "enemy_2"},
            "valid_target_ids": ["enemy_1", "enemy_2"],
            "situation": _situation(first_draw=0.9999),
        },
        # 2. 仲間 obedience=1.0: 常に受諾、無効な target_id は null に整理
        {
            "actor": {"id": "ally_1", "name": "スラりん", "species_id": "slime", "mp": 20, "side": "allies"},
            "ai": default_ai(command_obedience=1.0),
            "skills": SKILLS,
            "command_plan": {"actor_id": "ally_1", "mode": "commanded", "skill_id": "defend", "target_id": "dead_enemy"},
            "valid_target_ids": ["enemy_1"],
            "situation": _situation(first_draw=0.9999),
        },
        # 3. 仲間 obedience=0.0: 常に拒否→AI自律行動、target_id 破棄
        {
            "actor": {"id": "ally_2", "name": "きまぐれ", "species_id": "slime", "mp": 20, "side": "allies"},
            "ai": default_ai(tactic="aggressive", command_obedience=0.0),
            "skills": SKILLS,
            "command_plan": {"actor_id": "ally_2", "mode": "commanded", "skill_id": "defend", "target_id": "enemy_2"},
            "valid_target_ids": ["enemy_1", "enemy_2"],
            "situation": _situation(first_draw=0.0),
        },
        # 4. 旧 ai.json (command_obedience 欠損 -> 既定 0.75): roll=0.74 -> 受諾
        {
            "actor": {"id": "ally_legacy_ok", "name": "旧AI受諾", "species_id": "kokedama", "mp": 20, "side": "allies"},
            "ai": legacy_ai,
            "skills": SKILLS,
            "command_plan": {"actor_id": "ally_legacy_ok", "mode": "commanded", "skill_id": "heal", "target_id": "ally_1"},
            "valid_target_ids": ["ally_1", "ally_2"],
            "situation": _situation(first_draw=0.74),
        },
        # 5. 旧 ai.json (command_obedience 欠損 -> 既定 0.75): roll=0.75 -> 拒否 (roll >= obedience)
        {
            "actor": {"id": "ally_legacy_no", "name": "旧AI拒否", "species_id": "kokedama", "mp": 20, "side": "allies"},
            "ai": legacy_ai,
            "skills": SKILLS,
            "command_plan": {"actor_id": "ally_legacy_no", "mode": "commanded", "skill_id": "heal", "target_id": "ally_1"},
            "valid_target_ids": ["ally_1", "ally_2"],
            "situation": _situation(first_draw=0.75),
        },
        # 6. MP不足フォールバック
        {
            "actor": {"id": "ally_mp", "name": "MP不足", "species_id": "hidaneko", "mp": 2, "side": "allies"},
            "ai": default_ai(command_obedience=1.0),
            "skills": SKILLS,
            "command_plan": {"actor_id": "ally_mp", "mode": "commanded", "skill_id": "spark", "target_id": "enemy_1"},
            "valid_target_ids": ["enemy_1"],
            "situation": _situation(),
        },
        # 7. 未習得フォールバック
        {
            "actor": {"id": "hero_1", "name": "主人公", "species_id": "hero", "mp": 20, "side": "allies"},
            "ai": default_ai(),
            "skills": SKILLS,
            "command_plan": {"actor_id": "hero_1", "mode": "commanded", "skill_id": "unknown_skill", "target_id": None},
            "valid_target_ids": ["enemy_1"],
            "situation": _situation(),
        },
        # 8. 物理封印フォールバック
        {
            "actor": {
                "id": "hero_1",
                "name": "主人公",
                "species_id": "hero",
                "mp": 20,
                "physical_locked": 1,
                "side": "allies",
            },
            "ai": default_ai(),
            "skills": SKILLS,
            "command_plan": {"actor_id": "hero_1", "mode": "commanded", "skill_id": "attack", "target_id": "enemy_1"},
            "valid_target_ids": ["enemy_1"],
            "situation": _situation(),
        },
        # 9. field_only スキル命令フォールバック
        {
            "actor": {"id": "ally_f", "name": "移動技", "species_id": "slime", "mp": 20, "side": "allies"},
            "ai": default_ai(command_obedience=1.0),
            "skills": SKILLS,
            "command_plan": {"actor_id": "ally_f", "mode": "commanded", "skill_id": "field_only_skill", "target_id": None},
            "valid_target_ids": ["enemy_1"],
            "situation": _situation(),
        },
        # 10. mode="auto"
        {
            "actor": {"id": "ally_auto", "name": "おまかせ", "species_id": "slime", "mp": 20, "side": "allies"},
            "ai": default_ai(command_obedience=1.0),
            "skills": SKILLS,
            "command_plan": {"actor_id": "ally_auto", "mode": "auto"},
            "valid_target_ids": ["enemy_1"],
            "situation": _situation(),
        },
        # 11. 敵は命令を受け付けず通常AI
        {
            "actor": {"id": "enemy_1", "name": "敵スライム", "species_id": "slime", "mp": 20, "side": "enemies"},
            "ai": default_ai(command_obedience=1.0),
            "skills": SKILLS,
            "command_plan": {"actor_id": "enemy_1", "mode": "commanded", "skill_id": "defend", "target_id": None},
            "valid_target_ids": ["hero_1"],
            "situation": _situation(),
        },
    ]

    # ランダムな中間従属度ケースを40件追加して多面的に照合
    for index in range(40):
        obedience = round(gen.random(), 3)
        ai = default_ai(
            gen.choice(["normal", "support", "trickster", "maru", "kadoka"]),
            gen.choice(["balanced", "aggressive", "careful", "variety"]),
            command_obedience=obedience,
        )
        cases.append(
            {
                "actor": {
                    "id": f"ally_rand_{index}",
                    "name": f"仲間{index}",
                    "species_id": "slime",
                    "mp": gen.choice([0, 4, 10]),
                    "side": "allies",
                },
                "ai": ai,
                "skills": SKILLS,
                "command_plan": {
                    "actor_id": f"ally_rand_{index}",
                    "mode": "commanded",
                    "skill_id": gen.choice(["attack", "defend", "heal", "spark"]),
                    "target_id": gen.choice(["enemy_1", "enemy_2", None]),
                },
                "valid_target_ids": ["enemy_1", "enemy_2"],
                "situation": _situation(),
            }
        )
    return cases


# {
#   責務: [GdscriptCommandObedienceTest: 実GodotのCommandObedienceContract結果をPython正本と照合するテスト]
#   フィールド: []
# }
class GdscriptCommandObedienceTest(unittest.TestCase):
    # {
    #   責務: [test_godot_command_obedience_matches_python_reference: 全ケースでGodot契約とPython正本が完全一致することを検証します]
    #   処理: [
    #     1: 全ケースのPython参照結果を作成する
    #     2: 実Godotヘッドレスでプローブを実行し、decision・log_category・skill_id・target_id・obedience_rolled・obedienceを1件ずつ照合する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    @unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real Godot command obedience check")
    def test_godot_command_obedience_matches_python_reference(self) -> None:
        cases = build_cases()
        expected = [python_reference_resolve(case) for case in cases]
        with tempfile.TemporaryDirectory(prefix="kadoka-cmd-obedience-") as directory:
            path = Path(directory) / "request.json"
            path.write_text(json.dumps({"cases": cases}), encoding="utf-8")
            process = subprocess.run(
                [
                    GODOT,
                    "--headless",
                    "--path",
                    str(ROOT / "gdscript"),
                    "--script",
                    "res://tests/run_command_obedience_probe.gd",
                    "--",
                    str(path),
                ],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=300,
            )
        self.assertEqual(process.returncode, 0, process.stderr + process.stdout)
        self.assertNotIn("SCRIPT ERROR", process.stderr)
        line = next(item for item in process.stdout.splitlines() if item.startswith(PREFIX))
        results = json.loads(base64.b64decode(line[len(PREFIX) :]))["results"]
        self.assertEqual(len(results), len(expected))
        for index, (observed, reference) in enumerate(zip(results, expected)):
            self.assertTrue(observed.get("ok"), f"case {index}: {observed}")
            self.assertEqual(observed["decision"], reference["decision"], f"case {index}")
            self.assertEqual(observed["log_category"], reference["log_category"], f"case {index}")
            self.assertEqual(observed["skill_id"], reference["skill_id"], f"case {index}")
            self.assertEqual(observed["target_id"], reference["target_id"], f"case {index}")
            self.assertEqual(observed["obedience_rolled"], reference["obedience_rolled"], f"case {index}")
            self.assertAlmostEqual(observed["obedience"], reference["obedience"], places=6, msg=f"case {index}")
            if reference["log_category"] == "command_accepted":
                self.assertIn("命令", observed["log_message"])
                self.assertIn("受諾", observed["log_message"])
            elif reference["log_category"] == "command_refused":
                self.assertIn("命令", observed["log_message"])
                self.assertIn("拒否", observed["log_message"])
                self.assertIn("自律行動", observed["log_message"])
            elif reference["log_category"] == "command_fallback":
                self.assertIn("命令を実行できず", observed["log_message"])
        # すべての主要分岐が実際に通ったことを確認
        decisions = {item["decision"] for item in expected}
        self.assertTrue(
            {
                "command_accepted_hero",
                "command_accepted",
                "command_refused",
                "command_fallback_unexecutable",
                "auto",
            }.issubset(decisions),
            decisions,
        )


if __name__ == "__main__":
    unittest.main()
