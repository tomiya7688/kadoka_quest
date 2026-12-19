"""果物カタログの読込と検証を実Godotで確認します。"""

# {
#   責務: [test_gdscript_fruit_catalog: fruits.jsonの5種（まとめたみかんを含む）・割合・好み補正と不正文書の拒否をprobeで検査します]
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
#   責務: [FruitCatalogGodotTests: 実Godotでカタログprobeを実行します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real fruit-catalog probes")
class FruitCatalogGodotTests(unittest.TestCase):
    # {
    #   責務: [test_fruit_catalog_loads_and_rejects_malformed: probeの失敗一覧が空であることを確認します]
    #   処理: [1: probeを実行します 2: 出力のJSONを復号して失敗一覧と終了コードを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_fruit_catalog_loads_and_rejects_malformed(self):
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_fruit_catalog_probe.gd",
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
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_FRUIT_CATALOG_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)


if __name__ == "__main__":
    unittest.main()
