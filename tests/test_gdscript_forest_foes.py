"""森の新しい2種（くさかぶり・つのまめ）の戦い方を、実データで動かす実Godotの検査です。"""

# {
#   責務: [test_gdscript_forest_foes: 2種の特技（しびれ針・ためる）が戦闘で使われることを実Godotで検査します]
#   フィールド: [
#     ROOT: リポジトリのルート（Path）
#     PROBE: 検査用のGDScriptの場所（str）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import tempfile
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
PROBE = "res://tests/run_forest_foes_probe.gd"


# {
#   責務: [ForestFoesBattleTests: 実データの内容フォルダで、くさかぶりとつのまめの戦闘を検査します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real forest foe probes")
class ForestFoesBattleTests(unittest.TestCase):
    # {
    #   責務: [test_real_godot_forest_foe_battles: くさかぶりのしびれ針・つのまめのためるを実データの戦闘で検証します]
    #   処理: [
    #     1: 実データのフォルダを内容として、probeを実行する
    #     2: probeの結果が成功で、終了コードが0であることを確かめる
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_forest_foe_battles(self):
        with tempfile.TemporaryDirectory() as saves:
            completed = subprocess.run(
                [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", PROBE],
                cwd=ROOT,
                env=dict(os.environ, KADOKA_CONTENT_ROOT=str(ROOT), KADOKA_GDSCRIPT_SAVE_ROOT=saves),
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=300,
                check=False,
            )
        self.assertEqual(completed.returncode, 0, completed.stdout[-2000:] + completed.stderr[-2000:])
        self.assertNotIn("SCRIPT ERROR", completed.stderr)
        lines = [line for line in completed.stdout.splitlines() if line.startswith("KADOKA_CONTRACT_RESULT=")]
        self.assertEqual(len(lines), 1, completed.stdout[-2000:])
        result = json.loads(base64.b64decode(lines[0].split("=", 1)[1]))
        self.assertEqual(result, {"ok": True, "failures": []})
