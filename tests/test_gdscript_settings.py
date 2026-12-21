"""利用者設定（user://settings.json）の既定値・範囲検証・保存と読込・音量反映を実Godotで確認します。"""

# {
#   責務: [test_gdscript_settings: 設定の既定値、範囲外の既定値化、壊れたJSON、保存と読込の往復、音量のdB変換を検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")


# {
#   責務: [GDScriptSettingsTests: 設定モジュールの実Godot検査と、セーブ領域との分離を担当します]
#   フィールド: []
# }
class GDScriptSettingsTests(unittest.TestCase):
    # {
    #   責務: [test_settings_probe_passes_in_real_godot: 実Godotの設定プローブの失敗一覧が空で終了コード0であることを確認します]
    #   処理: [
    #     1: 検査専用ディレクトリを用意してGodotプローブを実行します
    #     2: 出力のJSONを復号して失敗一覧と終了コードを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    @unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for real settings probes")
    def test_settings_probe_passes_in_real_godot(self):
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-settings-")
        self.addCleanup(temporary.cleanup)
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_settings_probe.gd",
                "--",
                temporary.name,
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_SETTINGS_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)

    # {
    #   責務: [test_settings_store_uses_separate_file_not_saves: 設定の保存先がセーブ領域（user://saves）と別であることを確認します]
    #   処理: [
    #     1: 設定の保存先の定数を読みます
    #     2: セーブ領域のパスを含まず、設定専用のファイル名であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_settings_store_uses_separate_file_not_saves(self):
        source = (ROOT / "gdscript" / "data" / "settings_store.gd").read_text(encoding="utf-8")
        self.assertIn('const SETTINGS_PATH := "user://settings.json"', source)
        self.assertNotIn("user://saves", source)


if __name__ == "__main__":
    unittest.main()
