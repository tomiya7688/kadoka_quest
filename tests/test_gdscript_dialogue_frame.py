"""実Godotの会話枠で、文字送り・決定入力・Esc・閉じた時の無反応・配置を確かめます。"""

# {
#   責務: [test_gdscript_dialogue_frame: 会話枠の文字送りと決定入力、配置を実Godotで検査します]
#   フィールド: []
# }
from __future__ import annotations

import pytest

from test_gdscript_bootstrap import GODOT, import_project, run_godot


# {
#   責務: [test_real_godot_dialogue_frame_typing_input_and_layout: 文字送りの途中の決定キー、全文後の操作、配置、Escと閉じた時の無反応を確かめます]
#   処理: [1: 会話枠の検査スクリプトを実Godotで動かし、失敗の一覧が空であることを確かめます]
#   引数: [tmp_path: 検査用の一時フォルダ]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_real_godot_dialogue_frame_typing_input_and_layout(tmp_path):
    import_project(tmp_path)
    result = run_godot("res://tests/run_dialogue_frame_probe.gd", tmp_path)
    assert result == {"ok": True, "failures": []}
