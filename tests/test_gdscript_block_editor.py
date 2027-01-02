"""Godotブロック・地形エディタの正規data/読込・一時コピーCRUD・不正拒否・シーン起動・境界分離を検証します。"""

# {
#   責務: [test_gdscript_block_editor: ブロックエディタの実GodotプローブおよびPlayer/Developer分離境界を検査します]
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

from kadoka_quest.data.repository import GameRepository
from test_gdscript_bootstrap import GODOT, ROOT


# {
#   責務: [prepare_temp_blocks_root: 書き込み検証専用の一時data/blocksコピーをtmp_path配下に構築します]
#   処理: [1: 正規data/blocks/*.jsonを一時ディレクトリへ複製して返します]
#   引数: [tmp_path: pytestが提供する一時ディレクトリ（Path）]
#   戻り値: [result: 作成した一時コンテンツルート（Path）]
# }
def prepare_temp_blocks_root(tmp_path: Path) -> Path:
    temp_root = tmp_path / "content"
    dst_dir = temp_root / "data" / "blocks"
    dst_dir.mkdir(parents=True, exist_ok=True)
    for src in sorted((ROOT / "data" / "blocks").glob("*.json")):
        shutil.copy2(src, dst_dir / src.name)
    return temp_root


# {
#   責務: [test_block_editor_probe_in_godot: 実Godotでブロックエディタプローブを実行し全検証通過を確認します]
#   処理: [
#     1: 一時data/blocksコピーを作成し、正規data/は読み取り専用でプローブを実行します
#     2: stderrにSCRIPT ERROR/ERRORがなくプローブ結果がok=Trueであることを検証します
#     3: 一時ルートの実ファイルで、保存先の名前と色の保存形式を確認します
#     4: 正規data/blocks/*.jsonが一切変更されていないことを確認します
#   ]
#   引数: [tmp_path: pytestが提供する一時ディレクトリ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_block_editor_probe_in_godot(tmp_path: Path) -> None:
    temp_root = prepare_temp_blocks_root(tmp_path)
    original_files = {p.name: p.read_bytes() for p in sorted((ROOT / "data" / "blocks").glob("*.json"))}
    environment = os.environ.copy()
    environment["KADOKA_CONTENT_ROOT"] = str(ROOT)
    completed = subprocess.run(
        [
            str(GODOT),
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "--script",
            "res://tests/run_block_editor_probe.gd",
            "--",
            str(temp_root),
        ],
        cwd=tmp_path,
        env=environment,
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        timeout=60,
        check=False,
    )
    assert "SCRIPT ERROR" not in completed.stderr, completed.stderr
    assert "ERROR:" not in completed.stderr, completed.stderr
    result = None
    for line in completed.stdout.splitlines():
        if line.startswith("KADOKA_CONTRACT_RESULT="):
            result = json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
            break
    assert result is not None, f"No probe result ({completed.returncode}):\n{completed.stdout}\n{completed.stderr}"
    assert result == {"ok": True, "failures": []}
    # Python版が読むファイル名と色の形式を、Godotが書いた実ファイルで確かめます。
    repository = GameRepository(temp_root / "save_case" / "data")
    assert repository.get_block("draft_new")["id"] == "draft_new"
    assert not (temp_root / "save_case" / "data" / "blocks" / "draft_old.json").exists()
    assert repository.get_block("short_color")["appearance"]["value"] == "#FF0000"
    current_files = {p.name: p.read_bytes() for p in sorted((ROOT / "data" / "blocks").glob("*.json"))}
    assert current_files == original_files


# {
#   責務: [test_player_code_does_not_reference_block_editor: Playerコードからブロックエディタやdeveloper配下への参照が0件であることを確認します]
#   処理: [
#     1: application/ui/engineおよびPlayer主要3シーンを走査します
#     2: developer/・block_editor関連シンボルへの参照が無いこととメインシーン不変を確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
def test_player_code_does_not_reference_block_editor() -> None:
    targets: list[Path] = []
    for folder in ("application", "ui", "engine"):
        targets.extend((ROOT / "gdscript" / folder).rglob("*.gd"))
    for scene in ("title.tscn", "field.tscn", "battle.tscn"):
        targets.append(ROOT / "gdscript" / "scenes" / scene)
    forbidden = (
        "res://developer/",
        "gdscript/developer/",
        "block_editor_model",
        "block_editor_view",
        "block_editor.tscn",
    )
    violations: list[str] = []
    for path in targets:
        text = path.read_text(encoding="utf-8")
        for token in forbidden:
            if token in text:
                violations.append(f"{path.relative_to(ROOT)}: {token}")
    assert violations == [], f"Player code references block editor/developer tooling: {violations}"
    project_cfg = (ROOT / "gdscript/project.godot").read_text(encoding="utf-8")
    assert 'run/main_scene="res://scenes/title.tscn"' in project_cfg
