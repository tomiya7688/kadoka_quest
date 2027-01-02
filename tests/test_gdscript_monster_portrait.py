# {
#   責務: [test_gdscript_monster_portrait: 敵の絵の倍率・表示・画像なし・下端の不変を、実Godotの検査probeへ接続します。]
#   フィールド: []
# }
from __future__ import annotations

import subprocess

import pytest

from test_gdscript_bootstrap import GODOT, ROOT, run_godot


# {
#   責務: [test_real_godot_monster_portrait_scale_and_layout: 実Godotで敵の絵の整数倍・表示の有無・絵を足しても下端が変わらないことを検証します。]
#   処理: [
#     1: フォントと画像を読めるよう資源importを実行します。
#     2: 敵の絵のprobeを隔離起動し、失敗一覧が空であることを確認します。
#   ]
#   引数: [tmp_path: 実セーブと分離したGodot検査用フォルダ]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_real_godot_monster_portrait_scale_and_layout(tmp_path):
    imported = subprocess.run(
        [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
        cwd=tmp_path,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=180,
        check=False,
    )
    assert imported.returncode == 0, imported.stdout + imported.stderr
    result = run_godot("res://tests/run_monster_portrait_probe.gd", tmp_path)
    assert result == {"ok": True, "failures": []}
