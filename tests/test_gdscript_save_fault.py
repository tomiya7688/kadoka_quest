"""セーブの保存途中の中断・強制終了・復旧から続行までを、実Godotと専用の一時保存先で検査します（Issue #339 第3スライス）。"""

# {
#   責務: [test_gdscript_save_fault: 保存途中で止まった5つの状態、強制終了後の読込、復旧から再起動後の続行までを実Godotで確認します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
#     PROBE: 検査用probeのリソースパス（str）
#     RESULT_PREFIX: probeの結果行の接頭辞（str）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import time

import pytest

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
PROBE = "res://tests/run_save_fault_probe.gd"
RESULT_PREFIX = "KADOKA_FAULT_RESULT="
# 一時ファイル名に使うトークンです。実装と同じ形式（24桁の16進数）の固定値を使います。
TOKEN = "0123456789abcdef01234567"
# 設定の既定のキー割当（設計書の表と同じ）。設定を読んだ後の完全一致の比較に使います。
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
SKIP_REASON = "KADOKA_GODOT_EXECUTABLEまたはGodotのPATH設定が必要です。"


# {
#   責務: [godot_environment: 検査用の環境変数を作ります。設定とセーブの保存先は必ずテスト用の絶対パスにします]
#   処理: [
#     1: 親の環境から、セーブ名の環境変数を外します
#     2: 内容の基準・セーブの保存先・設定の保存先を、テスト用の絶対パスで上書きします
#   ]
#   引数: [
#     save_root: セーブの保存先（Path）
#     settings: 設定の保存先（Path）
#   ]
#   戻り値: [result: Godotへ渡す環境変数（dict[str, str]）]
# }
def godot_environment(save_root: Path, settings: Path) -> dict[str, str]:
    environment = {key: value for key, value in os.environ.items() if key != "KADOKA_GDSCRIPT_SAVE_NAME"}
    environment.update(
        KADOKA_CONTENT_ROOT=str(ROOT),
        KADOKA_GDSCRIPT_SAVE_ROOT=str(save_root),
        KADOKA_GDSCRIPT_SETTINGS_PATH=str(settings),
    )
    return environment


# {
#   責務: [write_request: probeへ渡す要求ファイルを作ります]
#   処理: [1: 要求を書き出して、そのパスを返します。要求の名前ごとに別ファイルにします]
#   引数: [
#     work: 作業フォルダ（Path）
#     label: 要求ファイルの名前に使う区分（str）
#     request: 要求の内容（dict）
#   ]
#   戻り値: [result: 要求ファイルのパス（Path）]
# }
def write_request(work: Path, label: str, request: dict) -> Path:
    path = work / f"request-{label}.json"
    path.write_text(json.dumps(request, ensure_ascii=False), encoding="utf-8")
    return path


