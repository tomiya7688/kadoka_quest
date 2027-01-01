"""マップイベントgive_itemが持ち物を増やし、不正な指定を拒否することを実Godotで確認します。"""

# {
#   責務: [test_gdscript_map_item_event: give_itemの追加・不正拒否をprobeで検査します]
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

from kadoka_quest.data.savedata import SaveDataManager

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")


# {
#   責務: [MapItemEventTests: Python版で作ったプロファイルへ、give_itemの結果を実Godotで反映して検査します]
#   フィールド: [
#     root: テスト専用の作業フォルダ（Path）
#     profile: Python版で作ったプロファイル（Path）
#     items: 所持品ファイル（Path）
#   ]
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real map item event probes")
class MapItemEventTests(unittest.TestCase):
    # {
    #   責務: [setUp: 専用の保存先にPython版のプロファイルを作ります]
    #   処理: [1: 一時フォルダを作り、SaveDataManagerでdefaultプロファイルを作成します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-gdscript-map-item-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.profile = SaveDataManager(self.root / "saves").create("default")
        self.items = self.profile / "items" / "items.json"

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
            json.dumps({"save_root": str(self.root / "saves"), "name": "default", "root": str(ROOT), "actions": actions}),
            encoding="utf-8",
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_map_item_event_probe.gd",
                "--",
                str(request),
            ],
            cwd=self.root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1000:])
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        for line in result.stdout.splitlines():
            if line.startswith("KADOKA_MAP_ITEM_RESULT="):
                return json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
        self.fail(result.stdout[-1000:] + result.stderr)

    # {
    #   責務: [stored_items: 保存された所持品を読みます]
    #   処理: [1: items.jsonのitemsを返します]
    #   引数: [self: テストケース]
    #   戻り値: [result: アイテムIDと個数（dict）]
    # }
    def stored_items(self) -> dict:
        return json.loads(self.items.read_text(encoding="utf-8"))["items"]

    # {
    #   責務: [stored_document: 保存された所持品文書全体を読みます]
    #   処理: [1: items.jsonを辞書として返します]
    #   引数: [self: テストケース]
    #   戻り値: [result: 所持品文書（dict）]
    # }
    def stored_document(self) -> dict:
        return json.loads(self.items.read_text(encoding="utf-8"))

    # {
    #   責務: [test_give_item_adds_quantity: 検証: give_itemでquantity個が保存され、省略時は1個です]
    #   処理: [1: 3個と省略時の1個を加え、保存内容を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_give_item_adds_quantity(self) -> None:
        three, one = self.run_actions(
            {"kind": "give", "spec": {"type": "give_item", "item_id": "apple", "quantity": 3}},
            {"kind": "give", "spec": {"type": "give_item", "item_id": "apple"}},
        )
        self.assertEqual((three["ok"], three["count"]), (True, 3))
        self.assertEqual((one["ok"], one["count"]), (True, 4))
        self.assertEqual(self.stored_items()["apple"], 4)

    # {
    #   責務: [test_invalid_specs_fail_without_change: 検証: 不正なitem_idとquantityは持ち物を変えず理由を返します]
    #   処理: [1: 不明ID・空ID・数量0・負・小数・文字列を渡し、全て失敗かつファイル不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_invalid_specs_fail_without_change(self) -> None:
        before = self.items.read_bytes()
        results = self.run_actions(
            {"kind": "give_raw", "item_id": "no_such_item", "quantity": 1},
            {"kind": "give_raw", "item_id": "", "quantity": 1},
            {"kind": "give_raw", "item_id": "apple", "quantity": 0},
            {"kind": "give_raw", "item_id": "apple", "quantity": -2},
            {"kind": "give_raw", "item_id": "apple", "quantity": 1.5},
            {"kind": "give_raw", "item_id": "apple", "quantity": "2"},
            {"kind": "give", "spec": "not a dict"},
        )
        self.assertEqual([r["ok"] for r in results], [False] * 7, results)
        self.assertEqual(
            [r["error"] for r in results],
            ["invalid_item_id"] * 2 + ["invalid_quantity"] * 4 + ["invalid_event"],
        )
        self.assertTrue(all(r["message"] for r in results))
        self.assertEqual(self.items.read_bytes(), before)

    # {
    #   責務: [test_quantity_upper_bound: 検証: 数量100と巨大値は拒否され、99は成功します]
    #   処理: [1: 100と1e30を渡して持ち物不変を確認し、99を渡して成功を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_quantity_upper_bound(self) -> None:
        before = self.items.read_bytes()
        over, huge = self.run_actions(
            {"kind": "give_raw", "item_id": "apple", "quantity": 100},
            {"kind": "give_raw", "item_id": "apple", "quantity": 1e30},
        )
        self.assertEqual([over["ok"], huge["ok"]], [False, False])
        self.assertEqual([over["error"], huge["error"]], ["invalid_quantity"] * 2)
        self.assertEqual(self.items.read_bytes(), before)
        (ok,) = self.run_actions({"kind": "give_raw", "item_id": "apple", "quantity": 99})
        self.assertEqual((ok["ok"], ok["count"]), (True, 99))
        self.assertEqual(self.stored_items()["apple"], 99)

    # {
    #   責務: [test_once_gives_only_first_time_and_survives_reload: 検証: onceは1回目だけ入手し、2回目と読み直し後は入手しません]
    #   処理: [1: 同じclaim_keyで2回、読み直し後に1回give_itemし、個数と取得済み記録を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_once_gives_only_first_time_and_survives_reload(self) -> None:
        spec = {"type": "give_item", "item_id": "orange", "quantity": 1, "once": True}
        before = self.stored_items().get("orange", 0)
        first, second = self.run_actions(
            {"kind": "give_once", "spec": spec, "claim_key": "greenwood/orange_tree"},
            {"kind": "give_once", "spec": spec, "claim_key": "greenwood/orange_tree"},
        )
        self.assertEqual((first["ok"], first["already_claimed"], first["quantity"]), (True, False, 1))
        self.assertEqual((second["ok"], second["already_claimed"], second["quantity"]), (True, True, 0))
        self.assertEqual(self.stored_items()["orange"], before + 1)
        self.assertEqual(self.stored_document()["claimed_events"], {"greenwood/orange_tree": True})
        # 別のプロセスで読み直しても、取得済みが維持されます。
        (reloaded,) = self.run_actions({"kind": "give_once", "spec": spec, "claim_key": "greenwood/orange_tree"})
        self.assertTrue(reloaded["already_claimed"])
        self.assertEqual(self.stored_items()["orange"], before + 1)
        # 別のイベントは独立して1回入手できます。
        (other,) = self.run_actions({"kind": "give_once", "spec": spec, "claim_key": "greenwood/other_tree"})
        self.assertFalse(other["already_claimed"])
        self.assertEqual(self.stored_items()["orange"], before + 2)

    # {
    #   責務: [test_once_save_failure_gives_nothing: 検証: 保存に失敗したときは入手せず、取得済みにも記録しません]
    #   処理: [1: 保存が必ず失敗する所持品でonceを呼び、ファイル不変を確認します。その後の通常の呼出しは入手できます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_once_save_failure_gives_nothing(self) -> None:
        spec = {"type": "give_item", "item_id": "orange", "quantity": 1, "once": True}
        before = self.items.read_bytes()
        failed, retry = self.run_actions(
            {"kind": "give_once_save_fails", "spec": spec, "claim_key": "greenwood/orange_tree"},
            {"kind": "give_once", "spec": spec, "claim_key": "greenwood/orange_tree"},
        )
        self.assertEqual((failed["ok"], failed["error"]), (False, "write_failed"))
        self.assertTrue(retry["ok"] and not retry["already_claimed"])
        self.assertNotEqual(self.items.read_bytes(), before)
        self.assertEqual(self.stored_document()["claimed_events"], {"greenwood/orange_tree": True})

    # {
    #   責務: [test_once_requires_claim_key_and_bool: 検証: onceの指定が不正、または識別キーがなければ何も変えず失敗します]
    #   処理: [1: キーなし・once文字列・壊れた取得済み記録を渡し、失敗とファイル不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_once_requires_claim_key_and_bool(self) -> None:
        before = self.items.read_bytes()
        no_key, bad_once = self.run_actions(
            {"kind": "give_once", "spec": {"item_id": "orange", "once": True}, "claim_key": ""},
            {"kind": "give_once", "spec": {"item_id": "orange", "once": "yes"}, "claim_key": "greenwood/orange_tree"},
        )
        self.assertEqual((no_key["error"], bad_once["error"]), ("invalid_claim_key", "invalid_once"))
        self.assertEqual(self.items.read_bytes(), before)
        document = json.loads(before.decode("utf-8"))
        document["claimed_events"] = ["greenwood/orange_tree"]
        self.items.write_text(json.dumps(document), encoding="utf-8")
        broken_before = self.items.read_bytes()
        (broken,) = self.run_actions(
            {"kind": "give_once", "spec": {"item_id": "orange", "once": True}, "claim_key": "greenwood/orange_tree"}
        )
        self.assertEqual(broken["error"], "invalid_claimed_events")
        self.assertEqual(self.items.read_bytes(), broken_before)
        # 値が数値の記録は、実行時エラーにならず invalid_claimed_events で止まります。
        document["claimed_events"] = {"greenwood/orange_tree": 1}
        self.items.write_text(json.dumps(document), encoding="utf-8")
        number_before = self.items.read_bytes()
        (number_value,) = self.run_actions(
            {"kind": "give_once", "spec": {"item_id": "orange", "once": True}, "claim_key": "greenwood/orange_tree"}
        )
        self.assertEqual(number_value["error"], "invalid_claimed_events")
        self.assertEqual(self.items.read_bytes(), number_before)


