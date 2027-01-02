"""Godot版のMP妨害スキル（bad_mouth / わるぐち）を実Godotで検証します。"""

# {
#   責務: [test_gdscript_mp_damage_skill: run_mp_damage_skill_probe.gdを実Godotで実行し結果を検証する]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE")
MARKER = "KADOKA_CONTRACT_RESULT="


# {
#   責務: [GodotMpDamageSkillTests: bad_mouthの実Godotプローブ実行をまとめるテストクラス]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for real mp_damage skill probes")
class GodotMpDamageSkillTests(unittest.TestCase):
    # {
    #   責務: [test_real_godot_mp_damage_skill_probe: run_mp_damage_skill_probe.gdを実行して全検証成功を確認する]
    #   処理: [
    #     1: Godotをheadlessで起動してプローブスクリプトを実行する
    #     2: Base64結果を復号しok=Trueかつfailuresが空であることを確認する
    #   ]
    #   引数: [self: テストケース自身]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_mp_damage_skill_probe(self) -> None:
        proc = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_mp_damage_skill_probe.gd",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            timeout=180,
        )
        lines = [line for line in proc.stdout.splitlines() if line.startswith(MARKER)]
        self.assertTrue(lines, f"No probe result.\nstdout={proc.stdout}\nstderr={proc.stderr}")
        payload = json.loads(base64.b64decode(lines[-1][len(MARKER) :]).decode("utf-8"))
        self.assertTrue(payload.get("ok"), f"Probe failed: {payload}")
        self.assertEqual(payload.get("failures"), [])
        self.assertEqual(proc.returncode, 0, f"stderr={proc.stderr}")
