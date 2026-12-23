"""探索のキー割当（キー設定）を実Godotで検査します。割り当て・入れ替え・使えないキー・保存と作り直し・やめるを確かめます。"""

# {
#   責務: [test_gdscript_key_bindings: キー割当の契約（既定・入れ替え・使えないキー・保存の検査）と、タイトルのキー設定画面でのキーボードとボタンだけの操作を、実Godotの別プロセスで検証します]
#   フィールド: [
#     KEY_BINDINGS_SOURCE: キー割当の純粋な関数のソースの場所（Path）
#     DEFAULT_KEYS: 既定のキー割当（設計書の表と同じ）（dict）
#     JOURNEY_STEPS: キー割当の操作の手順名（list[str]）
#     CANCEL_STEPS: やめる・もどるの手順名（list[str]）
#     RESET_STEPS: 既定へ戻すの手順名（list[str]）
#   ]
# }
from __future__ import annotations

import base64
import json
from pathlib import Path
import subprocess

import pytest

from test_gdscript_bootstrap import GODOT, ROOT
from test_gdscript_settings_view import assert_completed, run_probe

KEY_BINDINGS_SOURCE = ROOT / "gdscript" / "engine" / "key_bindings.gd"
KEY_SETTINGS_VIEW_SOURCE = ROOT / "gdscript" / "ui" / "key_settings_view.gd"
DEFAULT_KEYS = {
    "move_up": "W",
    "move_down": "S",
    "move_left": "A",
    "move_right": "D",
    "interact": "E",
    "save": "F5",
    "load": "F9",
    "roster": "F6",
}
JOURNEY_STEPS = [
    "キーボードでキーを割り当てる",
    "重なるキーは入れ替える",
    "使えないキーは割り当てず、Tabを化けさせない",
    "キー待ちのEscは待ちをやめるだけ",
    "長押しの繰り返しは割り当てない",
    "一覧のEscで設定へ戻る",
    "キーを保存し、作り直した画面でも同じキーで動く",
]
CANCEL_STEPS = [
    "キーを変えてEscで一覧を閉じ、Escでやめると元へ戻る",
    "やめるボタンとマウス相当の「もどる」でも戻る",
]
RESET_STEPS = [
    "はじめの設定に戻すは、キーを残す",
    "キーをはじめに戻す",
    "やめると、開いた時の設定へ戻る",
]
SKIP_REASON = "KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。"


# {
#   責務: [code_lines: GDScriptのソースから、コメントの行を除いた文法の部分だけを返します。コメントの説明文で誤判定しないためです]
#   処理: [
#     1: 行ごとに、先頭が#の行を除きます
#     2: 残りの行を改行でつないで返します
#   ]
#   引数: [path: GDScriptのソースの場所（Path）]
#   戻り値: [result: コメントを除いたソースの文字列（str）]
# }
def code_lines(path: Path) -> str:
    lines = path.read_text(encoding="utf-8").splitlines()
    return "\n".join(line for line in lines if not line.lstrip().startswith("#"))


