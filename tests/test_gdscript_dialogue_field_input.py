"""実フィールド画面へ Viewport.push_input で決定キー・Esc・割当変更を送り、会話枠の入力の受け渡しを確かめます。"""

# {
#   責務: [test_gdscript_dialogue_field_input: 実フィールド画面で、文字送り中の決定キー・全文後の操作・割当変更・Escを実Godotで検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import shutil
import subprocess

import pytest

from kadoka_quest.data.savedata import SaveDataManager

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")


# {
#   責務: [test_real_field_dialogue_input_through_viewport: 実フィールド画面で会話枠の入力を検査し、失敗の一覧が空であることを確かめます]
#   処理: [
#     1: 一時フォルダに保存先を作り、りんごを3個持たせます
#     2: 検査スクリプトを実Godotで起動し、終了コードと結果の失敗一覧を確かめます
#   ]
#   引数: [tmp_path: 検査用の一時フォルダ]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_real_field_dialogue_input_through_viewport(tmp_path):
    profile = SaveDataManager(tmp_path / "saves").create("default")
    items = profile / "items" / "items.json"
    state = profile / "state.json"
    items.write_text(json.dumps({"schema_version": 1, "items": {"apple": 2}}, ensure_ascii=False), encoding="utf-8")
    request = tmp_path / "field-request.json"
    request.write_text(json.dumps({"items_path": str(items), "state_path": str(state)}, ensure_ascii=False), encoding="utf-8")
    environment = dict(
        os.environ,
        KADOKA_GDSCRIPT_SAVE_ROOT=str(tmp_path / "saves"),
        KADOKA_GDSCRIPT_SAVE_NAME="default",
        KADOKA_SAVE_DIR=str(tmp_path / "python-never"),
    )
    result = subprocess.run(
        [
            str(GODOT),
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "--script",
            "res://tests/run_dialogue_field_input_probe.gd",
            "--",
            str(request),
        ],
        cwd=tmp_path,
        env=environment,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=120,
        check=False,
    )
    assert result.returncode == 0, result.stderr + result.stdout[-1000:]
    assert "SCRIPT ERROR" not in result.stderr
    outcome = None
    for line in result.stdout.splitlines():
        if line.startswith("KADOKA_DIALOGUE_FIELD_INPUT_RESULT="):
            outcome = json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
    assert outcome == {"ok": True, "failures": []}
