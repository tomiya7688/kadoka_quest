"""StateStore.saveがitems.jsonの未知の最上位キー（claimed_events）を消さないことを確認します。"""

# {
#   責務: [test_state_store_items: StateStore.saveのitems.json書込みの引き継ぎを検査します]
#   フィールド: []
# }
from __future__ import annotations

import json
from pathlib import Path
import tempfile
import unittest

from kadoka_quest.data.state import StateStore


# {
#   責務: [StateStoreItemsTests: items.jsonの引き継ぎ・欠落・破損の3場面を検査します]
#   フィールド: [
#     items: 所持品ファイル（Path）
#     store: 状態の保存先（StateStore）
#   ]
# }
class StateStoreItemsTests(unittest.TestCase):
    # {
    #   責務: [setUp: 一時フォルダに保存先を用意します]
    #   処理: [1: 一時フォルダのstate.jsonを指すStateStoreを作ります]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-state-items-")
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.items = root / "items" / "items.json"
        self.store = StateStore(root / "state.json")

    # {
    #   責務: [saved_items: 保存されたitems.jsonを読みます]
    #   処理: [1: items.jsonを辞書として返します]
    #   引数: [self: テストケース]
    #   戻り値: [result: 所持品文書（dict）]
    # }
    def saved_items(self) -> dict:
        return json.loads(self.items.read_text(encoding="utf-8"))

    # {
    #   責務: [test_claimed_events_survive_save: 検証: saveの後もclaimed_eventsが残り、itemsは新しい値になります]
    #   処理: [1: claimed_eventsと未知キーを含むitems.jsonを置き、saveして内容を確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_claimed_events_survive_save(self) -> None:
        self.items.parent.mkdir(parents=True)
        self.items.write_text(
            json.dumps(
                {"schema_version": 1, "items": {"orange": 1}, "claimed_events": {"greenwood/orange_tree": True}, "mod": 5}
            ),
            encoding="utf-8",
        )
        self.store.save({"map_id": "greenwood", "inventory": {"orange": 7}})
        self.assertEqual(
            self.saved_items(),
            {"schema_version": 1, "items": {"orange": 7}, "claimed_events": {"greenwood/orange_tree": True}, "mod": 5},
        )

    # {
    #   責務: [test_missing_items_file_is_written_as_before: 検証: items.jsonが無いときは従来どおりの内容を書きます]
    #   処理: [1: ファイル無しでsaveし、schema_versionとitemsだけであることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_items_file_is_written_as_before(self) -> None:
        self.store.save({"map_id": "greenwood", "inventory": {"orange": 2}})
        self.assertEqual(self.saved_items(), {"schema_version": 1, "items": {"orange": 2}})

    # {
    #   責務: [test_broken_items_file_does_not_stop_save: 検証: 壊れた・JSONでない・オブジェクトでないitems.jsonでも例外で止まらず従来どおり書きます]
    #   処理: [1: 3種類の不正な内容を置いてsaveし、従来どおりの内容で置き換わることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_broken_items_file_does_not_stop_save(self) -> None:
        self.items.parent.mkdir(parents=True)
        for broken in ("{not json", "", "[1, 2]"):
            with self.subTest(broken=broken):
                self.items.write_text(broken, encoding="utf-8")
                self.store.save({"map_id": "greenwood", "inventory": {"orange": 4}})
                self.assertEqual(self.saved_items(), {"schema_version": 1, "items": {"orange": 4}})


if __name__ == "__main__":
    unittest.main()