# {
#   責務: [test_key_bindings_contract_in_real_godot: キー割当の契約（既定・検査・入れ替え・固定キー・設定への組込み）の実Godot検査が全て通り、終了コード0で終わることを確認します]
#   処理: [
#     1: 契約の検査プローブを別プロセスで実行します
#     2: 結果の失敗一覧が空で、確認の件数が十分なことを確認します
#     3: 終了コード0と、スクリプトエラーが無いことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_key_bindings_contract_in_real_godot(tmp_path):
    completed = subprocess.run(
        [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", "res://tests/run_key_bindings_probe.gd"],
        cwd=tmp_path,
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        timeout=150,
        check=False,
    )
    assert "SCRIPT ERROR" not in completed.stderr, completed.stderr
    assert "ERROR:" not in completed.stderr, completed.stderr
    lines = [line for line in completed.stdout.splitlines() if line.startswith("KADOKA_KEY_BINDINGS_RESULT=")]
    assert lines, completed.stdout + completed.stderr
    payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
    assert payload["failures"] == [], payload
    assert payload["ok"] is True, payload
    assert payload["checks"] >= 170, payload
    assert completed.returncode == 0, payload


# {
#   責務: [test_key_bindings_engine_and_view_are_pure_or_ui_only: キー割当の純粋な関数が画面・ファイル・音声に触れず、キー設定の画面がファイルと音声に直接触れないことをソースで確認します]
#   処理: [
#     1: 純粋な関数のソースから、ファイル・画面・ツリー・保存先の参照が無いことを確認します
#     2: キー設定の画面のソースから、ファイルと音声の直接呼出しが無いことを確認します
#     3: 純粋な関数のUIDファイルがあることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_key_bindings_engine_and_view_are_pure_or_ui_only():
    engine = code_lines(KEY_BINDINGS_SOURCE)
    for word in ["FileAccess", "DirAccess", "DisplayServer", "AudioServer", "get_tree", "Control", "user://"]:
        assert word not in engine, word
    view = code_lines(KEY_SETTINGS_VIEW_SOURCE)
    assert "FileAccess" not in view
    assert "AudioServer" not in view
    assert "DirAccess" not in view
    assert KEY_BINDINGS_SOURCE.with_name("key_bindings.gd.uid").exists()


# {
#   責務: [test_keys_assigned_by_keyboard_swap_cancel_and_survive_restart: キーボードだけで割り当て・入れ替え・使えないキー・キー待ちのEsc・繰り返しの無視を行い、保存して作り直した画面で同じキーで動くことを確認します]
#   処理: [
#     1: 設定ファイルの無い状態で、キーボードだけの操作一式を実行します
#     2: 手順が全て通り、保存された割り当てが期待と一致することを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_keys_assigned_by_keyboard_swap_cancel_and_survive_restart(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir()
    code, payload = run_probe("keys_journey", tmp_path, settings_path)
    assert_completed(code, payload, JOURNEY_STEPS)
    saved = json.loads(settings_path.read_text(encoding="utf-8"))
    assert saved["keys"] == {
        "move_up": "S",
        "move_down": "I",
        "move_left": "A",
        "move_right": "K",
        "interact": "E",
        "save": "F5",
        "load": "F9",
        "roster": "F6",
    }, saved


# {
#   責務: [test_key_change_is_discarded_by_escape_and_button_without_writing: キーを変えてEscかやめるボタン、もどるボタンで戻すと、割り当てもファイルも元のままであることを確認します]
#   処理: [
#     1: 音量30の保存済み設定を用意し、キーの変更の取消しを実行します
#     2: 手順が全て通り、設定ファイルの内容が変わらないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_key_change_is_discarded_by_escape_and_button_without_writing(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir()
    code, payload = run_probe("keys_cancel", tmp_path, settings_path)
    assert_completed(code, payload, CANCEL_STEPS)
    assert json.loads(settings_path.read_text(encoding="utf-8")) == {"volume": 30, "screen": "window"}


# {
#   責務: [test_keys_reset_keeps_keys_for_settings_reset_and_restores_defaults_without_writing: はじめの設定に戻すはキーを残し、キーをはじめに戻すは保存せずに既定へ戻すことを確認します]
#   処理: [
#     1: 音量30の保存済み設定でキーを変え、既定へ戻す二つの操作を実行します
#     2: 手順が全て通り、ファイルが変わらないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_keys_reset_keeps_keys_for_settings_reset_and_restores_defaults_without_writing(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir()
    code, payload = run_probe("keys_reset", tmp_path, settings_path)
    assert_completed(code, payload, RESET_STEPS)
    assert json.loads(settings_path.read_text(encoding="utf-8")) == {"volume": 30, "screen": "window"}


if __name__ == "__main__":
    raise SystemExit(pytest.main([__file__, "-q"]))
