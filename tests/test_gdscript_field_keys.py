"""探索の画面で、キー設定から割り当てたキーが移動・調べる・保存・読込・仲間一覧に効くことを実Godotで検査します。"""

# {
#   責務: [test_gdscript_field_keys: 探索の画面を実シーンで開き、設定画面のキー設定から割り当てを変えて、実際のキー入力で新旧のキーの効き方・Escの戻り方・設定画面の遮断・960×540の収まりを確認します]
#   フィールド: [
#     PROBE_SCRIPT: 検査を行うGodotのプローブの場所（str）
#     RESULT_PREFIX: プローブが結果を出力する行の先頭（str）
#     SKIP_REASON: Godotが無い時に検査を飛ばす理由（str）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import subprocess

import pytest

from test_gdscript_bootstrap import GODOT, ROOT

PROBE_SCRIPT = "res://tests/run_field_keys_probe.gd"
RESULT_PREFIX = "KADOKA_FIELD_KEYS_RESULT="
SKIP_REASON = "KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。"
REBIND_STEPS = [
    "動ける向きの移動キーを、設定画面から変えて保存する",
    "古い文字では動かず、新しい文字は矢印と同じ向きに動く",
    "作り直した探索と、別のセーブの探索でも同じ割当になる",
]
CANCEL_STEPS = [
    "キーを変えて、やめると元へ戻る",
    "キー待ちのEscは待ちだけをやめ、一覧に残る",
]
ACTION_STEPS = [
    "調べるを変えて保存する",
    "保存をGへ変えて保存する",
    "仲間一覧をRへ変えて保存する",
    "設定画面の表示中は、割り当てたキーも背面へ渡さない",
]
WAITING_STEPS = ["キー待ちの間はF5も割り当てに届き、保存は走らない"]
LAYOUT_STEPS = [
    "メニューと説明文が960×540に収まる",
    "設定画面とキー一覧とキー待ちの表示が960×540に収まる",
    "閉じて開き直した後も、設定画面のフォーカスは設定画面の中にある",
]
PASSWORD_KEY_STEPS = [
    "割り当てたキーはパスワード入力の中で探索の操作にならず、仮名として入る",
    "Escで閉じた後は、割り当てたキーが探索で使える",
]


# {
#   責務: [run_probe: 探索のキー設定のプローブを、指定した区分と保存先で別プロセスとして実行し、結果を返します]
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
        [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", PROBE_SCRIPT, "--", mode],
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
        if line.startswith(RESULT_PREFIX):
            payload = json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
            return completed.returncode, payload
    raise AssertionError(f"No field keys probe result ({completed.returncode}):\n{completed.stdout}\n{completed.stderr}")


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
#   責務: [_run_mode: 区分を一時フォルダの設定で実行し、手順と結果を確かめます]
#   処理: [
#     1: 設定ファイルの無い状態で区分を実行します
#     2: 手順が全て通ったことを確認します
#   ]
#   引数: [
#     mode: 検査区分（str）
#     tmp_path: 一時フォルダ（Path）
#     steps: 期待する手順の一覧（list[str]）
#   ]
#   戻り値: [result: 設定ファイルの場所（Path）]
# }
def _run_mode(mode: str, tmp_path: Path, steps: list[str]) -> Path:
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir()
    code, payload = run_probe(mode, tmp_path, settings_path)
    assert_completed(code, payload, steps)
    return settings_path


# {
#   責務: [test_rebound_moves_and_survives_restart: 動ける向きの移動キーを変えて保存し、古いキーでは動かず、新しいキーは矢印と同じ向きに動くことを確認します。]
#   処理: [
#     1: 探索の画面を実シーンで開き、プローブを実行して、手順と結果が期待どおりであることを確かめます
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_rebound_moves_and_survives_restart(tmp_path):
    settings_path = _run_mode("rebind", tmp_path, REBIND_STEPS)
    assert settings_path.exists()


# {
#   責務: [test_cancel_restores_keys_without_writing: キーを変えてやめると、割当もファイルも元のままで、キー待ちのEscは待ちだけを止めることを確認します。]
#   処理: [
#     1: 探索の画面を実シーンで開き、プローブを実行して、手順と結果が期待どおりであることを確かめます
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_cancel_restores_keys_without_writing(tmp_path):
    settings_path = tmp_path / "settings" / "settings.json"
    settings_path.parent.mkdir()
    code, payload = run_probe("cancel", tmp_path, settings_path)
    assert_completed(code, payload, CANCEL_STEPS)
    assert not settings_path.exists()


# {
#   責務: [test_interact_save_roster_follow_assigned_keys: 調べる・保存・仲間一覧が新しいキーで動き、設定画面や一覧の中では割り当てたキーが探索の操作にならないことを確認します。]
#   処理: [
#     1: 探索の画面を実シーンで開き、プローブを実行して、手順と結果が期待どおりであることを確かめます
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_interact_save_roster_follow_assigned_keys(tmp_path):
    _run_mode("actions", tmp_path, ACTION_STEPS)


# {
#   責務: [test_f5_can_be_assigned_while_waiting_without_saving: キー待ちの間はF5も割り当てに届き、F5の割り当てで保存が走らないことを確認します。]
#   処理: [
#     1: 探索の画面を実シーンで開き、プローブを実行して、手順と結果が期待どおりであることを確かめます
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_f5_can_be_assigned_while_waiting_without_saving(tmp_path):
    _run_mode("waiting_f5", tmp_path, WAITING_STEPS)


# {
#   責務: [test_menu_settings_and_key_list_fit_960x540: メニュー・設定画面・キー一覧・キー待ちの表示が960×540の画面に収まることを確認します。]
#   処理: [
#     1: 探索の画面を実シーンで開き、プローブを実行して、手順と結果が期待どおりであることを確かめます
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_menu_settings_and_key_list_fit_960x540(tmp_path):
    _run_mode("layout", tmp_path, LAYOUT_STEPS)


# {
#   責務: [test_assigned_keys_type_kana_in_password_input_and_not_act_as_exploration: パスワード入力の中で割り当てた操作キーを押しても保存・仲間一覧・調べる・移動が起きず、仮名は割り当てたキーでも文字として入ることを確認します]
#   処理: [
#     1: パスワード入力の検査区分をプローブで実行し、手順と結果が期待どおりであることを確かめます
#   ]
#   引数: [tmp_path: 一時フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_assigned_keys_type_kana_in_password_input_and_not_act_as_exploration(tmp_path):
    _run_mode("password_keys", tmp_path, PASSWORD_KEY_STEPS)


if __name__ == "__main__":
    raise SystemExit(pytest.main([__file__, "-q"]))
