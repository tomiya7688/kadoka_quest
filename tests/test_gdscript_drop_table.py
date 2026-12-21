"""ドロップ表の読込と検証（実データ・不正な行・読めない場合の空の表）を実Godotで確認します。"""

# {
#   責務: [test_gdscript_drop_table: drops.jsonの実データ、不正な行の無視、読めない場合の空の表をprobeで検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT


# {
#   責務: [DropTableGodotTests: 実Godotでドロップ表のprobeを実行します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real drop-table probes")
class DropTableGodotTests(unittest.TestCase):
    # {
    #   責務: [test_drop_table_loads_and_ignores_malformed: probeの失敗一覧が空であることを確認します]
    #   処理: [
    #     1: 検査専用ディレクトリに壊れたJSONを用意してGodotプローブを実行します
    #     2: 出力のJSONを復号して失敗一覧と終了コードを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_drop_table_loads_and_ignores_malformed(self):
        # プレイヤーのGodot保存領域から独立した検査ファイルを用意します。
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-drop-table-")
        self.addCleanup(temporary.cleanup)
        fixture_dir = Path(temporary.name)
        (fixture_dir / "broken_drops.json").write_text("{ broken", encoding="utf-8")
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_drop_table_probe.gd",
                "--",
                str(ROOT),
                str(fixture_dir),
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_DROP_TABLE_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)


if __name__ == "__main__":
    unittest.main()
