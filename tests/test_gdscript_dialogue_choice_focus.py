"""会話の選択肢が出ている間、方向入力で探索位置が動かない条件をソースで確認します。"""

# {
#   責務: [test_gdscript_dialogue_choice_focus: 選択肢の操作中は探索の移動処理を止める条件と、判定関数の存在を検査します]
#   フィールド: []
# }
from __future__ import annotations

import unittest

import test_gdscript_roster as fixture


# {
#   責務: [DialogueChoiceFocusTests: 選択肢フォーカス中の移動抑止を、実行経路の条件式として検査します]
#   フィールド: []
# }
class DialogueChoiceFocusTests(unittest.TestCase):
    # {
    #   責務: [test_field_process_stops_movement_while_choices_have_focus: 探索の更新が選択肢の判定関数を見て早期終了することを確認します]
    #   処理: [1: field_application.gdの_processの条件を読み、choices_openの呼び出しが含まれることを確認します]
    #   引数: [self: 移動抑止の条件を検証するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_field_process_stops_movement_while_choices_have_focus(self):
        source = (fixture.ROOT / "gdscript/application/field_application.gd").read_text(encoding="utf-8")
        process = source[source.index("func _process(delta: float)") :]
        process = process[: process.index("\n\n")]
        self.assertIn("chrome.choices_open()", process)
        self.assertIn("return", process)

    # {
    #   責務: [test_choices_open_requires_visible_panel_and_buttons: 判定関数が表示中かつ選択肢ありの場合だけ真になることを確認します]
    #   処理: [1: field_chrome.gdのchoices_openの本体が表示状態と子要素数を見ていることを確認します]
    #   引数: [self: 判定関数の条件を検証するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_choices_open_requires_visible_panel_and_buttons(self):
        source = (fixture.ROOT / "gdscript/ui/field_chrome.gd").read_text(encoding="utf-8")
        body = source[source.index("func choices_open() -> bool:") :]
        body = body[: body.index("\n\n")]
        self.assertIn("dialogue.visible", body)
        self.assertIn("dialogue_choices.get_child_count() > 0", body)


if __name__ == "__main__":
    unittest.main()
