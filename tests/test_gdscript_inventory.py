"""Godot版の所持品が、Python版のセーブと同じ形式で読込・入手・消費できることを実Godotで確認します。"""

# {
#   責務: [test_gdscript_inventory: 所持品の往復互換と、不正なファイルを上書きしないことを検査します]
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

from kadoka_quest.data.field_progress import FieldProgressStore
from kadoka_quest.data.savedata import SaveDataManager
from kadoka_quest.data.state import StateStore

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")


# {
#   責務: [GDScriptInventoryTests: Python版のSaveDataManagerで作ったプロファイルを使い、所持品の操作を検査します]
#   フィールド: [
#     root: テスト専用の作業フォルダ（Path）
#     profile: Python版で作ったプロファイル（Path）
#     items: 所持品ファイル（Path）
#   ]
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real inventory probes")
class GDScriptInventoryTests(unittest.TestCase):
    # {
    #   責務: [setUp: 専用の保存先にPython版のプロファイルを作ります]
    #   処理: [1: 一時フォルダを作り、SaveDataManagerでdefaultプロファイルを作成します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        # 実際のセーブを触らないよう、テストごとに一時フォルダを作り、終了時に削除します。
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-gdscript-inventory-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        # Python版の作成関数を使うため、Godot版が読むセーブの形式が本物と一致します。
        self.profile = SaveDataManager(self.root / "saves").create("default")
        self.items = self.profile / "items" / "items.json"

    # {
    #   責務: [run_actions: 実Godotで操作を順に実行して結果を受け取ります]
    #   処理: [1: 要求ファイルを書き、probeを起動して、終了コードと結果行を確認します]
    #   引数: [
    #     self: テストケース
    #     actions: 操作の一覧（list[dict]）
    #     name: セーブ名（str）
    #   ]
    #   戻り値: [result: 操作ごとの結果（list[dict]）]
    # }
    def run_actions(self, *actions: dict, name: str = "default") -> list:
        # 操作は要求ファイル経由で渡し、コマンドラインの引数長や引用の問題を避けます。
        request = self.root / "request.json"
        request.write_text(
            json.dumps({"save_root": str(self.root / "saves"), "name": name, "actions": actions}), encoding="utf-8"
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_inventory_probe.gd",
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
        # 結果は1行のbase64として出力されるため、その行だけを取り出して復号します。
        for line in result.stdout.splitlines():
            if line.startswith("KADOKA_INVENTORY_RESULT="):
                return json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
        self.fail(result.stdout[-1000:] + result.stderr)

    # {
    #   責務: [snapshot: プロファイル内の全ファイルの内容を記録します]
    #   処理: [1: ファイルを再帰的に列挙し、相対パスと内容を対応づけます]
    #   引数: [self: テストケース]
    #   戻り値: [result: 相対パスと内容（dict[str, bytes]）]
    # }
    def snapshot(self) -> dict:
        # 失敗時にファイルが変わっていないことを比べるため、相対パスごとに内容を保存します。
        return {
            path.relative_to(self.profile).as_posix(): path.read_bytes() for path in self.profile.rglob("*") if path.is_file()
        }

    # {
    #   責務: [test_python_profile_round_trips_through_gain_and_consume: 検証: Python版で作った所持品を入手・消費し、Python版が読めます]
    #   処理: [1: 読込・入手・消費の結果と、整数のままの保存、他ファイルと未知キーの保持を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_python_profile_round_trips_through_gain_and_consume(self) -> None:
        # 未知キー"mod"が残ることを確かめるため、既知のキーに加えて1つ追加して書きます。
        self.items.write_text(
            json.dumps({"schema_version": 1, "items": {"orange": 3}, "mod": "残す"}, ensure_ascii=False),
            encoding="utf-8",
        )
        # 所持品の変更でstate.jsonが変わらないことを後で比べるため、先に内容を保存します。
        state = (self.profile / "state.json").read_bytes()
        loaded, gained, added, consumed = self.run_actions(
            {"kind": "load"},
            {"kind": "gain", "item_id": "orange"},
            {"kind": "gain", "item_id": "clear_water", "amount": 2},
            {"kind": "consume", "item_id": "orange", "amount": 4},
        )
        self.assertEqual(loaded["items"], {"orange": 3})
        self.assertEqual((gained["count"], added["count"], consumed["count"]), (4, 2, 0))
        inventory = StateStore(self.profile / "state.json").load()["inventory"]
        self.assertEqual(inventory, {"orange": 0, "clear_water": 2})
        self.assertTrue(all(type(value) is int for value in inventory.values()), inventory)
        stored = json.loads(self.items.read_text(encoding="utf-8"))
        self.assertIs(type(stored["schema_version"]), int)
        self.assertEqual(stored["mod"], "残す")
        self.assertEqual((self.profile / "state.json").read_bytes(), state)
        self.assertEqual(list(self.profile.rglob("*.tmp")), [])

    # {
    #   責務: [test_godot_reads_items_written_by_python: 検証: Python版の入手をGodotが読めます]
    #   処理: [1: FieldProgressStoreで入手してから、Godotで読み込みます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_godot_reads_items_written_by_python(self) -> None:
        # Python版の入手でitems.jsonを作り、Godot版が同じ個数を読めることを確かめます。
        states = StateStore(self.profile / "state.json")
        FieldProgressStore(states).add_item(states.load(), "orange")
        # 読込だけでは何も書き換えないことを確かめるため、読込前の内容を保存します。
        before = self.snapshot()
        self.assertEqual(self.run_actions({"kind": "load"})[0]["items"], {"orange": 4})
        self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_invalid_items_document_is_rejected_without_overwrite: 検証: 壊れた所持品は理由を返して上書きしません]
    #   処理: [1: 不正な内容ごとに読込・入手・消費を実行し、理由とファイル不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_invalid_items_document_is_rejected_without_overwrite(self) -> None:
        # 不正な内容ごとに、期待する理由（error）を対応づけます。
        cases = {
            "broken": ('{"items": ', "invalid_json"),
            "not_object": ("[]", "invalid_json"),
            "schema": ('{"schema_version": 99, "items": {}}', "unsupported_schema"),
            "schema_zero": ('{"schema_version": 0, "items": {}}', "unsupported_schema"),
            "schema_string": ('{"schema_version": "1", "items": {}}', "unsupported_schema"),
            "missing_key": ('{"schema_version": 1}', "invalid_items"),
            "list": ('{"schema_version": 1, "items": []}', "invalid_items"),
            "empty_id": ('{"schema_version": 1, "items": {"": 1}}', "invalid_item_id"),
            "negative": ('{"schema_version": 1, "items": {"orange": -1}}', "invalid_count"),
            "fraction": ('{"schema_version": 1, "items": {"orange": 1.5}}', "invalid_count"),
            "boolean": ('{"schema_version": 1, "items": {"orange": true}}', "invalid_count"),
            "string": ('{"schema_version": 1, "items": {"orange": "3"}}', "invalid_count"),
            "null": ('{"schema_version": 1, "items": {"orange": null}}', "invalid_count"),
            "too_large": ('{"schema_version": 1, "items": {"orange": 1e300}}', "invalid_count"),
        }
        for label, (text, error) in cases.items():
            with self.subTest(case=label):
                # 1件ずつ不正な内容を書き、読込・入手・消費の全てが同じ理由で止まることを確かめます。
                self.items.write_text(text, encoding="utf-8")
                before = self.snapshot()
                results = self.run_actions(
                    {"kind": "load"}, {"kind": "gain", "item_id": "orange"}, {"kind": "consume", "item_id": "orange"}
                )
                for result in results:
                    self.assertEqual((result["ok"], result["error"]), (False, error))
                    self.assertTrue(result["message"])
                self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_invalid_operations_leave_the_file_unchanged: 検証: 不正な数量・不足・上限超過・古いdigestは書き込みません]
    #   処理: [1: 操作ごとの理由を確認し、ファイルが不変であることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_invalid_operations_leave_the_file_unchanged(self) -> None:
        # 書込みの前後でファイルが変わらないことを確かめるため、先に内容を保存します。
        before = self.snapshot()
        # 不正な操作と、その理由（error）の対応です。数量の不正は型ごとに確認します。
        cases = [
            ({"kind": "consume", "item_id": "orange", "amount": 4}, "insufficient"),
            ({"kind": "consume", "item_id": "unknown"}, "insufficient"),
            ({"kind": "gain", "item_id": "", "amount": 1}, "invalid_item_id"),
            ({"kind": "stale_write"}, "changed"),
            ({"kind": "gain", "item_id": "orange", "amount": 9007199254740991}, "count_overflow"),
        ]
        cases += [
            ({"kind": kind, "item_id": "orange", "amount": amount}, "invalid_amount")
            for kind in ("gain", "consume")
            for amount in (0, -1, 1.5, True, "1", None)
        ]
        results = self.run_actions(*[action for action, _ in cases])
        for (action, error), result in zip(cases, results, strict=True):
            with self.subTest(action=action):
                self.assertEqual((result["ok"], result.get("error")), (False, error))
        self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_missing_files_are_reported_and_nothing_is_created: 検証: 所持品・状態・プロファイルの欠落は理由を返し、何も作りません]
    #   処理: [1: 欠落ごとに入手を実行し、理由と未作成を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_files_are_reported_and_nothing_is_created(self) -> None:
        action = {"kind": "gain", "item_id": "orange"}
        # 存在しないセーブ名では、フォルダを作らず not_found を返すことを確かめます。
        self.assertEqual(self.run_actions(action, name="other")[0]["error"], "not_found")
        self.assertFalse((self.root / "saves" / "other").exists())
        # items.jsonだけがない場合は、初期値で作らず missing_items を返すことを確かめます。
        self.items.unlink()
        before = self.snapshot()
        self.assertEqual(self.run_actions(action)[0]["error"], "missing_items")
        self.assertEqual(self.snapshot(), before)
        # state.jsonがない場合は、所持品ファイルも作らないことを確かめます。
        (self.profile / "state.json").unlink()
        self.assertEqual(self.run_actions(action)[0]["error"], "not_found")
        self.assertFalse(self.items.exists())

    # {
    #   責務: [test_invalid_state_document_blocks_inventory_writes: 検証: state.jsonが壊れていると所持品も書き換えません]
    #   処理: [1: 壊れたstate.jsonと未対応schemaで入手を実行し、理由とファイル不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_invalid_state_document_blocks_inventory_writes(self) -> None:
        # 壊れた状態と未対応の形式を順に与え、いずれも所持品に触れないことを確かめます。
        for text, error in (('{"map_id": ', "invalid_json"), ('{"schema_version": 99}', "future_schema")):
            with self.subTest(error=error):
                (self.profile / "state.json").write_text(text, encoding="utf-8")
                before = self.snapshot()
                self.assertEqual(self.run_actions({"kind": "gain", "item_id": "orange"})[0]["error"], error)
                self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_gold_contract_rules_match_the_design: 所持金の検査・正規化・上限・金額の不正を実Godotで検査します]
    #   処理: [1: 契約の検査結果を1回の操作で受け取り、設計どおりの値と識別子になることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_gold_contract_rules_match_the_design(self) -> None:
        result = self.run_actions({"kind": "contract"})[0]
        # 不正な所持金は5種類とも拒否し、識別子は invalid_gold にそろえます。
        self.assertEqual(len(result["errors"]), 5)
        self.assertEqual(set(result["errors"].values()), {"invalid_gold"})
        # キーが無い文書は所持金0で、読んでも文書へ足しません。入力も変えません。
        self.assertFalse(result["plain_has_gold"])
        self.assertEqual(result["plain_gold"], 0)
        self.assertTrue(result["input_unchanged"])
        self.assertTrue(result["gold_is_int"])
        self.assertEqual(result["added"], 30)
        # 金額が1以上の整数でない時は invalid_amount。上限は9999999で、超えた値は減らしません。
        self.assertEqual(result["amount_errors"], ["invalid_amount"] * 4)
        self.assertEqual(result["capped"], 9999999)
        self.assertEqual(result["over_kept"], 10000004)

    # {
    #   責務: [test_gain_rewards_grants_items_and_gold_in_one_save: 道具と所持金を1回の保存で入れ、他のキーと別インスタンスの読み直しを確かめます]
    #   処理: [
    #     1: 取得済み記録と未知キーのあるセーブへ、拒否される道具を含めて戦利品を入れます
    #     2: 別のプロセスで読み直し、所持金と道具が保存されたことを確かめます
    #     3: ファイルで未知キーと取得済み記録が残ることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_gain_rewards_grants_items_and_gold_in_one_save(self) -> None:
        self.items.write_text(
            json.dumps(
                {"schema_version": 1, "items": {"orange": 3}, "mod": "残す", "claimed_events": {"map:ev": True}},
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )
        once, rewards = self.run_actions(
            {"kind": "gain_once", "item_id": "kago", "amount": 1, "claim_key": "map:other"},
            {"kind": "gain_rewards", "gains": [{"item_id": "", "amount": 1}, {"item_id": "apple", "amount": 2}], "gold": 5},
        )
        self.assertTrue(once["ok"])
        self.assertTrue(once["claimed"])
        # 拒否された1件だけが飛ばされ、所持金は実際に増えた額で返ります。
        self.assertEqual(rewards, {"ok": True, "gained": [{"item_id": "apple", "amount": 2}], "gold_gained": 5, "gold": 5})
        # 別のプロセス（別のインスタンス）で読み直しても、同じ所持金と道具になります。
        loaded = self.run_actions({"kind": "load"})[0]
        self.assertEqual(loaded["gold"], 5)
        self.assertEqual(loaded["items"], {"orange": 3, "kago": 1, "apple": 2})
        saved = json.loads(self.items.read_text(encoding="utf-8"))
        self.assertEqual(saved["gold"], 5)
        self.assertEqual(saved["mod"], "残す")
        self.assertEqual(saved["claimed_events"], {"map:ev": True, "map:other": True})

    # {
    #   責務: [test_gain_rewards_without_changes_does_not_write: 増えるものが無い時にファイルを書かないことを確かめます]
    #   処理: [1: 空の戦利品で呼び、結果が成功で0になり、ファイルが変わらないことを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_gain_rewards_without_changes_does_not_write(self) -> None:
        self.items.write_text('{"schema_version": 1, "items": {}}', encoding="utf-8")
        before = self.snapshot()
        result = self.run_actions({"kind": "gain_rewards", "gains": [{"item_id": "", "amount": 1}], "gold": 0})[0]
        self.assertEqual(result, {"ok": True, "gained": [], "gold_gained": 0, "gold": 0})
        self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_gain_rewards_write_failure_adds_nothing: 書込みに失敗した時、道具も所持金も増えないことを確かめます]
    #   処理: [1: 書込みが必ず失敗する所持品で戦利品を入れ、失敗とファイルの不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_gain_rewards_write_failure_adds_nothing(self) -> None:
        self.items.write_text('{"schema_version": 1, "items": {"orange": 3}}', encoding="utf-8")
        before = self.snapshot()
        failed, loaded = self.run_actions(
            {"kind": "gain_rewards_failing", "gains": [{"item_id": "apple", "amount": 2}], "gold": 5},
            {"kind": "load"},
        )
        self.assertFalse(failed["ok"])
        self.assertEqual(failed["error"], "write_failed")
        self.assertEqual(self.snapshot(), before)
        self.assertEqual(loaded["items"], {"orange": 3})
        self.assertEqual(loaded["gold"], 0)

    # {
    #   責務: [test_gain_rewards_caps_gold_and_keeps_over_limit: 所持金の上限での切り捨てと、上限超えの値を減らさないことを確かめます]
    #   処理: [
    #     1: 上限の手前で入手し、上限までしか増えないことを確認します
    #     2: 既に上限を超えた所持金で入手しても減らず、ファイルも書かれないことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_gain_rewards_caps_gold_and_keeps_over_limit(self) -> None:
        self.items.write_text('{"schema_version": 1, "items": {}, "gold": 9999990}', encoding="utf-8")
        capped = self.run_actions({"kind": "gain_rewards", "gains": [], "gold": 100})[0]
        self.assertEqual(capped, {"ok": True, "gained": [], "gold_gained": 9, "gold": 9999999})
        self.items.write_text('{"schema_version": 1, "items": {}, "gold": 10000004}', encoding="utf-8")
        before = self.snapshot()
        over = self.run_actions({"kind": "gain_rewards", "gains": [], "gold": 5})[0]
        self.assertEqual(over, {"ok": True, "gained": [], "gold_gained": 0, "gold": 10000004})
        self.assertEqual(self.snapshot(), before)


if __name__ == "__main__":
    unittest.main()
