"""タイトルの設定画面を実Godotのキー入力で操作し、設定ファイルを一時フォルダへ向けて検証します。"""

# {
#   責務: [test_gdscript_settings_view: 設定画面の開く・変える・保存する・やめる・既定値・壊れた設定・保存失敗・セーブ切替を、実Godotの別プロセスで検証します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import subprocess

import pytest

from test_gdscript_bootstrap import GODOT, ROOT

SETTINGS_VIEW_SOURCE = ROOT / "gdscript" / "ui" / "settings_view.gd"
SETTINGS_STORE_SOURCE = ROOT / "gdscript" / "data" / "settings_store.gd"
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
DEFAULTS = {"volume": 100, "screen": "window", "keys": DEFAULT_KEYS}
JOURNEY_STEPS = [
    "起動: 設定ファイルが無い",
    "キーボードで設定を開く",
    "キーの左右で音量を変える",
    "画面を全画面へ切り替える",
    "キーボードで保存してもどる",
    "作り直した画面で同じ値になる",
    "Escでやめて開いた時の設定へ戻す",
]


# {
#   責務: [run_probe: 設定画面のプローブを、指定した区分と設定ファイルの場所で別プロセスとして実行し、結果を返します]
#   処理: [
#     1: 利用者の実際のセーブと設定を使わないよう、保存先と設定ファイルを一時フォルダへ向けて起動します
#     2: 実行エラーがないことを確認し、Base64のJSON結果を復元します
#   ]
#   引数: [
#     mode: プローブの検査区分（str）
#     tmp_path: 一時フォルダ（Path）
#     settings_path: 設定ファイルの場所（Path | str）。Noneの時は環境変数を設定せず、strの時はそのまま渡します（相対パスの検査用）
#     save_name: 環境変数で指定するセーブ名。省略時は指定しません（str | None）
#   ]
#   戻り値: [result: 終了コードと、プローブが出力した結果（tuple[int, dict]）]
# }
def run_probe(mode: str, tmp_path: Path, settings_path: Path | str | None, save_name: str | None = None) -> tuple[int, dict]:
    environment = {
        key: value
        for key, value in os.environ.items()
        if key not in ("KADOKA_GDSCRIPT_SAVE_NAME", "KADOKA_GDSCRIPT_SETTINGS_PATH")
    }
    # Windowsのuser://はAPPDATA配下のため、APPDATAも一時フォルダへ向け、利用者の実際の設定を書き換えないようにします。
    appdata = tmp_path / "appdata"
    appdata.mkdir(exist_ok=True)
    environment.update(
        KADOKA_CONTENT_ROOT=str(ROOT),
        KADOKA_GDSCRIPT_SAVE_ROOT=str(tmp_path / "saves"),
        KADOKA_SAVE_DIR=str(tmp_path / "python-saves"),
        APPDATA=str(appdata),
    )
    if settings_path is not None:
        environment["KADOKA_GDSCRIPT_SETTINGS_PATH"] = str(settings_path)
    if save_name is not None:
        environment["KADOKA_GDSCRIPT_SAVE_NAME"] = save_name
    completed = subprocess.run(
        [
            str(GODOT),
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "--script",
            "res://tests/run_settings_view_probe.gd",
            "--",
            mode,
        ],
        cwd=tmp_path,
        env=environment,
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        timeout=150,
        check=False,
    )
    assert "SCRIPT ERROR" not in completed.stderr, completed.stderr
    assert "ERROR:" not in completed.stderr, completed.stderr
    for line in completed.stdout.splitlines():
        if line.startswith("KADOKA_SETTINGS_VIEW_RESULT="):
            payload = json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
            return completed.returncode, payload
    raise AssertionError(f"No settings view probe result ({completed.returncode}):\n{completed.stdout}\n{completed.stderr}")


# {
#   責務: [assert_completed: プローブが期待した手順をすべて通り、失敗が無く、終了コード0で終わったことを確認します]
#   処理: [
#     1: 到達した手順の一覧が期待と完全に一致することを確認します（途中で止まった時に成功扱いしないため）
#     2: 失敗の一覧が空で、okがtrueであることを確認します
#     3: 終了コードが0であることを確認します
#   ]
#   引数: [
#     code: プローブの終了コード（int）
#     payload: プローブの結果（dict）
#     expected_steps: 期待する手順名の順序付き一覧（list[str]）
#   ]
#   戻り値: [result: なし（None）]
# }
def assert_completed(code: int, payload: dict, expected_steps: list[str]) -> None:
    assert payload["steps"] == expected_steps, payload
    assert payload["failures"] == [], payload
    assert payload["ok"] is True, payload
    assert code == 0, payload


