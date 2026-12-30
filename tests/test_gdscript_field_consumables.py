"""探索・フィールド用消耗品6種の純粋ロジック・拒否条件・セーブ/ロード整合性を実Godotで確認します。"""

# {
#   責務: [test_gdscript_field_consumables: 実Godotで探索・フィールド用消耗品プローブを実行し、失敗一覧が空であることを検証します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import subprocess
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT


# {
#   責務: [FieldConsumablesGodotTests: 実Godotで探索・フィールド用消耗品のプローブを実行します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real field consumable probes")
class FieldConsumablesGodotTests(unittest.TestCase):
    # {
    #   責務: [test_field_consumables_contract_and_persistence: プローブを実行しok=trueと終了コード0を確認します]
    #   処理: [
    #     1: 実Godotをheadlessで起動してrun_field_consumable_probe.gdを実行します
    #     2: 出力のBase64 JSONを復号して失敗一覧と終了コードを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_field_consumables_contract_and_persistence(self):
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_field_consumable_probe.gd",
                "--",
                str(ROOT),
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_FIELD_CONSUMABLES_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)


if __name__ == "__main__":
    unittest.main()
