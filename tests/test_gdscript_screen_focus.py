# {
#   責務: [test_gdscript_screen_focus: 各画面を開いた直後のフォーカス位置を実Godotのprobeで検査します。]
#   フィールド: []
# }
from __future__ import annotations

import pytest

from test_gdscript_bootstrap import GODOT, import_project, run_godot


# {
#   責務: [test_real_godot_screen_initial_focus: 主要な9画面（タイトル3状態を含む11の表示状態）で、開いた直後に操作部品が1つフォーカスを持つことを確認します。]
#   処理: [
#     1: フォントを読めるよう資源importを実行します。
#     2: 画面別のフォーカスprobeを隔離起動し、失敗一覧が空であることを確認します。
#   ]
#   引数: [tmp_path: 実セーブと分離したGodot検査用フォルダ]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_real_godot_screen_initial_focus(tmp_path):
    import_project(tmp_path)
    result = run_godot("res://tests/run_screen_focus_probe.gd", tmp_path)
    assert result == {"ok": True, "failures": []}
