"""毒・まひ・ねむりの効果と状態だけを付ける特技を、実Godotで検査します。"""

# {
#   責務: [test_gdscript_status_ailments: 状態異常のprobeを通常のpytest検査へ接続します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
PROBE = "res://tests/run_status_ailment_probe.gd"


# {
#   責務: [StatusAilmentTests: 専用の内容フォルダで状態異常の効果と戦闘の進行を検査します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real status ailment probes")
class StatusAilmentTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [test_real_godot_status_ailments: 状態の効果・特技・敵の選び方・画面の進行を実Godotで検証します]
    #   処理: [
    #     1: 一時内容のスライムに状態の特技を覚えさせ、資源をimportします
    #     2: probeを実行し、失敗一覧が空であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_status_ailments(self):
        learnset = self.content / "data" / "species" / "slime" / "skills.json"
        skill_ids = ["attack", "defend", "poison_powder", "paralysis_needle"]
        entries = [{"level": 1, "skill_id": skill_id} for skill_id in skill_ids]
        learnset.write_text(json.dumps({"schema_version": 1, "learnset": entries}), encoding="utf-8")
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
        # 画面を何度も開始するため、共用の30秒ではなく長い上限で実行します。
        completed = subprocess.run(
            [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", PROBE],
            cwd=self.content,
            env=dict(os.environ, KADOKA_CONTENT_ROOT=str(self.content), KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves)),
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
            check=False,
        )
        self.assertEqual(completed.returncode, 0, completed.stdout[-2000:] + completed.stderr)
        self.assertNotIn("SCRIPT ERROR", completed.stderr)
        self.assertNotIn("ERROR:", completed.stderr)
        lines = [line for line in completed.stdout.splitlines() if line.startswith("KADOKA_CONTRACT_RESULT=")]
        self.assertEqual(len(lines), 1, completed.stdout[-2000:])
        result = json.loads(base64.b64decode(lines[0].split("=", 1)[1]))
        self.assertEqual(result, {"ok": True, "failures": []})