# {
#   責務: [FieldGiveItemTests: 実際のフィールド画面の_handle_eventを通して、木からの一度きりの入手を検査します]
#   フィールド: [
#     root: テスト専用の作業フォルダ（Path）
#     profile: Python版で作ったプロファイル（Path）
#     items: 所持品ファイル（Path）
#   ]
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real field give_item probes")
class FieldGiveItemTests(unittest.TestCase):
    # {
    #   責務: [setUp: 専用の保存先にPython版のプロファイルを作ります]
    #   処理: [1: 一時フォルダを作り、SaveDataManagerでdefaultプロファイルを作成します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-gdscript-field-give-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.profile = SaveDataManager(self.root / "saves").create("default")
        self.items = self.profile / "items" / "items.json"

    # {
    #   責務: [run_actions: 実Godotのフィールド画面で操作を順に実行し、操作ごとの表示文を受け取ります]
    #   処理: [1: 要求ファイルを書き、保存先を環境変数で指定してprobeを起動し、終了コードと結果行を確認します]
    #   引数: [
    #     self: テストケース
    #     actions: 操作の一覧（dict）
    #   ]
    #   戻り値: [result: 操作ごとの表示文（list）]
    # }
    def run_actions(self, *actions: dict) -> list:
        request = self.root / "field-request.json"
        request.write_text(json.dumps({"actions": actions}), encoding="utf-8")
        environment = dict(
            os.environ,
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.root / "saves"),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
            KADOKA_SAVE_DIR=str(self.root / "python-never"),
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_field_give_item_probe.gd",
                "--",
                str(request),
            ],
            cwd=self.root,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1000:])
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        for line in result.stdout.splitlines():
            if line.startswith("KADOKA_FIELD_GIVE_RESULT="):
                return json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
        self.fail(result.stdout[-1000:] + result.stderr)

    # {
    #   責務: [document: 保存された所持品文書全体を読みます]
    #   処理: [1: items.jsonを辞書として返します]
    #   引数: [self: テストケース]
    #   戻り値: [result: 所持品文書（dict）]
    # }
    def document(self) -> dict:
        return json.loads(self.items.read_text(encoding="utf-8"))

    # {
    #   責務: [test_orange_tree_gives_once_through_handle_event: 検証: 木を調べると1回目だけ入手し、2回目は取得済み文を出し、読み直しても入手しません]
    #   処理: [1: greenwoodのorange_treeを2回調べ、別プロセスで1回調べて、表示文・個数・取得済み記録を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_orange_tree_gives_once_through_handle_event(self) -> None:
        before = self.document()["items"].get("orange", 0)
        open_map = {"kind": "open", "map_id": "greenwood"}
        tree = {"kind": "interact", "event_id": "orange_tree"}
        _, first, second = self.run_actions(open_map, tree, tree)
        self.assertEqual(first, "みかんが実っている。 みかんを1個手に入れた。")
        self.assertEqual(second, "みかんが実っている。 もう実は残っていない。")
        self.assertEqual(self.document()["items"]["orange"], before + 1)
        self.assertEqual(self.document()["claimed_events"], {"greenwood/orange_tree": True})
        # 別プロセスで読み直しても、取得済みが維持されます。
        _, reloaded = self.run_actions(open_map, tree)
        self.assertEqual(reloaded, second)
        self.assertEqual(self.document()["items"]["orange"], before + 1)

    # {
    #   責務: [test_orange_grove_gives_three_once_through_handle_event: 検証: 実を複数取れる木は1回目に3個入手し、2回目と読み直し後は入手しません]
    #   処理: [1: greenwoodのorange_groveを2回調べ、別プロセスで1回調べて、表示文・個数・取得済み記録を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_orange_grove_gives_three_once_through_handle_event(self) -> None:
        before = self.document()["items"].get("orange", 0)
        open_map = {"kind": "open", "map_id": "greenwood"}
        grove = {"kind": "interact", "event_id": "orange_grove"}
        _, first, second = self.run_actions(open_map, grove, grove)
        self.assertEqual(first, "みかんがたくさん実っている。 みかんを3個手に入れた。")
        self.assertEqual(second, "みかんがたくさん実っている。 もう実は残っていない。")
        self.assertEqual(self.document()["items"]["orange"], before + 3)
        self.assertEqual(self.document()["claimed_events"], {"greenwood/orange_grove": True})
        # 別プロセスで読み直しても、取得済みが維持され3個は増えません。
        _, reloaded = self.run_actions(open_map, grove)
        self.assertEqual(reloaded, second)
        self.assertEqual(self.document()["items"]["orange"], before + 3)

    # {
    #   責務: [test_treasure_chest_gives_once_through_handle_event: 検証: 宝箱を調べると1回目だけ道具を入手し、2回目と読み直し後は入手しません]
    #   処理: [1: greenwoodのtreasure_chest_greenwoodを2回調べ、別プロセスで1回調べて、表示文・個数・取得済み記録を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_treasure_chest_gives_once_through_handle_event(self) -> None:
        before = self.document()["items"].get("orange", 0)
        open_map = {"kind": "open", "map_id": "greenwood"}
        chest = {"kind": "interact", "event_id": "treasure_chest_greenwood"}
        _, first, second = self.run_actions(open_map, chest, chest)
        self.assertEqual(first, "宝箱がある。 みかんを1個手に入れた。")
        self.assertEqual(second, "宝箱がある。 宝箱は空っぽだ。")
        self.assertEqual(self.document()["items"]["orange"], before + 1)
        self.assertEqual(self.document()["claimed_events"], {"greenwood/treasure_chest_greenwood": True})
        # 別プロセスで読み直しても、取得済みが維持され個数は増えません。
        _, reloaded = self.run_actions(open_map, chest)
        self.assertEqual(reloaded, second)
        self.assertEqual(self.document()["items"]["orange"], before + 1)

    # {
    #   責務: [test_npc_gift_gives_once_through_handle_event: 検証: NPCに話しかけると1回目だけ道具を貰い、2回目と読み直し後は貰えません]
    #   処理: [1: greenwoodのnpc_gift_greenwoodに2回話しかけ、別プロセスで1回話しかけて、表示文・個数・取得済み記録を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_npc_gift_gives_once_through_handle_event(self) -> None:
        before = self.document()["items"].get("orange", 0)
        open_map = {"kind": "open", "map_id": "greenwood"}
        npc = {"kind": "interact", "event_id": "npc_gift_greenwood"}
        _, first, second = self.run_actions(open_map, npc, npc)
        self.assertEqual(first, "そこの旅人さん、みかんをあげよう。 みかんを1個手に入れた。")
        self.assertEqual(second, "そこの旅人さん、みかんをあげよう。 もう渡せるものはないよ。")
        self.assertEqual(self.document()["items"]["orange"], before + 1)
        self.assertEqual(self.document()["claimed_events"], {"greenwood/npc_gift_greenwood": True})
        # 別プロセスで読み直しても、取得済みが維持され個数は増えません。
        _, reloaded = self.run_actions(open_map, npc)
        self.assertEqual(reloaded, second)
        self.assertEqual(self.document()["items"]["orange"], before + 1)

    # {
    #   責務: [test_single_give_item_shows_body_once: 検証: give_item単独のイベントは入手文と取得済み文を1回だけ表示します]
    #   処理: [1: 同じidのgive_item単独イベントを2回処理し、表示文が入手文、次に取得済み文の1回だけであることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_single_give_item_shows_body_once(self) -> None:
        event = {
            "type": "give_item",
            "id": "orange_tree",
            "text": "みかんを1個手に入れた。",
            "item_id": "orange",
            "quantity": 1,
            "once": True,
            "claimed_text": "もう実は残っていない。",
        }
        _, first, second = self.run_actions(
            {"kind": "open", "map_id": "greenwood"},
            {"kind": "raw_event", "event": event},
            {"kind": "raw_event", "event": event},
        )
        self.assertEqual(first, "みかんを1個手に入れた。")
        self.assertEqual(second, "もう実は残っていない。")

    # {
    #   責務: [test_missing_ids_give_nothing_and_show_reason: 検証: イベントIDまたはマップIDが取れない場合は入手せず理由を出します]
    #   処理: [1: idのないイベントと、マップidを消した状態でのorange_treeを調べ、表示文とファイル不変を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_ids_give_nothing_and_show_reason(self) -> None:
        before = self.items.read_bytes()
        event = {
            "type": "message",
            "text": "実がある。",
            "then": {"type": "give_item", "item_id": "orange", "quantity": 1, "once": True},
        }
        _, no_event_id, _, no_map_id = self.run_actions(
            {"kind": "open", "map_id": "greenwood"},
            {"kind": "raw_event", "event": event},
            {"kind": "clear_map_id"},
            {"kind": "interact", "event_id": "orange_tree"},
        )
        self.assertIn("持ち物に加えられません", no_event_id)
        self.assertIn("持ち物に加えられません", no_map_id)
        self.assertEqual(self.items.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
