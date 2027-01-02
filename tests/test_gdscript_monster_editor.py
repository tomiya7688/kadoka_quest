"""Godot モンスター種族エディタ＋可変ドット絵キャンバスの実Godotプローブおよび境界分離テストです。"""

# {
#   責務: [test_gdscript_monster_editor: 可変ドット絵キャンバス・種族編集モデル・monster_editor.tscn起動および境界分離を検査します]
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

from test_gdscript_bootstrap import GODOT, ROOT


# {
#   責務: [prepare_temp_species_root: 書き込み検証専用の一時data/speciesコピーをtmp_path配下に構築します]
#   処理: [1: ball_slimeのspecies.jsonを一時ディレクトリへ複製します]
#   引数: [tmp_path: pytestが提供する一時ディレクトリ（Path）]
#   戻り値: [result: 作成した一時コンテンツルート（Path）]
# }
def prepare_temp_species_root(tmp_path: Path) -> Path:
    temp_root = tmp_path / "content"
    src = ROOT / "data/species/ball_slime/species.json"
    dst = temp_root / "data/species/ball_slime/species.json"
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)
    return temp_root


# {
#   責務: [test_monster_editor_probe_in_godot: 実Godot 4.7.2でモンスター種族エディタ＋可変ドット絵キャンバスプローブを実行します]
#   処理: [
#     1: 一時data/コピーを用意し、正規data/は読み取り専用でプローブを実行します
#     2: stderrにSCRIPT ERROR/ERRORがないこと、およびプローブ結果がok=Trueであることを検証します
#     3: 正規data/species/ball_slime/species.jsonが未変更であることを確認します
#   ]
#   引数: [tmp_path: pytestが提供する一時ディレクトリ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_monster_editor_probe_in_godot(tmp_path: Path) -> None:
    temp_root = prepare_temp_species_root(tmp_path)
    original_species = (ROOT / "data/species/ball_slime/species.json").read_bytes()
    environment = os.environ.copy()
    environment["KADOKA_CONTENT_ROOT"] = str(ROOT)
    completed = subprocess.run(
        [
            str(GODOT),
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "--script",
            "res://tests/run_monster_editor_probe.gd",
            "--",
            str(temp_root),
        ],
        cwd=tmp_path,
        env=environment,
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        timeout=180,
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
    assert (ROOT / "data/species/ball_slime/species.json").read_bytes() == original_species


# {
#   責務: [test_player_code_does_not_reference_monster_editor: Player側コードからモンスター種族・ドット絵エディタへの参照が0件であることを確認します]
#   処理: [
#     1: application/ui/engineおよびPlayer主要3シーンを走査します
#     2: monster_editor・pixel_canvas_model等の参照が無いこと、およびメインシーン不変を確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
def test_player_code_does_not_reference_monster_editor() -> None:
    targets: list[Path] = []
    for folder in ("application", "ui", "engine"):
        targets.extend((ROOT / "gdscript" / folder).rglob("*.gd"))
    for scene in ("title.tscn", "field.tscn", "battle.tscn"):
        targets.append(ROOT / "gdscript" / "scenes" / scene)
    forbidden = ("monster_editor", "pixel_canvas_model", "MonsterEditorModel", "PixelCanvasModel")
    violations: list[str] = []
    for path in targets:
        text = path.read_text(encoding="utf-8")
        for token in forbidden:
            if token in text:
                violations.append(f"{path.relative_to(ROOT)}: {token}")
    assert violations == [], f"Player code references monster editor tooling: {violations}"
    project_cfg = (ROOT / "gdscript/project.godot").read_text(encoding="utf-8")
    assert 'run/main_scene="res://scenes/title.tscn"' in project_cfg
