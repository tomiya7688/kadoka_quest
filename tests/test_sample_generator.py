"""サンプルデータ生成器の既定・--check・--overwriteの約束を、一時フォルダだけで検査します。"""

# {
#   責務: [test_sample_generator: 生成器が正規dataへ書かず、既存ファイルを壊さず、--checkは何も書かず、--overwriteは指定分だけを書くことを検査します]
#   フィールド: [
#     ROOT: リポジトリのルート（Path）
#     IMPL_PATH: 生成器の実装ファイル（Path）
#   ]
# }
from __future__ import annotations

import hashlib
import importlib.util
import json
import shutil
from pathlib import Path
from types import ModuleType

import pytest


ROOT = Path(__file__).resolve().parents[1]
IMPL_PATH = ROOT / "tools" / "sample-data" / "script" / "_generate_sample_data_impl.py"


# {
#   責務: [load_generator: 生成器の実装を読み込み、出力先DATAを指定された一時フォルダへ差し替えます]
#   処理: [1: 実装ファイルを別名のモジュールとして読み込み、DATAへ出力先を設定します]
#   引数: [
#     data_dir: 出力先とする一時フォルダ（Path）
#   ]
#   戻り値: [result: 出力先を差し替えた生成器のモジュール（ModuleType）]
# }
def load_generator(data_dir: Path) -> ModuleType:
    spec = importlib.util.spec_from_file_location("kadoka_sample_generator_under_test", IMPL_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.DATA = data_dir
    return module


# {
#   責務: [snapshot: フォルダ内の全ファイルの中身をバイト単位で記録します]
#   処理: [1: 配下の全ファイルを走査し、相対パス（/区切り）と中身の対応を作ります]
#   引数: [
#     root: 記録するフォルダ（Path）
#   ]
#   戻り値: [result: 相対パスから中身のバイト列への辞書（dict[str, bytes]）]
# }
def snapshot(root: Path) -> dict[str, bytes]:
    if not root.exists():
        return {}
    return {path.relative_to(root).as_posix(): path.read_bytes() for path in sorted(root.rglob("*")) if path.is_file()}


# {
#   責務: [sha256_of: ファイル1件の中身のSHA256を返します]
#   処理: [1: バイト列全体のSHA256を計算します]
#   引数: [
#     path: 対象のファイル（Path）
#   ]
#   戻り値: [result: 16進数のSHA256文字列（str）]
# }
def sha256_of(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


# {
#   責務: [write_reformatted: 値は同じまま、インデント・改行・BOMだけ変えたJSONを書きます]
#   処理: [1: indent=4、CRLF、UTF-8 BOM付きで保存します]
#   引数: [
#     path: 書き込み先（Path）
#     value: 保存するJSON値（dict）
#   ]
#   戻り値: [result: なし（None）]
# }
def write_reformatted(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(value, ensure_ascii=False, indent=4).replace("\n", "\r\n")
    path.write_bytes(("\ufeff" + text + "\r\n").encode("utf-8"))


# {
#   責務: [read_json: 指定JSONを値として読みます]
#   処理: [1: utf-8-sigで読み、JSON値へ変換します]
#   引数: [
#     path: 読むファイル（Path）
#   ]
#   戻り値: [result: 読み込んだJSON値（object）]
# }
def read_json(path: Path) -> object:
    return json.loads(path.read_text(encoding="utf-8-sig"))


# {
#   責務: [test_empty_output_creates_every_document: 空の出力先では生成器の全ファイルが作られ、値が一致することを検査します]
#   処理: [1: 空の一時フォルダへ既定の実行をし、全ファイルの値を生成器の内容と比べます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#     capsys: 標準出力の取得口（pytest.CaptureFixture[str]）
#   ]
#   戻り値: [result: なし（None）。不一致や未作成があれば失敗します]
# }
def test_empty_output_creates_every_document(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)
    documents = generator.build_documents()

    assert generator.main([]) == 0

    for relative, value in documents.items():
        assert read_json(out / relative) == value, relative
    assert len(snapshot(out)) == len(documents)
    assert f"作成: {len(documents)}件、飛ばし（既存）: 0件" in capsys.readouterr().out


# {
#   責務: [test_legacy_main_call_without_arguments_still_creates: 引数なしのmain()呼出しが従来どおり空の出力先を作ることを検査します]
#   処理: [1: 引数なしでmain()を呼び、終了コード0と作成済みファイル数を確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#   ]
#   戻り値: [result: なし（None）。失敗があれば失敗します]
# }
def test_legacy_main_call_without_arguments_still_creates(tmp_path: Path) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)

    assert generator.main() == 0
    assert len(snapshot(out)) == len(generator.build_documents())


# {
#   責務: [test_default_run_keeps_existing_bytes: 既にあるファイルは中身を変えた状態でも既定の実行でバイト単位で変わらないことを検査します]
#   処理: [1: 1件を別の値で置いてから既定の実行をし、そのファイルの中身と飛ばし数を確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#     capsys: 標準出力の取得口（pytest.CaptureFixture[str]）
#   ]
#   戻り値: [result: なし（None）。既存ファイルが変わったら失敗します]
# }
def test_default_run_keeps_existing_bytes(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)
    documents = generator.build_documents()
    existing = "skills/skills.json"
    altered = b'{"schema_version": 0, "skills": []}\r\n'
    (out / "skills").mkdir(parents=True)
    (out / existing).write_bytes(altered)

    assert generator.main([]) == 0

    assert (out / existing).read_bytes() == altered
    assert len(snapshot(out)) == len(documents)
    assert "作成: " + str(len(documents) - 1) + "件、飛ばし（既存）: 1件" in capsys.readouterr().out


# {
#   責務: [test_check_lists_value_differences_only: --checkが値の違い・無いファイル・壊れたJSONだけを一覧にし、整形だけの差を数えず、何も書かないことを検査します]
#   処理: [1: 全件を書いてから、整形だけ変えたもの・値を変えたもの・削除したもの・壊したものを用意し、--checkの出力と終了コードとフォルダ不変を確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#     capsys: 標準出力の取得口（pytest.CaptureFixture[str]）
#   ]
#   戻り値: [result: なし（None）。一覧や終了コードが想定と違えば失敗します]
# }
def test_check_lists_value_differences_only(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)
    documents = generator.build_documents()
    keys = list(documents)
    for relative, value in documents.items():
        generator.write(out / relative, value)

    reformatted = keys[1]
    changed = keys[2]
    missing = keys[3]
    broken = keys[4]
    write_reformatted(out / reformatted, documents[reformatted])
    generator.write(out / changed, {**read_json(out / changed), "test_marker": 1})
    (out / missing).unlink()
    (out / broken).write_text("{ 壊れている", encoding="utf-8")

    before = snapshot(out)
    code = generator.main(["--check"])
    printed = capsys.readouterr().out

    assert code == 1
    assert snapshot(out) == before
    assert f"値が違う: {changed}" in printed
    assert f"無い: {missing}" in printed
    assert f"JSONが壊れている: {broken}" in printed
    assert reformatted not in printed
    assert "違い: 3件" in printed


# {
#   責務: [test_check_passes_when_only_format_differs: 値が同じで整形や改行だけ違う場合に--checkが成功することを検査します]
#   処理: [1: 全件を整形だけ変えて書き、--checkの終了コードが0で違い0件と出ることを確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#     capsys: 標準出力の取得口（pytest.CaptureFixture[str]）
#   ]
#   戻り値: [result: なし（None）。違いとして数えられたら失敗します]
# }
def test_check_passes_when_only_format_differs(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)
    for relative, value in generator.build_documents().items():
        write_reformatted(out / relative, value)

    assert generator.main(["--check"]) == 0
    assert "違い: 0件" in capsys.readouterr().out


# {
#   責務: [test_check_on_empty_output_reports_all_missing_and_writes_nothing: 空の出力先で--checkが全件を無いとして報告し、何も作らないことを検査します]
#   処理: [1: 空の一時フォルダで--checkを実行し、終了コードと出力フォルダが空のままであることを確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#   ]
#   戻り値: [result: なし（None）。違う結果なら失敗します]
# }
def test_check_on_empty_output_reports_all_missing_and_writes_nothing(tmp_path: Path) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)

    assert generator.main(["--check"]) == 1
    assert snapshot(out) == {}


# {
#   責務: [test_overwrite_writes_only_requested_files: --overwriteが指定したファイルだけを書き、区切りの\を/として受けることを検査します]
#   処理: [1: 全件を別の値で置き、2件だけを指定して書き直し、指定分だけ戻ったことと他が不変なことを確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#   ]
#   戻り値: [result: なし（None）。指定外が変わったり指定分が戻らなければ失敗します]
# }
def test_overwrite_writes_only_requested_files(tmp_path: Path) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)
    documents = generator.build_documents()
    keys = list(documents)
    for relative in documents:
        write_reformatted(out / relative, {"schema_version": 0})
    before = snapshot(out)
    first = keys[0]
    second = next(key for key in keys if key.startswith("species/") and key.endswith("/stats.json"))

    assert generator.main(["--overwrite", first, second.replace("/", "\\")]) == 0

    after = snapshot(out)
    for relative in keys:
        if relative in (first, second):
            assert read_json(out / relative) == documents[relative], relative
        else:
            assert after[relative] == before[relative], relative


