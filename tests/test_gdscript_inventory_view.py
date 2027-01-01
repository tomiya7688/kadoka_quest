"""フィールドの所持品画面と、みかんをまとめる操作を実Godotのprobeで確認します。"""

# {
#   責務: [test_gdscript_inventory_view: 所持品画面のprobeを通常のpytest検査へ接続します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess

import pytest

from kadoka_quest.data.savedata import SaveDataManager
from test_gdscript_bootstrap import GODOT, ROOT


# {
#   責務: [test_real_godot_inventory_view_lists_and_bundles: 実Godotで所持品の表示・説明・並べ替え・まとめる・不足時の不変を検証します]
#   処理: [
#     1: Python版のSaveDataManagerで専用のdefaultセーブを作ります
#     2: probeを隔離起動し、結果行の失敗一覧が空であることを確認します
#   ]
#   引数: [tmp_path: 実セーブと分離した検査用フォルダ]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_real_godot_inventory_view_lists_and_bundles(tmp_path):
    # 実際のセーブへ触れないよう、専用の保存先にPython版と同じ形のセーブを作ります。
    SaveDataManager(tmp_path / "saves").create("default")
    environment = dict(os.environ, KADOKA_GDSCRIPT_SAVE_ROOT=str(tmp_path / "saves"))
    completed = subprocess.run(
        [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", "res://tests/run_inventory_view_probe.gd"],
        cwd=tmp_path,
        env=environment,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=180,
        check=False,
    )
    assert completed.returncode == 0, completed.stdout[-1000:] + completed.stderr
    assert "SCRIPT ERROR" not in completed.stderr, completed.stderr
    lines = [line for line in completed.stdout.splitlines() if line.startswith("KADOKA_INVENTORY_VIEW_RESULT=")]
    assert lines, completed.stdout[-1000:] + completed.stderr
    result = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
    assert result == {"ok": True, "failures": []}
