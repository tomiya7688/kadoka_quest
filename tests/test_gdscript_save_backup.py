"""セーブ世代バックアップ（Issue #339 第1スライス）を実Godotで確認します。"""

# {
#   責務: [test_gdscript_save_backup: 世代の上限・古い世代の削除・壊れた本体の退避と候補・未知キーの許容を検査します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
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


# {
#   責務: [GDScriptSaveBackupTests: 専用の保存先で、世代バックアップの保存・読込を実Godotで検査します]
#   フィールド: [
#     root: テスト専用の作業フォルダ（Path）
#     profile: セーブのフォルダ（Path）
#   ]
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real save backup probes")
class GDScriptSaveBackupTests(unittest.TestCase):
    # {
    #   責務: [setUp: 専用の保存先を作ります]
    #   処理: [1: 一時フォルダを作り、セーブのフォルダの場所を決めます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-gdscript-backup-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.profile = self.root / "saves" / "default"

    # {
    #   責務: [run_actions: 実Godotで操作を順に実行して結果を受け取ります]
    #   処理: [1: 要求ファイルを書き、probeを起動して、終了コードと結果行を確認します]
    #   引数: [
    #     self: テストケース
    #     actions: 操作の一覧（dict）
    #   ]
    #   戻り値: [result: 操作ごとの結果（list）]
    # }
    def run_actions(self, *actions: dict) -> list:
        request = self.root / "request.json"
        request.write_text(
            json.dumps({"save_root": str(self.root / "saves"), "name": "default", "actions": actions}), encoding="utf-8"
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_save_backup_probe.gd",
                "--",
                str(request),
            ],
            cwd=self.root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=30,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1000:])
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        for line in result.stdout.splitlines():
            if line.startswith("KADOKA_SAVE_BACKUP_RESULT="):
                return json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
        self.fail(result.stdout[-1000:] + result.stderr)

    # {
    #   責務: [saves: 指定した番号のセーブを順に保存する操作の一覧を作ります]
    #   処理: [1: 番号ごとにmarkerつきのstateを持つ保存操作を返します]
    #   引数: [
    #     self: テストケース
    #     numbers: marker番号（int）
    #   ]
    #   戻り値: [result: 保存操作の一覧（list）]
    # }
    def saves(self, *numbers: int) -> list:
        return [{"kind": "save", "value": {"schema_version": 1, "marker": number}} for number in numbers]

    # {
    #   責務: [test_generations_are_capped_at_two_and_oldest_is_deleted: 世代が2つまでで、古い世代から消えることを検査します]
    #   処理: [1: 4回保存し、backupsに直前2回分だけが残り、一覧にも混ざらないことを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_generations_are_capped_at_two_and_oldest_is_deleted(self) -> None:
        results = self.run_actions(*self.saves(1, 2, 3, 4), {"kind": "names"})
        self.assertTrue(all(item["ok"] for item in results))
        backups = sorted(path.name for path in (self.profile / "backups").iterdir())
        self.assertEqual(backups, ["state.1.json", "state.2.json"])
        newest = json.loads((self.profile / "backups" / "state.1.json").read_text(encoding="utf-8"))
        older = json.loads((self.profile / "backups" / "state.2.json").read_text(encoding="utf-8"))
        self.assertEqual((newest["marker"], older["marker"]), (3, 2))
        self.assertEqual(json.loads((self.profile / "state.json").read_text(encoding="utf-8"))["marker"], 4)
        self.assertEqual(results[-1]["names"], ["default"])

    # {
    #   責務: [test_corrupt_main_is_quarantined_and_latest_generation_is_candidate: 本体破損時の退避と候補を検査します]
    #   処理: [1: 3回保存後に本体を壊して読み、.brokenが残り最新世代が候補になることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_corrupt_main_is_quarantined_and_latest_generation_is_candidate(self) -> None:
        self.run_actions(*self.saves(1, 2, 3))
        (self.profile / "state.json").write_text("{broken", encoding="utf-8")
        result = self.run_actions({"kind": "load"})[0]
        self.assertFalse(result["ok"])
        self.assertEqual(result["error"], "corrupt")
        self.assertEqual(result["candidate"]["value"]["marker"], 2)
        self.assertEqual((self.profile / "state.json.broken").read_text(encoding="utf-8"), "{broken")
        self.assertFalse((self.profile / "state.json").exists())

    # {
    #   責務: [test_corrupt_load_blocks_save_and_keeps_generations_and_broken: 破損後の読込で保存が拒否され、世代と.brokenが変わらないことを検査します]
    #   処理: [
    #     1: 3回保存後に本体を壊し、同じprobeで読込と保存を行います
    #     2: 保存がcorrupt_load_pendingで拒否され、state.jsonが無いまま、世代と.brokenのバイト列が変わらないことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_corrupt_load_blocks_save_and_keeps_generations_and_broken(self) -> None:
        self.run_actions(*self.saves(1, 2, 3))
        (self.profile / "state.json").write_text("{broken", encoding="utf-8")
        generations_before = {path.name: path.read_bytes() for path in (self.profile / "backups").iterdir()}
        results = self.run_actions({"kind": "load"}, *self.saves(9))
        self.assertEqual(results[0]["error"], "corrupt")
        self.assertFalse(results[1]["ok"])
        self.assertEqual(results[1]["error"], "corrupt_load_pending")
        self.assertFalse((self.profile / "state.json").exists())
        self.assertEqual((self.profile / "state.json.broken").read_text(encoding="utf-8"), "{broken")
        restarted = self.run_actions(*self.saves(10), {"kind": "load"}, {"kind": "names"})
        self.assertEqual(restarted[0]["error"], "corrupt_load_pending")
        self.assertEqual(restarted[1]["error"], "corrupt")
        self.assertEqual(restarted[1]["candidate"]["value"]["marker"], 2)
        self.assertEqual(restarted[2]["names"], ["default"])
        self.assertFalse((self.profile / "state.json").exists())
        generations_after = {path.name: path.read_bytes() for path in (self.profile / "backups").iterdir()}
        self.assertEqual(generations_after, generations_before)

    # {
    #   責務: [test_invalid_state_without_generation_fails_without_candidate: 版キー欠落で世代が無い時の失敗を検査します]
    #   処理: [1: schema_versionの無い本体を読み、候補なしの失敗と.broken退避を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_invalid_state_without_generation_fails_without_candidate(self) -> None:
        self.profile.mkdir(parents=True)
        (self.profile / "state.json").write_text('{"marker": 1}', encoding="utf-8")
        result = self.run_actions({"kind": "load"})[0]
        self.assertFalse(result["ok"])
        self.assertNotIn("candidate", result)
        self.assertTrue((self.profile / "state.json.broken").exists())

    # {
    #   責務: [test_linked_backup_folder_cannot_change_external_generations: リンクされたバックアップ先への保存を拒否することを検証します]
    #   処理: [1: プロファイルのbackupsを外部の専用フォルダへリンクし、保存拒否と両世代の不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_linked_backup_folder_cannot_change_external_generations(self) -> None:
        self.run_actions(*self.saves(1))
        outside = self.root / "outside"
        outside.mkdir()
        for index in (1, 2):
            (outside / f"state.{index}.json").write_bytes(str(index).encode())
        try:
            (self.profile / "backups").symlink_to(outside, target_is_directory=True)
        except OSError as error:
            self.skipTest(f"Directory symlinks unavailable: {error}")
        before = {file.name: file.read_bytes() for file in outside.iterdir()}
        state = (self.profile / "state.json").read_bytes()
        result = self.run_actions(*self.saves(2))[0]
        self.assertEqual(result["error"], "linked_profile")
        self.assertEqual({file.name: file.read_bytes() for file in outside.iterdir()}, before)
        self.assertEqual((self.profile / "state.json").read_bytes(), state)

    # {
    #   責務: [test_unknown_keys_do_not_make_state_corrupt: 未知のキーだけでは破損にしないことを検査します]
    #   処理: [1: 未知キーつきの本体を読み、成功して退避が起きないことを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_unknown_keys_do_not_make_state_corrupt(self) -> None:
        self.profile.mkdir(parents=True)
        (self.profile / "state.json").write_text('{"schema_version": 1, "mod_extra": {"x": 1}}', encoding="utf-8")
        result = self.run_actions({"kind": "load"})[0]
        self.assertTrue(result["ok"])
        self.assertEqual(result["value"]["mod_extra"], {"x": 1})
        self.assertFalse((self.profile / "state.json.broken").exists())


if __name__ == "__main__":
    unittest.main()