# {
#   責務: [test_overwrite_unknown_path_writes_nothing: --overwriteに知らないパスが1つでもあれば何も書かずに終了コード2になることを検査します]
#   処理: [1: 既存のパスと知らないパスを混ぜて指定し、終了コード2と出力フォルダ不変を確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#     capsys: 標準出力と標準エラーの取得口（pytest.CaptureFixture[str]）
#   ]
#   戻り値: [result: なし（None）。書き込みや終了コードが違えば失敗します]
# }
def test_overwrite_unknown_path_writes_nothing(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)
    documents = generator.build_documents()
    for relative in documents:
        write_reformatted(out / relative, {"schema_version": 0})
    before = snapshot(out)

    assert generator.main(["--overwrite", "skills/skills.json", "species/no_such_species/stats.json"]) == 2

    assert snapshot(out) == before
    assert "知らないパスです" in capsys.readouterr().err


# {
#   責務: [test_overwrite_with_check_is_rejected: --checkと--overwriteの同時指定が拒否され、何も書かれないことを検査します]
#   処理: [1: 両方を指定してmain()を呼び、終了コード2の終了と出力フォルダ不変を確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#   ]
#   戻り値: [result: なし（None）。拒否されなければ失敗します]
# }
def test_overwrite_with_check_is_rejected(tmp_path: Path) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)

    with pytest.raises(SystemExit) as raised:
        generator.main(["--check", "--overwrite", "skills/skills.json"])

    assert raised.value.code == 2
    assert snapshot(out) == {}


