"""戦闘の果物（味方1体の回復）が好みに応じた量を回復することを実Godotで確認します。"""

# {
#   責務: [test_gdscript_party_item_fruit: 果物の単体回復と拒否をprobeで検査します]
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
#   責務: [PartyItemFruitGodotTests: 実Godotで果物の回復probeを実行します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real party-item fruit probes")
class PartyItemFruitGodotTests(unittest.TestCase):
    # {
    #   責務: [test_fruit_heals_one_ally_by_preference: probeの失敗一覧が空であることを確認します]
    #   処理: [1: probeを実行します 2: 出力のJSONを復号して失敗一覧と終了コードを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_fruit_heals_one_ally_by_preference(self):
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_party_item_fruit_probe.gd",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_PARTY_ITEM_FRUIT_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)


if __name__ == "__main__":
    unittest.main()
