"""BattleInference.choose と GDScript の SkillChoiceContract が、同じ事前乱数列で同じ行動を選ぶことを実Godotで照合します。"""

# {
#   責務: [test_gdscript_skill_choice: 事前乱数列を共有し、Python採点とGodot採点の選択結果を照合します]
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
import tempfile
import unittest

from kadoka_quest.core.ai import default_ai
from kadoka_quest.core.battle_inference import BattleInference

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
PREFIX = "KADOKA_SKILL_CHOICE_RESULT="
SKILLS = [
    {"id": "attack", "kind": "physical", "mp_cost": 0},
    {"id": "defend", "kind": "defend", "mp_cost": 0},
    {"id": "heal", "kind": "heal", "mp_cost": 4},
    {"id": "piora", "kind": "buff", "mp_cost": 5},
    {"id": "focus", "kind": "buff", "mp_cost": 2},
    {"id": "evade", "kind": "evade", "mp_cost": 0},
    {"id": "drain", "kind": "drain_mp", "mp_cost": 0},
    {"id": "spark", "kind": "magic", "mp_cost": 3},
    {"id": "rand", "kind": "random", "mp_cost": 0},
    {"id": "field", "kind": "buff", "mp_cost": 0, "field_only": True},
]


# {
#   責務: [ScriptedRng: 事前乱数列を順に返すテスト用の乱数源を表します]
#   フィールド: [
#     _draws: 事前に引いた乱数列（list[float]）
#     _cursor: 次に返す位置（int）
#   ]
# }
class ScriptedRng:
    """事前乱数列を順に返し、random.Randomの uniform・choice と同じ式を使うテスト用の乱数源です。"""

    # {
    #   責務: [__init__: 乱数列と取り出し位置を初期化します]
    #   処理: [1: 乱数列を保持し、位置を先頭にします]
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
    #   処理: [1: 位置の値を返して位置を進めます]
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
    #   処理: [1: 乱数値に列の長さを掛けて位置を求め、その要素を返します]
    #   引数: [
    #     self: 処理対象インスタンス
    #     sequence: 候補の列（Sequence）
    #   ]
    #   戻り値: [value: 選ばれた要素（Any）]
    # }
    def choice(self, sequence):
        return sequence[min(int(self.random() * len(sequence)), len(sequence) - 1)]


# {
#   責務: [make_cases: 採点の全分岐を通す決定的なケース群を作ります]
#   処理: [1: 乱数生成器でAI・候補・戦況・事前乱数列を作ります]
#   引数: [
#     seed: 乱数の種（int）
#     count: 作るケース数（int）
#   ]
#   戻り値: [cases: ケースの一覧（list[dict]）]
# }
def make_cases(seed: int, count: int) -> list[dict]:
    """採点の全分岐（プロファイル・戦術・文脈・MP不足）を通す決定的なケース群を作ります。"""
    generator = random.Random(seed)
    profiles = ["normal", "support", "trickster", "dice", "maru", "kadoka"]
    tactics = ["balanced", "aggressive", "careful", "variety"]
    cases = []
    for _ in range(count):
        ai = default_ai(generator.choice(profiles), generator.choice(tactics))
        ai["action_preferences"] = {"focus": round(generator.uniform(-0.3, 0.3), 3)}
        ai["context_preferences"] = {"boss": {"piora": round(generator.uniform(-0.8, 0.8), 3), "drain": 0.9}}
        skills = [skill for skill in SKILLS if generator.random() < 0.8] or [SKILLS[0]]
        situation = {
            "hp_ratio": round(generator.random(), 3),
            "ally_missing_hp_ratio": round(generator.random(), 3),
            "mp_ratio": round(generator.random(), 3),
            "context_tags": generator.sample(["boss", "low_hp"], generator.randint(0, 2)),
        }
        draws = [round(generator.random(), 6) for _ in range(40)]
        cases.append({"ai": ai, "skills": skills, "situation": situation, "draws": draws})
    return cases


# {
#   責務: [GdscriptSkillChoiceTest: 実Godotの選択結果を事前乱数列のPython参照と照合するテストです]
#   フィールド: []
# }
class GdscriptSkillChoiceTest(unittest.TestCase):
    """実Godotの選択結果を、同じ事前乱数列でのPython参照と一件ずつ照合します。"""

    # {
    #   責務: [test_godot_choice_matches_python_reference: 300ケースの選択を実GodotとPython参照で一件ずつ照合します]
    #   処理: [
    #     1: 同じ事前乱数列でPython参照の選択を求めます
    #     2: 実Godotの探査結果と照合し、選択の多様性を確認します
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_godot_choice_matches_python_reference(self) -> None:
        if not GODOT:
            self.fail("UNVERIFIED: set KADOKA_GODOT_EXECUTABLE to run the Godot skill choice check")
        cases = make_cases(seed=20260701, count=300)
        expected = []
        for case in cases:
            rng = ScriptedRng(case["draws"])
            chosen = BattleInference().choose(
                case["ai"],
                case["skills"],
                case["situation"]["hp_ratio"],
                case["situation"]["ally_missing_hp_ratio"],
                case["situation"]["mp_ratio"],
                rng,
                case["situation"]["context_tags"],
            )
            expected.append(chosen["id"] if chosen else None)
        request = {
            "cases": [
                {"ai": c["ai"], "skills": c["skills"], "situation": {**c["situation"], "draws": c["draws"]}} for c in cases
            ]
        }
        with tempfile.TemporaryDirectory(prefix="kadoka-skill-choice-") as directory:
            path = Path(directory) / "request.json"
            path.write_text(json.dumps(request), encoding="utf-8")
            process = subprocess.run(
                [
                    GODOT,
                    "--headless",
                    "--path",
                    str(ROOT / "gdscript"),
                    "--script",
                    "res://tests/run_skill_choice_probe.gd",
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
            self.assertTrue(observed["ok"], f"case {index}: {observed}")
            self.assertEqual(observed["skill_id"], reference, f"case {index}")
        # 全候補が同じ結果になる退化を避け、buff・物理など複数の選択が実際に起きることを確認します。
        self.assertGreaterEqual(len(set(expected)), 5)


if __name__ == "__main__":
    unittest.main()
