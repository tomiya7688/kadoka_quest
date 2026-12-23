"""GDScriptセーブ版移行（版1・版2・版3）を実Godotで検査します。設計書「GDScriptセーブ版移行設計」のテストの節に対応します。"""

# {
#   責務: [test_gdscript_save_migration: 版1・版2の読込と変換、版3の拒否とファイル不変、版1の保存と世代、変換失敗の拒否、復旧を実Godotで検査します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
#     SCRATCH: 一時的な検証の作業フォルダ（Path）
#   ]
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
SCRATCH = Path("E:/program_files/soft/claude/tmp/migrate")
RESULT_PREFIX = "KADOKA_SAVE_MIGRATION_RESULT="
# 設計書のテストの節に対応する確認項目。実行されずに抜けることを防ぎます。
REQUIRED_CHECKS = (
    "blocks_loaded",
    "v1_load_ok",
    "v1_load_migrated_to_2",
    "v1_load_keeps_old_story_complete",
    "v1_read_only_unchanged",
    "v1_save_ok",
    "v1_saved_as_2",
    "v1_generation_keeps_v1",
    "v2_load_ok",
    "v2_read_only_unchanged",
    "v3_load_refused_future",
    "v3_load_future_message",
    "v3_position_refused_future",
    "v3_inventory_refused_future",
    "v3_validate_refused_future",
    "v3_save_refused_future",
    "v3_party_save_refused_future",
    "v3_refusals_unchanged",
    "migrate_deterministic",
    "migrate_input_unchanged",
    "migrate_story_false_from_old_true",
    "migrate_existing_true_kept",
    "migrate_unknown_kept",
    "validate_unsupported_0",
    "restore_ok",
    "restore_reload_is_2",
    "restore_generations_unchanged",
    "restore_future_refused",
    "restore_future_unchanged",
    "badflags_load_migration_failed",
    "badflags_no_quarantine",
    "badflags_restore_refused",
    "badflags_save_refused",
    "badflags_unchanged",
)


# {
#   責務: [GDScriptSaveMigrationTests: 版移行の確認を、専用の保存先で実Godotの1回の実行にまとめて検査します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run the real save migration probe")
class GDScriptSaveMigrationTests(unittest.TestCase):
    # {
    #   責務: [test_versions_and_refusals: 実Godotの確認を1回実行し、全項目の合格と必須項目の存在を確かめます]
    #   処理: [
    #     1: 専用の保存先を作り、要求ファイルを書いてprobeを起動します
    #     2: 終了コードが0で、結果の行があることを確かめます
    #     3: 全項目が合格で、必須の項目が全て実行されたことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_versions_and_refusals(self) -> None:
        SCRATCH.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="kadoka-migrate-", dir=SCRATCH) as temporary:
            root = Path(temporary)
            request = root / "request.json"
            request.write_text(json.dumps({"save_root": str(root / "saves")}), encoding="utf-8")
            result = subprocess.run(
                [
                    str(GODOT),
                    "--headless",
                    "--path",
                    str(ROOT / "gdscript"),
                    "--script",
                    "res://tests/run_save_migration_probe.gd",
                    "--",
                    str(request),
                ],
                cwd=root,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=120,
                check=False,
            )
        self.assertEqual(result.returncode, 0, result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith(RESULT_PREFIX)]
        self.assertEqual(len(lines), 1, result.stdout[-2000:])
        checks = json.loads(base64.b64decode(lines[0][len(RESULT_PREFIX) :]).decode("utf-8"))
        failed = [check["label"] for check in checks if not check["ok"]]
        self.assertEqual(failed, [])
        labels = {check["label"] for check in checks}
        self.assertEqual([label for label in REQUIRED_CHECKS if label not in labels], [])


if __name__ == "__main__":
    unittest.main()
