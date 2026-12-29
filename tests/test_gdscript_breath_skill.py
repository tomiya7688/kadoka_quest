"""Godot版のブレス系スキル（fire_breath）を実Godotで検証します。"""

# {
#   責務: [test_gdscript_breath_skill: run_breath_skill_probe.gdを実Godotで実行し結果を検証する]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE")


# {
#   責務: [BreathSkillGodotTests: 実Godotのブレス系スキル挙動を検証するテストケース]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for real breath skill probes")
class BreathSkillGodotTests(unittest.TestCase):
    # {
    #   責務: [test_real_godot_breath_skill_probe: run_breath_skill_probe.gdを実行して全検証成功を確認する]
    #   処理: [
    #     1: headlessモードでprobeを実行する
    #     2: 標準出力のBase64 JSON結果を復号してfailuresが空であることを確認する
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_breath_skill_probe(self) -> None:
        proc = subprocess.run(
            [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", "res://tests/run_breath_skill_probe.gd"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=30,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        marker = "KADOKA_BREATH_SKILL_RESULT="
        line = next((row for row in proc.stdout.splitlines() if marker in row), "")
        self.assertTrue(line, f"Missing marker in output:\n{proc.stdout}\n{proc.stderr}")
        payload = json.loads(base64.b64decode(line.split(marker, 1)[1].strip()).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
