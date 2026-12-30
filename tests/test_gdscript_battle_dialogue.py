"""Godot版の戦闘セリフ条件契約評価器を実Godotプローブで検証します。"""

# {
#   責務: [test_gdscript_battle_dialogue: battle_dialogue_contract.gd の動作を実Godotで確認する]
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
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE", "")


# {
#   責務: [BattleDialogueGodotTests: 実Godotで戦闘セリフ条件契約プローブを実行する]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for real battle-dialogue probes")
class BattleDialogueGodotTests(unittest.TestCase):
    # {
    #   責務: [test_battle_dialogue_probe_passes: run_battle_dialogue_probe.gd が失敗ゼロで終了することを確認する]
    #   処理: [1: Godot headlessでプローブを実行しBase64 JSON結果を検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_battle_dialogue_probe_passes(self) -> None:
        result = subprocess.run(
            [
                GODOT,
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_battle_dialogue_probe.gd",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_BATTLE_DIALOGUE_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)


if __name__ == "__main__":
    unittest.main()
