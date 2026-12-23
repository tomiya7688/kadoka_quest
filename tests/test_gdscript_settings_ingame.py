"""ゲーム中の設定画面を実Godotのキー入力で操作し、設定ファイルとセーブを一時フォルダへ向けて検証します。"""

# {
#   責務: [test_gdscript_settings_ingame: ゲーム中の設定画面の開く・変える・保存する・やめる・Esc・既定値・背面の遮断・Bボタン・保存失敗・壊れた設定・遊んでいる間に壊れた・消えた設定での取消しを、実Godotの別プロセスで検証します]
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
    "メニューから開く（設定ファイル無し）",
    "左キーで音量を変え、全画面にする（まだ保存しない）",
    "保存すると閉じ、ファイルに入り、Enterが探索へ漏れない",
    "作り直した画面で保存した値が開く",
    "Escで開いた時の値へ戻し、ファイルは変えない",
    "既定値に戻すと表示だけ変わり、ファイルは変わらない",
]


# {
#   責務: [run_probe: ゲーム中の設定画面のプローブを、指定した区分と保存先で別プロセスとして実行し、結果を返します]
#   処理: [
#     1: 利用者の実際のセーブと設定を使わないよう、保存先と設定ファイルを一時フォルダへ向けて起動します
#     2: 実行エラーがないことを確認し、Base64のJSON結果を復元します
#   ]
#   引数: [
#     mode: プローブの検査区分（str）
#     tmp_path: 一時フォルダ（Path）
#     settings_path: 設定ファイルの場所（Path）。絶対パスで渡します
#   ]
#   戻り値: [result: 終了コードと、プローブが出力した結果（tuple[int, dict]）]
# }
def run_probe(mode: str, tmp_path: Path, settings_path: Path) -> tuple[int, dict]:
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
        KADOKA_GDSCRIPT_SETTINGS_PATH=str(settings_path),
        APPDATA=str(appdata),
    )
    completed = subprocess.run(
        [
            str(GODOT),
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "--script",
            "res://tests/run_settings_ingame_probe.gd",
            "--",
            mode,
        ],
        cwd=tmp_path,
        env=environment,
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        timeout=300,
        check=False,
    )
    assert "SCRIPT ERROR" not in completed.stderr, completed.stderr
    assert "ERROR:" not in completed.stderr, completed.stderr
    for line in completed.stdout.splitlines():
        if line.startswith("KADOKA_SETTINGS_INGAME_RESULT="):
            payload = json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
            return completed.returncode, payload
    raise AssertionError(f"No in-game settings probe result ({completed.returncode}):\n{completed.stdout}\n{completed.stderr}")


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
#   責務: [test_journey_saves_in_game_and_restores_on_cancel: ゲーム中の設定画面で変えて保存し、作り直した画面で同じ値になり、Escとやめるで戻ることを確認します]
#   処理: [
#     1: 設定が無い状態で、キーボードだけで開いて変え、保存して閉じることを確認します
#     2: 作り直した画面で保存値が開き、Escで戻ることと既定値に戻す操作がファイルを変えないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_journey_saves_in_game_and_restores_on_cancel(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    # 保存先のフォルダは作っておき、保存の失敗ではなく画面の操作そのものを検査します。
    settings_path.parent.mkdir(parents=True)
    code, payload = run_probe("journey", tmp_path, settings_path)
    assert_completed(code, payload, JOURNEY_STEPS)
    assert json.loads(settings_path.read_text(encoding="utf-8")) == {
        "volume": 95,
        "screen": "fullscreen",
        "keys": DEFAULT_KEYS,
    }


# {
#   責務: [test_background_is_blocked_while_settings_open: 設定画面の表示中、F5・F9・F6・移動キー・時間の進みが背面に作用せず、閉じた後は探索が動くことを確認します]
#   処理: [
#     1: セーブを一度作り、位置を変えてから設定画面を開きます
#     2: 設定画面の表示中の保存・読込・台帳・移動・Eが動かないことを確認します
#     3: 閉じた後に移動できることを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_background_is_blocked_while_settings_open(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    code, payload = run_probe("leak", tmp_path, settings_path)
    assert_completed(code, payload, ["設定画面の表示中、背面の保存・読込・移動が動かない", "閉じた後は探索が動く"])
    assert not settings_path.exists()


