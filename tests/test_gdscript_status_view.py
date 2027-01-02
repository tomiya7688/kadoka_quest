# {
#   責務: [test_gdscript_status_view: Godotのステータス画面probeを通常のpytest検査へ接続します。]
#   フィールド: []
# }
from __future__ import annotations

import shutil
import subprocess

import pytest

from test_gdscript_bootstrap import GODOT, ROOT, run_godot


# {
#   責務: [test_real_godot_status_view_pages_and_cancel_routes: 実Godotでステータス画面の表示・切り替え・戻る操作を検証します。]
#   処理: [
#     1: 探索画面を起動できるよう、データと素材を検査用フォルダへ複製します。
#     2: フォントを読めるよう資源importを実行します。
#     3: ステータス画面のprobeを隔離起動し、失敗一覧が空であることを確認します。
#   ]
#   引数: [tmp_path: 実セーブと分離したGodot検査用フォルダ]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_real_godot_status_view_pages_and_cancel_routes(tmp_path):
    # 実セーブと実データを書き換えないため、複製した内容だけを読み込ませます。
    shutil.copytree(ROOT / "data", tmp_path / "data")
    shutil.copytree(ROOT / "assets", tmp_path / "assets")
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
    result = run_godot("res://tests/run_status_view_probe.gd", tmp_path)
    assert result == {"ok": True, "failures": []}