# {
#   責務: [file_state: 設定ファイルの内容と更新時刻を、変化の検査用に記録します]
#   処理: [
#     1: ファイルが無ければNoneを返します
#     2: 内容のバイト列と更新時刻（ナノ秒）の組を返します
#   ]
#   引数: [path: 設定ファイルの絶対パス（Path）]
#   戻り値: [result: (内容, 更新時刻ns) の組。無ければNone（tuple[bytes, int] | None）]
# }
def file_state(path: Path):
    if not path.exists():
        return None
    return path.read_bytes(), path.stat().st_mtime_ns


# {
#   責務: [write_settings: 検査用の設定ファイルを、指定した内容のJSONとして書きます]
#   処理: [1: 親フォルダを作り、JSONを書きます]
#   引数: [
#     path: 設定ファイルの絶対パス（Path）
#     value: 書く設定（dict）
#   ]
#   戻り値: [result: なし（None）]
# }
def write_settings(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value), encoding="utf-8")


# {
#   責務: [test_settings_saved_by_keyboard_survives_a_second_process: キーボードだけで変えて保存した設定が、作り直した画面と別プロセスの次の起動で同じ値になることを確認します]
#   処理: [
#     1: 設定ファイルの無い状態で操作一式を実行し、保存された内容を確認します
#     2: 別プロセスで起動し、保存された値が読まれ、ファイルが変わらないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_settings_saved_by_keyboard_survives_a_second_process(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir()
    code, payload = run_probe("journey", tmp_path, settings_path)
    assert_completed(code, payload, JOURNEY_STEPS)
    assert json.loads(settings_path.read_text(encoding="utf-8")) == {
        "volume": 60,
        "screen": "fullscreen",
        "keys": DEFAULT_KEYS,
    }
    saved = file_state(settings_path)
    code, payload = run_probe("read", tmp_path, settings_path)
    assert_completed(code, payload, ["次の起動で保存した設定を読む"])
    assert file_state(settings_path) == saved


# {
#   責務: [test_escape_and_cancel_button_restore_settings_without_writing: EscとやめるボタンがどちらもOpen時の設定へ戻し、ファイルを変えないことを確認します]
#   処理: [
#     1: 音量30の保存済み設定を用意し、Escとやめるボタンの両方を検査します
#     2: 検査の前後で設定ファイルの内容と更新時刻が変わらないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_escape_and_cancel_button_restore_settings_without_writing(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    write_settings(settings_path, {"volume": 30, "screen": "window"})
    before = file_state(settings_path)
    code, payload = run_probe("cancel", tmp_path, settings_path)
    assert_completed(
        code,
        payload,
        ["キーボードで開いて変え、Escでやめる", "やめるボタンの押下だけでも戻る"],
    )
    assert file_state(settings_path) == before


# {
#   責務: [test_reset_to_defaults_does_not_change_the_file: はじめの設定に戻すボタンが、保存せずに既定値へ戻すことを確認します]
#   処理: [
#     1: 音量30・全画面の保存済み設定で既定値へ戻す操作を実行します
#     2: 設定ファイルの内容と更新時刻が変わらないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_reset_to_defaults_does_not_change_the_file(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    write_settings(settings_path, {"volume": 30, "screen": "fullscreen"})
    before = file_state(settings_path)
    code, payload = run_probe("reset", tmp_path, settings_path)
    assert_completed(code, payload, ["はじめの設定に戻す"])
    assert file_state(settings_path) == before


# {
#   責務: [test_broken_settings_show_notice_and_are_replaced_only_on_save: 壊れた設定で既定値で起動し、知らせを出し、保存した時だけ正しい内容に置き換えることを確認します]
#   処理: [
#     1: 壊れたJSONの設定ファイルで検査し、知らせの表示と、保存前の内容の不変を確認します
#     2: 保存後に正しい既定値になり、知らせが消えることを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_broken_settings_show_notice_and_are_replaced_only_on_save(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir()
    settings_path.write_text("{ broken", encoding="utf-8")
    code, payload = run_probe("broken", tmp_path, settings_path)
    assert_completed(
        code,
        payload,
        ["壊れた設定ファイルで起動する", "設定画面で知らせを出す", "保存すると知らせが消え、正しい内容になる"],
    )
    assert json.loads(settings_path.read_text(encoding="utf-8")) == DEFAULTS


