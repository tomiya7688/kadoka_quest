"""フィールドの「使う」（果物・まとめたみかん）を実Godotのprobeで検査します（Issue #356）。"""

# {
#   責務: [test_gdscript_field_item_use: フィールドの道具の使用を、実Godotのprobeで回復量・保存の順番・所持品画面の操作まで検査へ接続します]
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


# {
#   責務: [FieldItemUseTests: フィールドの道具の使用を実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real field item use check")
class FieldItemUseTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_gd: 資源をimportしてから指定のGDScriptを実行し、標準出力と終了コードを返します]
    #   処理: [1: import後に専用セーブ領域でスクリプトを実行します]
    #   引数: [
    #     self: テストケース
    #     script: res://からのスクリプトパス（str）
    #   ]
    #   戻り値: [result: 実行結果（CompletedProcess）]
    # }
    def run_gd(self, script):
        godot = str(fixture.GODOT)
        imported = subprocess.run(
            [godot, "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_SAVE_DIR=str(self.legacy),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
        )
        return subprocess.run(
            [godot, "--headless", "--path", str(ROOT / "gdscript"), "--script", script],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
            check=False,
        )

    # {
    #   責務: [test_field_item_use_probe_passes: 果物・まとめたみかん・拒否・失敗時の戻し・所持品画面の操作がすべて期待どおりであることを確認します]
    #   処理: [
    #     1: 仲間2体（m1: 種族slime、m2: 種族kadoka＝りんごの好物）と、りんご1個・まとめたみかん・カゴの所持品を作ります
    #     2: probeを実行し、終了コード0・SCRIPT ERRORなし・結果行の失敗一覧が空であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_field_item_use_probe_passes(self):
        self.seed_record("m1")
        self.seed_record("m2", species_id="kadoka")
        self.seed_state(current_party=["m1", "m2"])
        self.write("items/items.json", {"schema_version": 1, "items": {"apple": 1, "kago": 1}})
        result = self.run_gd("res://tests/run_field_item_use_probe.gd")
        self.assertEqual(result.returncode, 0, result.stdout[-2000:] + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_FIELD_ITEM_USE_RESULT=")]
        self.assertTrue(lines, result.stdout[-2000:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload["failures"], [])
        self.assertTrue(payload["ok"])
        self.assertGreater(payload["checks"], 40)
