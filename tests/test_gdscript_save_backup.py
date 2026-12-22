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
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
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
            # Windowsの既定権限ではシンボリックリンクを作れないため、権限の要らないジャンクションで同じリンク先を作ります。
            try:
                subprocess.run(
                    ["cmd", "/c", "mklink", "/J", str(self.profile / "backups"), str(outside)],
                    check=True,
                    capture_output=True,
                )
            except (OSError, subprocess.CalledProcessError):
                self.skipTest(f"Directory links unavailable: {error}")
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

    # {
    #   責務: [test_restore_writes_latest_generation_and_keeps_broken_and_generations: 壊れた本体を直前の世代で復旧し、.brokenと世代のバイト列を変えないことを検査します]
    #   処理: [
    #     1: 3回保存後に本体を壊し、読込と復旧を同じprobeで行います
    #     2: 直前の世代の値が本体になり、digestが書いたファイルと一致し、.brokenと世代が変わらないことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_restore_writes_latest_generation_and_keeps_broken_and_generations(self) -> None:
        self.run_actions(*self.saves(1, 2, 3))
        (self.profile / "state.json").write_text("{broken", encoding="utf-8")
        generations_before = {path.name: path.read_bytes() for path in (self.profile / "backups").iterdir()}
        results = self.run_actions({"kind": "load"}, {"kind": "restore", "expected": self.generation_digest(1)})
        self.assertEqual(results[0]["error"], "corrupt")
        self.assertIsInstance(results[0]["candidate"]["replaced_at"], int)
        self.assertTrue(results[1]["ok"], results[1])
        self.assertEqual(results[1]["generation"], 1)
        state_bytes = (self.profile / "state.json").read_bytes()
        self.assertEqual(json.loads(state_bytes.decode("utf-8"))["marker"], 2)
        self.assertEqual(results[1]["digest"], hashlib.sha256(state_bytes).hexdigest())
        self.assertEqual((self.profile / "state.json.broken").read_text(encoding="utf-8"), "{broken")
        self.assertEqual({path.name: path.read_bytes() for path in (self.profile / "backups").iterdir()}, generations_before)

    # {
    #   責務: [test_restored_profile_accepts_save_in_same_and_new_instance: 復旧後は同じインスタンスでも新しいインスタンスでも保存できることを検査します]
    #   処理: [
    #     1: 同じprobeで復旧し、続けて保存と読込を行います
    #     2: 別のprobeで読込と保存を行い、復旧後の値の上に保存できることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_restored_profile_accepts_save_in_same_and_new_instance(self) -> None:
        self.run_actions(*self.saves(1, 2, 3))
        (self.profile / "state.json").write_text("{broken", encoding="utf-8")
        results = self.run_actions(
            {"kind": "load"}, {"kind": "restore", "expected": self.generation_digest(1)}, *self.saves(9), {"kind": "load"}
        )
        self.assertTrue(results[1]["ok"], results[1])
        self.assertTrue(results[2]["ok"], results[2])
        self.assertEqual(results[3]["value"]["marker"], 9)
        reopened = self.run_actions({"kind": "load"}, *self.saves(10), {"kind": "load"})
        self.assertTrue(reopened[0]["ok"], reopened[0])
        self.assertEqual(reopened[0]["value"]["marker"], 9)
        self.assertTrue(reopened[1]["ok"], reopened[1])
        self.assertEqual(reopened[2]["value"]["marker"], 10)

    # {
    #   責務: [test_restore_uses_second_generation_when_newest_is_also_corrupt: 最新の世代も壊れていれば二番目の世代で復旧することを検査します]
    #   処理: [1: 本体と最新世代を壊し、読込と復旧を行って、二番目の世代の値になることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_restore_uses_second_generation_when_newest_is_also_corrupt(self) -> None:
        self.run_actions(*self.saves(1, 2, 3))
        (self.profile / "state.json").write_text("{broken", encoding="utf-8")
        (self.profile / "backups" / "state.1.json").write_text("{broken", encoding="utf-8")
        results = self.run_actions({"kind": "load"}, {"kind": "restore", "expected": self.generation_digest(2)})
        self.assertEqual(results[0]["candidate"]["generation"], 2)
        self.assertTrue(results[1]["ok"], results[1])
        self.assertEqual(results[1]["generation"], 2)
        self.assertEqual(json.loads((self.profile / "state.json").read_text(encoding="utf-8"))["marker"], 1)

    # {
    #   責務: [test_restore_refuses_healthy_profile_without_changing_files: 正常なセーブへの復旧を拒否し、ファイルを変えないことを検査します]
    #   処理: [1: 一件保存したセーブへ復旧を要求し、not_corruptと本体のバイト列の不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_restore_refuses_healthy_profile_without_changing_files(self) -> None:
        self.run_actions(*self.saves(1))
        before = (self.profile / "state.json").read_bytes()
        result = self.run_actions({"kind": "restore"})[0]
        self.assertFalse(result["ok"])
        self.assertEqual(result["error"], "not_corrupt")
        self.assertEqual((self.profile / "state.json").read_bytes(), before)
        self.assertFalse((self.profile / "state.json.broken").exists())

    # {
    #   責務: [test_restore_without_generation_writes_nothing: 候補の無い破損では本体を作らず、退避ファイルを残すことを検査します]
    #   処理: [1: 世代の無い破損本体へ復旧を要求し、no_generationとstate.jsonが作られないことを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_restore_without_generation_writes_nothing(self) -> None:
        self.profile.mkdir(parents=True)
        (self.profile / "state.json").write_text("{broken", encoding="utf-8")
        result = self.run_actions({"kind": "restore"})[0]
        self.assertFalse(result["ok"])
        self.assertEqual(result["error"], "no_generation")
        self.assertFalse((self.profile / "state.json").exists())
        self.assertEqual((self.profile / "state.json.broken").read_text(encoding="utf-8"), "{broken")

    # {
    #   責務: [test_replaced_at_is_the_overwriting_save_time: 世代の置換時刻が、中身を保存した時刻ではなく上書きした保存の時刻であることを検査します]
    #   処理: [
    #     1: 1回目の保存後に本体の更新時刻を過去へ変え、2回目の保存の直前の時刻を控えます
    #     2: 2回目の保存後に本体を壊して読込み、候補の置換時刻が控えた時刻の2秒前以降で、候補の中身が1回目の値であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_replaced_at_is_the_overwriting_save_time(self) -> None:
        self.run_actions(*self.saves(1))
        old = time.mktime((2026, 1, 2, 3, 4, 5, 0, 0, -1))
        os.utime(self.profile / "state.json", (old, old))
        before_second_save = time.time()
        self.run_actions(*self.saves(2))
        (self.profile / "state.json").write_text("{broken", encoding="utf-8")
        result = self.run_actions({"kind": "load"})[0]
        candidate = result["candidate"]
        self.assertEqual(candidate["value"]["marker"], 1)
        self.assertGreaterEqual(candidate["replaced_at"], int(before_second_save) - 2)
        self.assertGreater(candidate["replaced_at"], int(old))

    # Windowsの共有違反だけで起きる退避失敗のため、Windows以外では検査そのものを定義しません。
    if os.name == "nt":
        # {
        #   責務: [test_quarantine_failure_keeps_files_and_restore_retries_after_close: Windowsで本体を退避できない時に上書きせず、閉じた後の復旧が成功することを検査します]
        #   処理: [
        #     1: 本体を開いたままの状態で読込と復旧を行い、退避先が空、quarantine_failed、保存先の全ファイルの不変を確認します
        #     2: 本体を閉じてから復旧を行い、成功することを確認します
        #   ]
        #   引数: [self: テストケース]
        #   戻り値: [result: なし（None）]
        # }
        def test_quarantine_failure_keeps_files_and_restore_retries_after_close(self) -> None:
            self.run_actions(*self.saves(1, 2, 3))
            state = self.profile / "state.json"
            state.write_text("{broken", encoding="utf-8")
            before = self.profile_bytes()
            with state.open("rb"):
                results = self.run_actions({"kind": "load"}, {"kind": "restore", "expected": self.generation_digest(1)})
            self.assertEqual(results[0]["error"], "corrupt")
            self.assertEqual(results[0]["broken_path"], "")
            self.assertEqual(results[1]["error"], "quarantine_failed")
            self.assertEqual(self.profile_bytes(), before)
            restored = self.run_actions({"kind": "restore", "expected": self.generation_digest(1)})[0]
            self.assertTrue(restored["ok"], restored)

    # {
    #   責務: [generation_digest: 指定した番号の世代ファイルの、確認画面と同じdigestを返します]
    #   処理: [1: 世代ファイルのバイト列のsha256を16進文字列で返します。GodotのDocuments.read_objectのdigestと同じ値です]
    #   引数: [
    #     self: テストケース
    #     index: 世代番号。1が最新（int）
    #   ]
    #   戻り値: [result: 世代ファイルのsha256（str）]
    # }
    def generation_digest(self, index: int) -> str:
        return hashlib.sha256((self.profile / "backups" / f"state.{index}.json").read_bytes()).hexdigest()

    # {
    #   責務: [check_candidate_changed_then_reselect: 確認後に直前の世代が変わった時は書き戻さず、選び直すと残った世代で復旧できることを検査します]
    #   処理: [
    #     1: 3回保存後に本体を壊して確認用の候補を読み、直前の世代を壊すか消します
    #     2: 確認した候補のdigestで復旧すると、candidate_changedになり保存先の全ファイルが変わらないことを確認します
    #     3: 残っている世代のdigestで選び直すと、世代2で復旧できることを確認します
    #   ]
    #   引数: [
    #     self: テストケース
    #     delete: Trueなら直前の世代を消し、Falseなら壊します（bool）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def check_candidate_changed_then_reselect(self, delete: bool) -> None:
        self.run_actions(*self.saves(1, 2, 3))
        (self.profile / "state.json").write_text("{broken", encoding="utf-8")
        confirmed = self.generation_digest(1)
        self.run_actions({"kind": "load"})
        generation_one = self.profile / "backups" / "state.1.json"
        if delete:
            generation_one.unlink()
        else:
            generation_one.write_text("{broken", encoding="utf-8")
        before = self.profile_bytes()
        changed = self.run_actions({"kind": "restore", "expected": confirmed})[0]
        self.assertFalse(changed["ok"])
        self.assertEqual(changed["error"], "candidate_changed")
        self.assertFalse((self.profile / "state.json").exists())
        self.assertEqual(self.profile_bytes(), before)
        reselected = self.run_actions({"kind": "restore", "expected": self.generation_digest(2)})[0]
        self.assertTrue(reselected["ok"], reselected)
        self.assertEqual(reselected["generation"], 2)
        self.assertEqual(json.loads((self.profile / "state.json").read_text(encoding="utf-8"))["marker"], 1)

    # {
    #   責務: [test_candidate_changed_when_generation_is_corrupted_then_reselect: 確認後に直前の世代が壊れていた時の拒否と選び直しを検査します]
    #   処理: [1: 直前の世代を壊してから復旧し、candidate_changedと、選び直しの成功を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_candidate_changed_when_generation_is_corrupted_then_reselect(self) -> None:
        self.check_candidate_changed_then_reselect(delete=False)

    # {
    #   責務: [test_candidate_changed_when_generation_is_deleted_then_reselect: 確認後に直前の世代が消えていた時の拒否と選び直しを検査します]
    #   処理: [1: 直前の世代を消してから復旧し、candidate_changedと、選び直しの成功を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_candidate_changed_when_generation_is_deleted_then_reselect(self) -> None:
        self.check_candidate_changed_then_reselect(delete=True)

    # {
    #   責務: [profile_bytes: 保存先のセーブ配下の全ファイルを、相対パスとバイト列の対応として返します]
    #   処理: [1: セーブのフォルダ以下の通常ファイルを列挙し、相対パスをキーにして内容を読みます]
    #   引数: [self: テストケース]
    #   戻り値: [result: 相対パスとバイト列の対応（dict[str, bytes]）]
    # }
    def profile_bytes(self) -> dict[str, bytes]:
        return {
            path.relative_to(self.profile).as_posix(): path.read_bytes() for path in self.profile.rglob("*") if path.is_file()
        }


if __name__ == "__main__":
    unittest.main()