# {
#   責務: [test_save_failure_keeps_settings_page_with_reason: 保存に失敗した時に設定画面へ残って理由を出し、やめると元の設定へ戻ることを確認します]
#   処理: [
#     1: 存在しないフォルダの下を設定ファイルの場所にして、保存を失敗させます
#     2: 設定画面に残ること、理由が出ること、ファイルが作られないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_save_failure_keeps_settings_page_with_reason(tmp_path):
    settings_path = tmp_path / "missing" / "settings.json"
    code, payload = run_probe("save_fail", tmp_path, settings_path)
    assert_completed(code, payload, ["保存に失敗すると設定画面に残る", "やめると元の設定へ戻る"])
    assert not settings_path.exists()


# {
#   責務: [test_switching_save_keeps_settings_and_file: セーブ名を変えてフィールドへ切り替えても、設定の音量が反映され、設定ファイルが変わらないことを確認します]
#   処理: [
#     1: 音量30の保存済み設定を用意し、二つの異なるセーブ名で起動します
#     2: どちらもフィールドへ切り替わって設定の音量が反映され、ファイルが変わらないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_switching_save_keeps_settings_and_file(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    write_settings(settings_path, {"volume": 30, "screen": "window"})
    before = file_state(settings_path)
    for save_name in ("alpha", "beta"):
        code, payload = run_probe("switch", tmp_path, settings_path, save_name=save_name)
        assert_completed(code, payload, ["セーブを切り替えても設定が変わらない"])
        assert file_state(settings_path) == before


# {
#   責務: [test_probe_refuses_to_run_without_absolute_settings_path: 設定の保存先が未設定または相対パスの時、検査が何も書かずに失敗終了し、理由を出すことを確認します]
#   処理: [
#     1: 環境変数を外した場合と相対パスの場合で検査を起動します
#     2: 終了コードが0以外で、理由が結果に含まれ、一時フォルダ以外に設定ファイルが作られていないことを確認します
#   ]
#   引数: [
#     tmp_path: 一時フォルダ（Path）
#     settings_path: 環境変数に渡す値（Path | str | None）。Noneは未設定
#   ]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
@pytest.mark.parametrize("settings_path", [None, "settings.json"], ids=["unset", "relative"])
def test_probe_refuses_to_run_without_absolute_settings_path(tmp_path, settings_path):
    code, payload = run_probe("journey", tmp_path, settings_path)
    assert code != 0, payload
    assert payload["ok"] is False, payload
    assert payload["steps"] == [], payload
    assert any("KADOKA_GDSCRIPT_SETTINGS_PATH" in failure and "絶対パス" in failure for failure in payload["failures"]), (
        payload
    )
    assert not list((tmp_path / "appdata").rglob("settings.json"))


# {
#   責務: [test_settings_view_has_no_direct_file_or_audio_access: 設定画面の部品がファイルとAudioServerに直接触れないことを、ソースで確認します]
#   処理: [
#     1: 設定画面のソースにファイル操作と音声の直接呼出しが無いことを確認します
#     2: 保存先の環境変数名が設定ストアにあることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_settings_view_has_no_direct_file_or_audio_access():
    # コメントの説明文には名前が出るため、判定は文法の行（コメント以外）だけで行います。
    view_lines = SETTINGS_VIEW_SOURCE.read_text(encoding="utf-8").splitlines()
    view_code = "\n".join(line for line in view_lines if not line.lstrip().startswith("#"))
    assert "FileAccess" not in view_code
    assert "AudioServer" not in view_code
    assert "DirAccess" not in view_code
    store_source = SETTINGS_STORE_SOURCE.read_text(encoding="utf-8")
    assert 'const SETTINGS_ENV := "KADOKA_GDSCRIPT_SETTINGS_PATH"' in store_source
    assert "user://saves" not in store_source


if __name__ == "__main__":
    raise SystemExit(pytest.main([__file__, "-q"]))