# {
#   責務: [run_probe: 検査用probeを1回だけ起動して、結果行のJSONを返します]
#   処理: [
#     1: 区分と要求ファイルを渡してGodotを起動します
#     2: スクリプトのエラーが無いことを確認し、接頭辞つきの結果行を復元します
#   ]
#   引数: [
#     mode: 検査区分（str）
#     request: 要求の内容（dict）
#     save_root: セーブの保存先（Path）
#     work: 作業フォルダ（Path）
#   ]
#   戻り値: [result: probeの結果（dict）]
# }
def run_probe(mode: str, request: dict, save_root: Path, work: Path) -> dict:
    # 同じ区分を複数回起動しても要求ファイルが衝突しないよう、ナノ秒の時刻を名前に含めます。
    request_path = write_request(work, f"{mode}-{time.monotonic_ns()}", request)
    completed = subprocess.run(
        [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", PROBE, "--", mode, str(request_path)],
        cwd=work,
        env=godot_environment(save_root, work / "settings.json"),
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        timeout=180,
        check=False,
    )
    assert "SCRIPT ERROR" not in completed.stderr, completed.stderr
    assert "Parse Error" not in completed.stderr, completed.stderr
    for line in completed.stdout.splitlines():
        if line.startswith(RESULT_PREFIX):
            return json.loads(base64.b64decode(line[len(RESULT_PREFIX) :]).decode("utf-8"))
    raise AssertionError(f"No fault probe result ({completed.returncode}):\n{completed.stdout}\n{completed.stderr}")


# {
#   責務: [start_writer: 保存を繰り返すprobeを、標準出力とエラーをファイルへ出して起動します]
#   処理: [
#     1: 上限の大きい保存要求を書き、起動します。出力は作業フォルダのログへ書きます
#     2: 起動後に呼び出し側が強制終了できるよう、プロセスを返します
#   ]
#   引数: [
#     save_root: セーブの保存先（Path）
#     work: 作業フォルダ（Path）
#     index: 試行番号（int）
#     name: セーブ名（str）
#   ]
#   戻り値: [result: 起動したプロセス（subprocess.Popen）]
# }
def start_writer(save_root: Path, work: Path, index: int, name: str) -> subprocess.Popen:
    progress = work / f"progress-{index}.txt"
    request = write_request(
        work,
        f"writer-{index}",
        {"save_root": str(save_root), "name": name, "limit": 100000, "progress": str(progress)},
    )
    log = (work / f"writer-{index}.log").open("w", encoding="utf-8")
    try:
        return subprocess.Popen(
            [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", PROBE, "--", "writer", str(request)],
            cwd=work,
            env=godot_environment(save_root, work / "settings.json"),
            stdout=log,
            stderr=subprocess.STDOUT,
        )
    finally:
        log.close()


# {
#   責務: [read_progress: 進捗ファイルのうち、改行で終わった完全な行から開始と完了の最後の番号を求めます]
#   処理: [
#     1: 末尾が改行で終わらない行は、書きかけなので読みません
#     2: START・DONEそれぞれの最大の番号を求めます
#   ]
#   引数: [path: 進捗ファイル（Path）]
#   戻り値: [result: (開始の最大番号, 完了の最大番号)（tuple[int, int]）]
# }
def read_progress(path: Path) -> tuple[int, int]:
    text = path.read_text(encoding="utf-8") if path.exists() else ""
    complete = text.split("\n")[:-1]
    started = [int(line.split()[1]) for line in complete if line.startswith("START ")]
    done = [int(line.split()[1]) for line in complete if line.startswith("DONE ")]
    return (max(started, default=0), max(done, default=0))


# {
#   責務: [wait_until_started: 保存が始まった合図（START）が進捗ファイルに出るまで待ちます]
#   処理: [1: 短い間隔で進捗ファイルを確認し、START行が出た時点で戻ります。制限時間を過ぎたら失敗にします]
#   引数: [
#     path: 進捗ファイル（Path）
#     timeout: 待つ秒数の上限（float）
#   ]
#   戻り値: [result: なし]
# }
def wait_until_started(path: Path, timeout: float) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if read_progress(path)[0] >= 1:
            return
        time.sleep(0.02)
    raise AssertionError(f"保存の開始の合図が{timeout}秒以内に出ません: {path}")


# {
#   責務: [write_profile_state: 実際の保存で得たファイルから、保存途中で止まった状態のセーブを1つ作ります]
#   処理: [
#     1: 本体と世代を指定の内容で書きます。世代が無い引数は作りません
#     2: 一時ファイル（退避・新しい内容の一時）も、指定があれば書きます。名前は実装と同じ形式です
#   ]
#   引数: [
#     folder: セーブのフォルダ（Path）
#     body: 本体の内容（bytes | None。Noneなら本体を作りません）
#     generation1: 世代1の内容（bytes | None）
#     generation2: 世代2の内容（bytes | None）
#     staged: 退避の一時ファイルの内容（bytes | None）
#     pending: 新しい内容の一時ファイルの内容（bytes | None）
#   ]
#   戻り値: [result: なし]
# }
def write_profile_state(
    folder: Path,
    body: bytes | None,
    *,
    generation1: bytes | None = None,
    generation2: bytes | None = None,
    staged: bytes | None = None,
    pending: bytes | None = None,
) -> None:
    (folder / "backups").mkdir(parents=True)
    if body is not None:
        (folder / "state.json").write_bytes(body)
    if generation1 is not None:
        (folder / "backups" / "state.1.json").write_bytes(generation1)
    if generation2 is not None:
        (folder / "backups" / "state.2.json").write_bytes(generation2)
    if staged is not None:
        (folder / "backups" / f".state.{TOKEN}.tmp").write_bytes(staged)
    if pending is not None:
        (folder / f".state.json.{TOKEN}.tmp").write_bytes(pending)


# {
#   責務: [test_interrupted_save_states_resume_before_or_after_and_accept_next_save: 保存の表の5つの状態を実際の保存の結果から作り、新しいプロセスで再開と次の保存を確かめます]
#   処理: [
#     1: 実際のsave_profileを3回行い、本体と世代1・2を得ます。一時ファイルは「書き終えた」「途中まで」の両方を作ります
#     2: 表の状態ごとに、保存前か保存後の番号で読めること、残った一時ファイルを読まないこと、次の保存が成功して読み直せることを、1つのGodotプロセスで確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_interrupted_save_states_resume_before_or_after_and_accept_next_save(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    save_root.mkdir()
    build = run_probe("build", {"save_root": str(save_root), "name": "source"}, save_root, tmp_path)
    assert build == {"ok": True, "failures": []}, build
    source = save_root / "source"
    # 3回の保存の結果です。本体が番号3、世代1が番号2、世代2が番号1になります。
    body_3 = (source / "state.json").read_bytes()
    body_2 = (source / "backups" / "state.1.json").read_bytes()
    body_1 = (source / "backups" / "state.2.json").read_bytes()
    assert [json.loads(item)["seq"] for item in (body_3, body_2, body_1)] == [3, 2, 1]
    half_2 = body_2[: len(body_2) // 2]
    half_3 = body_3[: len(body_3) // 2]
    # 表の状態に対応するセーブを作ります。保存前の状態は本体が番号2で、保存後は番号3です。
    write_profile_state(save_root / "row1_full", body_2, generation1=body_1, staged=body_2)
    write_profile_state(save_root / "row1_part", body_2, generation1=body_1, staged=half_2)
    write_profile_state(save_root / "row2_full", body_2, generation1=body_1, staged=body_2, pending=body_3)
    write_profile_state(save_root / "row2_part", body_2, generation1=body_1, staged=body_2, pending=half_3)
    write_profile_state(save_root / "row3", body_3, generation1=body_1, staged=body_2)
    write_profile_state(save_root / "row4", body_3, generation2=body_1, staged=body_2)
    write_profile_state(save_root / "row5", body_3, generation1=body_2, generation2=body_1)
    # 本体が消え、書き終えた一時ファイルだけがある状態（Windowsの置き換えの途中）です。保存後の番号に戻ります。
    write_profile_state(save_root / "lost_full", None, generation1=body_1, staged=body_2, pending=body_3)
    # 本体が消え、一時ファイルが途中までしかない状態です。戻さず、新規セーブとして扱います。
    write_profile_state(save_root / "lost_part", None, generation1=body_1, staged=body_2, pending=half_3)
    # 本体が消え、一時ファイルが2つあります。更新時刻の新しい方（番号3）を使い、古い方（番号2）は使いません。
    write_profile_state(save_root / "lost_two", None, generation1=body_1, staged=body_2, pending=body_3)
    older = save_root / "lost_two" / ".state.json.fedcba9876543210fedcba98.tmp"
    older.write_bytes(body_2)
    now = time.time()
    os.utime(save_root / "lost_two" / f".state.json.{TOKEN}.tmp", (now, now))
    os.utime(older, (now - 100, now - 100))
    cases = [
        {"name": name, "before": before, "listed": listed}
        for name, before, listed in [
            ("row1_full", 2, True),
            ("row1_part", 2, True),
            ("row2_full", 2, True),
            ("row2_part", 2, True),
            ("row3", 3, True),
            ("row4", 3, True),
            ("row5", 3, True),
            ("lost_full", 3, True),
            ("lost_part", -1, False),
            ("lost_two", 3, True),
        ]
    ]
    result = run_probe("states", {"save_root": str(save_root), "cases": cases}, save_root, tmp_path)
    assert result == {"ok": True, "failures": []}, result


# {
#   責務: [folder_snapshot: セーブのフォルダの中身を、相対パスとバイト列の辞書にします。ファイルが動いたか・増減したかを比べるために使います]
#   処理: [1: フォルダ以下の通常ファイルを再帰的に集め、相対パスをキーにして内容を読みます]
#   引数: [folder: セーブのフォルダ（Path）]
#   戻り値: [result: 相対パスからバイト列への辞書（dict[str, bytes]）]
# }
def folder_snapshot(folder: Path) -> dict[str, bytes]:
    return {path.relative_to(folder).as_posix(): path.read_bytes() for path in folder.rglob("*") if path.is_file()}


# {
#   責務: [test_listing_shows_recoverable_save_without_moving_files: 本体が無く戻せる一時ファイルがあるセーブを一覧に出し、一覧の処理ではファイルを動かさないことを確かめます]
#   処理: [
#     1: 戻せる一時ファイルがあるセーブと、途中までの一時ファイルしかないセーブを作ります
#     2: 一覧を読むだけの検査を行い、戻せるものだけが出て、両方のフォルダの中身が変わらないことを確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_listing_shows_recoverable_save_without_moving_files(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    save_root.mkdir()
    build = run_probe("build", {"save_root": str(save_root), "name": "source"}, save_root, tmp_path)
    assert build == {"ok": True, "failures": []}, build
    body_3 = (save_root / "source" / "state.json").read_bytes()
    body_2 = (save_root / "source" / "backups" / "state.1.json").read_bytes()
    write_profile_state(save_root / "listed", None, generation1=body_2, pending=body_3)
    write_profile_state(save_root / "unlisted", None, pending=body_3[: len(body_3) // 2])
    before = {name: folder_snapshot(save_root / name) for name in ["listed", "unlisted"]}
    result = run_probe("list", {"save_root": str(save_root)}, save_root, tmp_path)
    assert result["ok"], result
    assert "listed" in result["names"] and "unlisted" not in result["names"], result
    assert {name: folder_snapshot(save_root / name) for name in ["listed", "unlisted"]} == before


# {
#   責務: [test_broken_save_with_temp_file_is_refused_without_writing: 退避済みの破損セーブに戻せる一時ファイルがあっても、戻さず、保存も拒否されて中身を変えないことを確かめます]
#   処理: [
#     1: 本体が無く、退避ファイルと書き終えた一時ファイルがあるセーブを作ります
#     2: 読込がcorruptを返し、保存が保留で拒否されることを確かめます。フォルダの中身が変わらないことも確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_broken_save_with_temp_file_is_refused_without_writing(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    save_root.mkdir()
    build = run_probe("build", {"save_root": str(save_root), "name": "source"}, save_root, tmp_path)
    assert build == {"ok": True, "failures": []}, build
    body_3 = (save_root / "source" / "state.json").read_bytes()
    body_2 = (save_root / "source" / "backups" / "state.1.json").read_bytes()
    folder = save_root / "broken"
    write_profile_state(folder, None, generation1=body_2, pending=body_3)
    (folder / "state.json.broken").write_bytes(b"{broken")
    before = folder_snapshot(folder)
    result = run_probe("refuse", {"save_root": str(save_root), "cases": [{"name": "broken"}]}, save_root, tmp_path)
    assert result == {"ok": True, "failures": []}, result
    assert folder_snapshot(folder) == before


# {
#   責務: [test_items_and_settings_recover_from_complete_temp_file: 所持品と設定の本体が消えた時、書き終えた一時ファイルから戻り、途中までの一時ファイルでは戻さないことを確かめます]
#   処理: [
#     1: 完全な一時ファイルがあるケースと途中までのケースを、所持品と設定それぞれ作ります
#     2: probeで読み、完全な方は内容が戻り一時ファイルが消えていること、途中の方は戻らず一時ファイルが残ることを確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_items_and_settings_recover_from_complete_temp_file(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    save_root.mkdir()
    items_doc = {"schema_version": 1, "items": {"potion": 2}}
    settings_doc = {"volume": 40, "screen": "fullscreen"}
    items_bytes = json.dumps(items_doc).encode("utf-8")
    settings_bytes = json.dumps(settings_doc).encode("utf-8")
    cases = []
    for case_id, complete in [("complete", True), ("partial", False)]:
        profile = save_root / case_id
        (profile / "items").mkdir(parents=True)
        pending_items = items_bytes if complete else items_bytes[: len(items_bytes) // 2]
        (profile / "items" / f".items.json.{TOKEN}.tmp").write_bytes(pending_items)
        settings_dir = tmp_path / case_id
        settings_dir.mkdir()
        pending_settings = settings_bytes if complete else settings_bytes[: len(settings_bytes) // 2]
        (settings_dir / f".settings.json.{TOKEN}.tmp").write_bytes(pending_settings)
        cases.append(
            {
                "id": case_id,
                "profile": str(profile),
                "settings": str(settings_dir / "settings.json"),
            }
        )
    result = run_probe("docs", {"save_root": str(save_root), "cases": cases}, save_root, tmp_path)
    assert result["ok"], result
    complete, partial = result["results"]
    assert complete["items_ok"] is True and complete["items"] == items_doc, complete
    assert complete["settings_ok"] is True and complete["settings"] == {
        "volume": 40,
        "screen": "fullscreen",
        "keys": DEFAULT_KEYS,
    }, complete
    assert (save_root / "complete" / "items" / "items.json").exists()
    assert not (save_root / "complete" / "items" / f".items.json.{TOKEN}.tmp").exists()
    assert (tmp_path / "complete" / "settings.json").exists()
    assert not (tmp_path / "complete" / f".settings.json.{TOKEN}.tmp").exists()
    assert partial["items_ok"] is False and partial["items_error"] == "missing_items", partial
    assert partial["settings_ok"] is False and partial["settings"] == {
        "volume": 100,
        "screen": "window",
        "keys": DEFAULT_KEYS,
    }, partial
    assert not (save_root / "partial" / "items" / "items.json").exists()
    assert (save_root / "partial" / "items" / f".items.json.{TOKEN}.tmp").exists()
    assert (tmp_path / "partial" / f".settings.json.{TOKEN}.tmp").exists()


# {
#   責務: [test_forced_kill_during_save_leaves_readable_save: 保存を繰り返すprobeを6回、時間を変えて強制終了し、毎回新しいプロセスで読めることを確かめます]
#   処理: [
#     1: 保存の開始の合図が出てから、時間を変えて強制終了します
#     2: 新しいプロセスで読み、番号が完了の合図の最後の番号以上で、開始の最後の番号以下であることを確かめます。続けて次の保存も成功することを確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_forced_kill_during_save_leaves_readable_save(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    save_root.mkdir()
    # 少しずつ違う時間で止めて、保存の途中の位置を変えます。
    delays = [0.0, 0.015, 0.05, 0.11, 0.23, 0.4]
    for index, delay in enumerate(delays, start=1):
        name = f"kill{index}"
        process = start_writer(save_root, tmp_path, index, name)
        try:
            wait_until_started(tmp_path / f"progress-{index}.txt", timeout=30)
            time.sleep(delay)
        finally:
            process.kill()
            process.wait(timeout=10)
        started, done = read_progress(tmp_path / f"progress-{index}.txt")
        assert started >= 1
        verify = run_probe(
            "verify",
            {"save_root": str(save_root), "name": name, "next_seq": 900000 + index},
            save_root,
            tmp_path,
        )
        assert verify["ok"], verify
        # 最初の保存の途中で止まった時は本体が無く、読んだ番号は0です。完了の合図の番号以上、開始の番号以下が約束です。
        assert done <= verify["seen"] <= started, (index, delay, done, verify["seen"], started)


# {
#   責務: [test_recovery_walk_and_continue_keeps_position: 壊れたセーブから復旧し、歩いて保存し、別プロセスで続きから始めても位置が保たれ、整合性検査のerrorが0件であることを確かめます]
#   処理: [
#     1: 実フィールドで保存を3回（初回と歩いた後2回）行い、本体を壊します
#     2: 実タイトルで復旧し、直前の世代の位置へ戻ったことを確かめ、1歩動いて保存します
#     3: 別プロセスでつづきからを行い、保存した位置へ戻ったことを確かめます。最後に整合性検査を実行し、errorが0件で終了コード0であることを確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_recovery_walk_and_continue_keeps_position(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    save_root.mkdir()
    walked = run_probe("walk", {"save_root": str(save_root), "name": "trip"}, save_root, tmp_path)
    assert walked["ok"], walked
    saved = walked["saved"]
    assert len(saved) == 3
    profile = save_root / "trip"
    assert (profile / "backups" / "state.1.json").exists()
    # 本体を壊します。直前の世代（歩いた後の1回目の保存）が復旧の候補になります。
    (profile / "state.json").write_text("{broken", encoding="utf-8")
    recovered = run_probe("recover", {"save_root": str(save_root), "name": "trip"}, save_root, tmp_path)
    assert recovered["ok"], recovered
    assert recovered["opened"] == saved[1]
    assert recovered["saved"] is True
    assert recovered["profile_name"] == "trip"
    assert (profile / "state.json.broken").read_text(encoding="utf-8") == "{broken"
    continued = run_probe("continue", {"save_root": str(save_root), "name": "trip"}, save_root, tmp_path)
    assert continued["ok"], continued
    assert continued["opened"] == recovered["after_step"]
    assert continued["profile_name"] == "trip"
    inspected = subprocess.run(
        [
            str(GODOT),
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "--script",
            "res://tests/run_save_inspector.gd",
            "--",
            "--save=trip",
            "--save-root=" + save_root.as_posix(),
        ],
        cwd=tmp_path,
        env=godot_environment(save_root, tmp_path / "settings.json"),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=120,
        check=False,
    )
    report = None
    for line in inspected.stdout.splitlines():
        if line.startswith("KADOKA_SAVE_CHECK_RESULT="):
            report = json.loads(line[len("KADOKA_SAVE_CHECK_RESULT=") :])
    assert inspected.returncode == 0, inspected.stderr
    assert report is not None and report["counts"]["error"] == 0, report


# {
#   責務: [restore_case: probeの restore 区分に渡す1件のケースを作ります]
#   処理: [1: 名前・本体・一時ファイル・前の内容のファイル・restoreの有無を、probeが読む形の辞書にまとめます]
#   引数: [
#     case_id: ケースの名前（str）
#     path: 本体のパス（Path）
#     temporary: 新しい内容の一時ファイルのパス（Path）
#     previous_file: 前の内容を入れたファイルのパス（Path）
#     restore: restore_previousを呼ぶか（bool）
#   ]
#   戻り値: [result: probeへ渡すケース（dict）]
# }
def restore_case(case_id: str, path: Path, temporary: Path, previous_file: Path, restore: bool = True) -> dict:
    return {
        "id": case_id,
        "path": str(path),
        "temporary": str(temporary),
        "previous_file": str(previous_file),
        "restore": restore,
    }


# {
#   責務: [test_restore_previous_puts_old_bytes_back_and_removes_new_temp: 本体が無く新しい内容の一時ファイルがある時、前の内容が本体に戻り、新しい内容の一時ファイルが消えることを確かめます]
#   処理: [
#     1: 前の内容のファイルと新しい内容の一時ファイルを作ります。本体は作りません
#     2: restore_previousと、その後のrecover_interrupted・read_objectを実行します。戻り値は真で、本体は前の内容と同じバイト列であることを確かめます
#     3: 一時ファイルが0件で、読込も前の内容のままであることを確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_restore_previous_puts_old_bytes_back_and_removes_new_temp(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    folder = save_root / "restore"
    folder.mkdir(parents=True)
    previous = json.dumps({"schema_version": 1, "seq": 2}).encode("utf-8")
    pending = json.dumps({"schema_version": 1, "seq": 3}).encode("utf-8")
    previous_file = tmp_path / "previous.json"
    previous_file.write_bytes(previous)
    temporary = folder / f".state.json.{TOKEN}.tmp"
    temporary.write_bytes(pending)
    path = folder / "state.json"
    result = run_probe("restore", {"cases": [restore_case("missing", path, temporary, previous_file)]}, save_root, tmp_path)
    assert result["ok"], result
    case = result["results"][0]
    assert case["restored"] is True and case["recovered"] is False and case["read_ok"] is True, case
    assert case["value"]["seq"] == 2, case
    assert path.read_bytes() == previous
    assert sorted(item.name for item in folder.iterdir()) == ["state.json"]


# {
#   責務: [test_restore_previous_keeps_old_bytes_when_body_cannot_be_moved_back: 本体の名前のフォルダがあって移せない時は前の内容を一時ファイルに残し、フォルダを消した後の読込で前の内容に戻ることを確かめます]
#   処理: [
#     1: 本体の名前のフォルダを作り、新しい内容の一時ファイルと前の内容のファイルを用意します
#     2: restore_previousを実行し、戻り値は真で、前の内容の一時ファイルだけが残り新しい内容は残らないことを確かめます
#     3: フォルダを消してから読込だけを実行し、前の内容に戻ることを確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_restore_previous_keeps_old_bytes_when_body_cannot_be_moved_back(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    folder = save_root / "blocked"
    folder.mkdir(parents=True)
    previous = json.dumps({"schema_version": 1, "seq": 2}).encode("utf-8")
    pending = json.dumps({"schema_version": 1, "seq": 3}).encode("utf-8")
    previous_file = tmp_path / "previous.json"
    previous_file.write_bytes(previous)
    temporary = folder / f".state.json.{TOKEN}.tmp"
    temporary.write_bytes(pending)
    path = folder / "state.json"
    path.mkdir()
    first = run_probe("restore", {"cases": [restore_case("blocked", path, temporary, previous_file)]}, save_root, tmp_path)
    assert first["ok"], first
    case = first["results"][0]
    assert case["restored"] is True and case["recovered"] is False and case["read_ok"] is False, case
    assert path.is_dir()
    assert not temporary.exists()
    kept = sorted(folder.glob(".state.json.*.tmp"))
    assert len(kept) == 1 and kept[0].read_bytes() == previous
    path.rmdir()
    second = run_probe(
        "restore",
        {"cases": [restore_case("blocked", path, temporary, previous_file, restore=False)]},
        save_root,
        tmp_path,
    )
    assert second["ok"], second
    recovered = second["results"][0]
    assert recovered["recovered"] is True and recovered["read_ok"] is True, recovered
    assert recovered["value"]["seq"] == 2, recovered
    assert path.read_bytes() == previous
    assert sorted(item.name for item in folder.iterdir()) == ["state.json"]


# {
#   責務: [test_restore_previous_refuses_without_touching_when_old_bytes_cannot_be_written: 前の内容を書けない時は偽を返し、新しい内容の一時ファイルを消さずに残すことを確かめます]
#   処理: [
#     1: 本体のフォルダが無い場所を指定し、新しい内容の一時ファイルは別のフォルダに置きます
#     2: restore_previousを実行し、戻り値が偽で、本体が作られず、一時ファイルが残ることを確かめます
#   ]
#   引数: [tmp_path: 実セーブと分離した一時フォルダ（Path）]
#   戻り値: [result: なし]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
def test_restore_previous_refuses_without_touching_when_old_bytes_cannot_be_written(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    save_root.mkdir()
    pending_folder = tmp_path / "pending"
    pending_folder.mkdir()
    pending = json.dumps({"schema_version": 1, "seq": 3}).encode("utf-8")
    temporary = pending_folder / f".state.json.{TOKEN}.tmp"
    temporary.write_bytes(pending)
    previous_file = tmp_path / "previous.json"
    previous_file.write_bytes(json.dumps({"schema_version": 1, "seq": 2}).encode("utf-8"))
    path = save_root / "missing_folder" / "state.json"
    result = run_probe("restore", {"cases": [restore_case("unwritable", path, temporary, previous_file)]}, save_root, tmp_path)
    assert result["ok"], result
    case = result["results"][0]
    assert case["restored"] is False and case["recovered"] is False and case["read_ok"] is False, case
    assert temporary.read_bytes() == pending
    assert sorted(item.name for item in pending_folder.iterdir()) == [temporary.name]
    assert not (save_root / "missing_folder").exists()


# {
#   責務: [test_blocked_recovery_is_reported_and_keeps_pending_updates: 本体へ戻せないセーブを未作成と扱わないことを検査します]
#   処理: [1: probeのblocked区分を実行します。権限を無視できるrootでは障害を作れないため飛ばします]
#   引数: [tmp_path: 作業用フォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
@pytest.mark.skipif(not GODOT, reason=SKIP_REASON)
@pytest.mark.skipif(getattr(os, "geteuid", lambda: 1)() == 0, reason="rootは書込み権限の制限を受けません。")
def test_blocked_recovery_is_reported_and_keeps_pending_updates(tmp_path: Path) -> None:
    save_root = tmp_path / "saves"
    save_root.mkdir()
    result = run_probe("blocked", {"save_root": str(save_root), "name": "held", "token": TOKEN}, save_root, tmp_path)
    assert result == {"ok": True, "failures": []}, result