# {
#   責務: [test_default_run_on_copy_of_real_data_keeps_every_existing_hash: 本物のdataの複製に既定の実行をしても既存ファイルのSHA256が変わらないことを検査します]
#   処理: [1: dataを一時フォルダへ複製し、既定の実行の前後で既存ファイルのSHA256を比べます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#   ]
#   戻り値: [result: なし（None）。1件でも変わったら失敗します]
# }
def test_default_run_on_copy_of_real_data_keeps_every_existing_hash(tmp_path: Path) -> None:
    copied = tmp_path / "data"
    shutil.copytree(ROOT / "data", copied)
    before = {path.relative_to(copied).as_posix(): sha256_of(path) for path in copied.rglob("*") if path.is_file()}
    generator = load_generator(copied)

    assert generator.main([]) == 0

    after = {path.relative_to(copied).as_posix(): sha256_of(path) for path in copied.rglob("*") if path.is_file()}
    changed = [relative for relative in before if after.get(relative) != before[relative]]
    assert changed == []


# {
#   責務: [test_overwrite_one_species_changes_only_its_stats: 1種族の能力値を変えた時、--checkが1件だけを示し、--overwriteがそのstats.jsonだけを書くことを検査します]
#   処理: [1: 全件を生成し、1種族のfinalを変えた生成器で--checkの1件を確かめてから、そのstats.jsonだけを書き直して他のバイト不変を確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#     capsys: 標準出力の取得口（pytest.CaptureFixture[str]）
#   ]
#   戻り値: [result: なし（None）。想定と違えば失敗します]
# }
def test_overwrite_one_species_changes_only_its_stats(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    out = tmp_path / "generated"
    load_generator(out).main([])

    generator = load_generator(out)
    species_id = next(iter(generator.SPECIES))
    relative = f"species/{species_id}/stats.json"
    generator.SPECIES[species_id]["final"] = [value + 1 for value in generator.SPECIES[species_id]["final"]]
    expected = generator.build_documents()[relative]

    assert generator.main(["--check"]) == 1
    printed = capsys.readouterr().out
    assert [line for line in printed.splitlines() if line.startswith("値が違う")] == [f"値が違う: {relative}"]
    assert "違い: 1件" in printed

    before = snapshot(out)
    assert generator.main(["--overwrite", relative]) == 0
    after = snapshot(out)

    assert read_json(out / relative) == expected
    assert after[relative] != before[relative]
    assert {key: value for key, value in after.items() if key != relative} == {
        key: value for key, value in before.items() if key != relative
    }
    assert generator.main(["--check"]) == 0


# {
#   責務: [test_check_reports_bool_for_number_as_difference: 真偽値と数値の取り違えを--checkが値の違いとして出すことを検査します]
#   処理: [1: 全件を生成し、schema_versionを真偽値にしたファイルと入れ子の数値1つを真偽値にしたファイルを作り、--checkの出力を確かめます]
#   引数: [
#     tmp_path: pytestの一時フォルダ（Path）
#     capsys: 標準出力の取得口（pytest.CaptureFixture[str]）
#   ]
#   戻り値: [result: なし（None）。両方が「値が違う」と出なければ失敗します]
# }
def test_check_reports_bool_for_number_as_difference(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    out = tmp_path / "generated"
    generator = load_generator(out)
    documents = generator.build_documents()
    for relative, value in documents.items():
        generator.write(out / relative, value)
    keys = list(documents)
    top_level = keys[1]
    nested = next(key for key in keys if key.startswith("species/") and key.endswith("/stats.json"))

    generator.write(out / top_level, {**read_json(out / top_level), "schema_version": True})
    stats = read_json(out / nested)
    level = next(iter(stats["levels"]))
    stat = next(iter(stats["levels"][level]))
    stats["levels"][level][stat] = True
    generator.write(out / nested, stats)

    assert generator.main(["--check"]) == 1
    printed = capsys.readouterr().out
    assert f"値が違う: {top_level}" in printed
    assert f"値が違う: {nested}" in printed
    assert "違い: 2件" in printed
