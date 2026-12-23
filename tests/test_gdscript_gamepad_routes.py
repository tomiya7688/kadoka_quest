"""ゲームパッドの取消・移動・起動時の割当が、キーボードと同じ経路へ入ることをソースで確認します。"""

# {
#   責務: [test_gdscript_gamepad_routes: テーマ生成の副作用除去、取消の擬似Escape変換、十字キーの移動判定を検査します]
#   フィールド: []
# }
from __future__ import annotations

import unittest

import test_gdscript_roster as fixture


# {
#   責務: [GamepadRouteTests: ゲームパッド入力の割当と変換の境界を、読み取った実ソースで検査します]
#   フィールド: []
# }
class GamepadRouteTests(unittest.TestCase):
    # {
    #   責務: [_function_body: 指定関数の宣言から次の空行までの本体を取り出します]
    #   処理: [1: 宣言の位置を探し、次の空行までを返します]
    #   引数: [
    #     self: 検査するテストケース
    #     source: 対象ファイルの全文（str）
    #     signature: 関数宣言の先頭文字列（str）
    #   ]
    #   戻り値: [result: 関数本体の文字列（str）]
    # }
    def _function_body(self, source, signature):
        start = source.index(signature)
        # 次の関数宣言または末尾までを本体として扱い、宣言の直後の空行で切らないようにします。
        end = len(source)
        for marker in ("\nfunc ", "\nstatic func "):
            found = source.find(marker, start + len(signature))
            if found != -1:
                end = min(end, found)
        return source[start:end]

    # {
    #   責務: [test_theme_creation_does_not_mutate_input_map: テーマ生成がInputMapを書き換えないことを確認します]
    #   処理: [1: PixelTheme.createの本体にensure_gamepad_actionsの呼び出しがないことを確認します]
    #   引数: [self: 検査するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_theme_creation_does_not_mutate_input_map(self):
        source = (fixture.ROOT / "gdscript/ui/pixel_theme.gd").read_text(encoding="utf-8")
        self.assertNotIn("ensure_gamepad_actions()", self._function_body(source, "static func create() -> Theme:"))

    # {
    #   責務: [test_title_startup_assigns_gamepad_actions_once: タイトル画面の起動時に割当を補うことを確認します]
    #   処理: [1: title_application.gdの_readyに割当関数の呼び出しがあることを確認します]
    #   引数: [self: 検査するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_title_startup_assigns_gamepad_actions_once(self):
        source = (fixture.ROOT / "gdscript/application/title_application.gd").read_text(encoding="utf-8")
        self.assertIn("PixelTheme.ensure_gamepad_actions()", self._function_body(source, "func _ready() -> void:"))

    # {
    #   責務: [test_cancel_button_reaches_escape_routes: 取消ボタンがタイトルとフィールドの既存Escape経路へ変換されることを確認します]
    #   処理: [1: as_escape_keyの利用が両画面の_inputにあることを確認します]
    #   引数: [self: 検査するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_cancel_button_reaches_escape_routes(self):
        for path in ("gdscript/application/title_application.gd", "gdscript/application/field_application.gd"):
            source = (fixture.ROOT / path).read_text(encoding="utf-8")
            self.assertIn(
                "PixelTheme.as_escape_key(event)", self._function_body(source, "func _input(event: InputEvent) -> void:"), path
            )
        # 名簿・編成・プリセットは未処理入力で閉じるため、フィールドの未処理経路でも取消を変換する。
        field = (fixture.ROOT / "gdscript/application/field_application.gd").read_text(encoding="utf-8")
        self.assertIn(
            "PixelTheme.as_escape_key(event)",
            self._function_body(field, "func _unhandled_key_input(event: InputEvent) -> void:"),
        )

    # {
    #   責務: [test_dpad_and_stick_share_field_direction_path: 十字キーとスティックが探索の方向判定に含まれることを確認します]
    #   処理: [1: _pressed_directionがui_left/right/up/downを読むことを確認します]
    #   引数: [self: 検査するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_dpad_and_stick_share_field_direction_path(self):
        source = (fixture.ROOT / "gdscript/ui/field_input.gd").read_text(encoding="utf-8")
        body = self._function_body(source, "func _pressed_direction() -> Vector2i:")
        # 方向ごとのゲームパッド操作は定数表で持ち、_pressed_directionがその表を読んで押下を確かめます。
        self.assertIn("Input.is_action_pressed(", body)
        for action in ("ui_left", "ui_right", "ui_up", "ui_down"):
            self.assertIn(f'"{action}"', source)


if __name__ == "__main__":
    unittest.main()