# {
#   責務: [test_gamepad_cancel_restores_opened_values: ゲームパッドのBボタンで設定画面を取消し、開いた時の値へ戻すことを確認します]
#   処理: [1: 音量を変えてからBボタンで閉じ、開いた時の値へ戻ることとファイルが無いことを確認します]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_gamepad_cancel_restores_opened_values(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    code, payload = run_probe("gamepad", tmp_path, settings_path)
    assert_completed(code, payload, ["Bボタンで取消し、開いた時の値へ戻す"])
    assert not settings_path.exists()


# {
#   責務: [test_save_failure_keeps_in_game_settings_with_reason: 保存に失敗した時に設定画面へ残って理由を出し、やめると戻ることを確認します]
#   処理: [1: 存在しないフォルダの下の設定ファイルで保存を失敗させ、残ることと理由、やめた後の値を確認します]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_save_failure_keeps_in_game_settings_with_reason(tmp_path):
    settings_path = tmp_path / "missing" / "settings.json"
    code, payload = run_probe("save_fail", tmp_path, settings_path)
    assert_completed(code, payload, ["保存に失敗すると設定画面に残る", "やめると開いた時の値へ戻る"])
    assert not settings_path.exists()


# {
#   責務: [test_broken_settings_show_notice_in_game: 壊れた設定でゲーム中の設定画面に知らせを出し、保存した時だけ正しい内容に置き換わることを確認します]
#   処理: [1: 壊れたJSONの設定ファイルで知らせを確認し、保存後に知らせが消えて内容が正しくなることを確認します]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_broken_settings_show_notice_in_game(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir()
    settings_path.write_text("{ broken", encoding="utf-8")
    code, payload = run_probe("broken", tmp_path, settings_path)
    assert_completed(code, payload, ["壊れた設定で知らせを出す", "保存すると知らせが消え、正しい内容になる"])
    assert json.loads(settings_path.read_text(encoding="utf-8")) == DEFAULTS


# {
#   責務: [test_cancel_restores_volume_applied_before_broken_file: 音量0で遊んでいる間に設定ファイルが壊れても、設定画面を取消すと開く前の音量0へ戻り、壊れたファイルを変えないことを確認します]
#   処理: [
#     1: プローブが音量0を反映し、壊れた設定を開いて取消す手順を実行します
#     2: 手順がすべて通り終了コード0であることを確認します
#     3: 壊れたファイルのバイト列が変わらないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_cancel_restores_volume_applied_before_broken_file(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir(parents=True)
    code, payload = run_probe("zero_broken", tmp_path, settings_path)
    assert_completed(code, payload, ["音量0で遊んだ後に壊れた設定を開き、取消すと0へ戻る", "もう一度開いてEscでも音量0へ戻る"])
    assert settings_path.read_bytes() == b"{ broken"


# {
#   責務: [test_cancel_restores_volume_applied_after_settings_file_deleted: 音量0で遊んでいる間に設定ファイルが消えても、設定画面を取消すと開く前の音量0へ戻り、ファイルを作らないことを確認します]
#   処理: [
#     1: プローブが音量0を反映し、ファイルを消して開いて取消す手順を実行します
#     2: 手順がすべて通り終了コード0であることを確認します
#     3: 取消しでファイルが作られていないことを確認します
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_cancel_restores_volume_applied_after_settings_file_deleted(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir(parents=True)
    code, payload = run_probe("zero_deleted", tmp_path, settings_path)
    assert_completed(code, payload, ["音量0で遊んだ後に設定ファイルが消えても、取消すと0へ戻る"])
    assert not settings_path.exists()


if __name__ == "__main__":
    raise SystemExit(pytest.main([__file__, "-q"]))
