"""Godot Developer Hubの正規data/読込・一時コピー保存・破損JSON拒否・シーン起動・境界分離を実Godotで検証します。"""

# {
#   責務: [test_gdscript_developer_hub: Developer Hubの実GodotプローブおよびPlayer/Developer分離境界を検査します]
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
#   責務: [prepare_temp_content_root: 書き込み検証専用の一時data/コピーをtmp_path配下に構築します]
#   処理: [1: species・skills・maps・blocks・equipmentの代表JSONファイルを一時ディレクトリへ複製します]
#   引数: [tmp_path: pytestが提供する一時ディレクトリ（Path）]
#   戻り値: [result: 作成した一時コンテンツルート（Path）]
# }
def prepare_temp_content_root(tmp_path: Path) -> Path:
    temp_root = tmp_path / "content"
    samples = [
        "data/species/ball_slime/species.json",
        "data/skills/skills.json",
        "data/maps/fresh_forest/map.json",
        "data/blocks/grass.json",
        "data/equipment/equipment.json",
    ]
    for rel in samples:
        src = ROOT / rel
        dst = temp_root / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
    return temp_root


# {
#   責務: [test_developer_hub_probe_in_godot: 実Godot 4.7.2でDeveloper Hubプローブを実行し全検証通過を確認します]
#   処理: [
#     1: 一時data/コピーを作成し、正規data/は読み取り専用でプローブを実行します
#     2: stderrにSCRIPT ERROR/ERRORがないこと、およびプローブ結果がok=Trueであることを検証します
#     3: 正規data/のサンプルファイルが変更されていないことを確認します
#   ]
#   引数: [tmp_path: pytestが提供する一時ディレクトリ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason="KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。")
def test_developer_hub_probe_in_godot(tmp_path: Path) -> None:
    temp_root = prepare_temp_content_root(tmp_path)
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
            "res://tests/run_developer_hub_probe.gd",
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
#   責務: [test_player_code_does_not_reference_developer_hub: Player側コードからgdscript/developer/への参照が0件であることを確認します]
#   処理: [
#     1: application/ui/engineおよびPlayer主要3シーンを走査します
#     2: gdscript/developer・res://developer・developer_hub・data_catalog_editorの参照が無いこと、およびメインシーン不変を確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
def test_player_code_does_not_reference_developer_hub() -> None:
    targets: list[Path] = []
    for folder in ("application", "ui", "engine"):
        targets.extend((ROOT / "gdscript" / folder).rglob("*.gd"))
    for scene in ("title.tscn", "field.tscn", "battle.tscn"):
        targets.append(ROOT / "gdscript" / "scenes" / scene)
    forbidden = ("res://developer/", "gdscript/developer/", "developer_hub", "data_catalog_editor")
    violations: list[str] = []
    for path in targets:
        text = path.read_text(encoding="utf-8")
        for token in forbidden:
            if token in text:
                violations.append(f"{path.relative_to(ROOT)}: {token}")
    assert violations == [], f"Player code references developer tooling: {violations}"
    project_cfg = (ROOT / "gdscript/project.godot").read_text(encoding="utf-8")
    assert 'run/main_scene="res://scenes/title.tscn"' in project_cfg
