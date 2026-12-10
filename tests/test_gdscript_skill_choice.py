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


class ScriptedRng:
    """事前乱数列を順に返し、random.Randomの uniform・choice と同じ式を使うテスト用の乱数源です。"""

    def __init__(self, draws: list[float]) -> None:
        self._draws = draws
        self._cursor = 0

    def random(self) -> float:
        value = self._draws[self._cursor]
        self._cursor += 1
        return value

    def uniform(self, low: float, high: float) -> float:
        return low + (high - low) * self.random()

    def choice(self, sequence):
        return sequence[min(int(self.random() * len(sequence)), len(sequence) - 1)]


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


class GdscriptSkillChoiceTest(unittest.TestCase):
    """実Godotの選択結果を、同じ事前乱数列でのPython参照と一件ずつ照合します。"""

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
