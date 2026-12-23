"""GDScriptセーブ整合性検査を実Godotで検査します。検査内容の表の各行・終了コード・並び順・非破壊を確かめます。"""

# {
#   責務: [test_gdscript_save_inspector: セーブ整合性検査の種類・重さ・参照切れ・並び順・終了コード0/1/2・検査前後のファイル不変を、実Godotの入口で検査します]
#   フィールド: []
# }
from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
RESULT_PREFIX = "KADOKA_SAVE_CHECK_RESULT="
# 一時ファイルの置き場所。KADOKA_TEST_TMPが無ければOSの一時フォルダを使い、絶対パスに直します。
TMP_BASE = Path(os.environ.get("KADOKA_TEST_TMP") or tempfile.gettempdir()).resolve()
ALIVE_A = "monster_aaaaaa"
ALIVE_B = "monster_bbbbbb"
MISSING_TYPE = "missing"
CORRUPT = "corrupt"
BROKEN = "broken_reference"
ERROR = "error"
WARNING = "warning"


# {
#   責務: [write_json: JSONの文書を、フォルダを作ってから書き込みます（テスト用のフィクスチャ作成）]
#   処理: [1: 親フォルダを作り、UTF-8のJSONとして書きます]
#   引数: [
#     path: 書込み先（Path）
#     value: 書く値（object）
#   ]
#   戻り値: [result: なし（None）]
# }
def write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding="utf-8")


# {
#   責務: [normal_state: 正しいstate.jsonの内容を作ります（現在地・手持ち2体・HPの記録）]
#   処理: [1: state.jsonの既定形式（schema_version 1）で、手持ちの2体とparty_resourcesを入れます]
#   引数: []
#   戻り値: [result: state.jsonの辞書（dict）]
# }
def normal_state() -> dict:
    return {
        "schema_version": 1,
        "map_id": "starting_town",
        "player": {"x": 18, "y": 14, "direction": "front"},
        "revive_point": {"map_id": "starting_town", "x": 18, "y": 11, "name": "はじまりの街の教会"},
        "current_party": [ALIVE_A, ALIVE_B],
        "flags": {"story_complete": False, "ghost_entrance_open": False},
        "party_resources": {ALIVE_A: {"hp": 10, "mp": 0}},
    }


# {
#   責務: [normal_monster: 個体のmonster.jsonの内容を作ります（monsters.create_recordと同じ形）]
#   処理: [1: 指定のIDと種族から、schema_version 1の個体辞書を作ります]
#   引数: [
#     folder_id: 個体フォルダ名＝個体ID（str）
#     species: 種族ID（str）
#   ]
#   戻り値: [result: monster.jsonの辞書（dict）]
# }
def normal_monster(folder_id: str, species: str = "ball_slime") -> dict:
    return {
        "schema_version": 1,
        "id": folder_id,
        "species_id": species,
        "name": "テスト個体",
        "level": 1,
        "experience": 0,
        "plus_choices": [],
        "equipment_id": None,
        "source": "starter",
    }


# {
#   責務: [normal_ai: 個体のai.jsonの内容を作ります（default_aiと同じ形）]
#   処理: [1: 既定のAI（normal・balanced）の辞書を作ります]
#   引数: []
#   戻り値: [result: ai.jsonの辞書（dict）]
# }
def normal_ai() -> dict:
    return {
        "schema_version": 1,
        "profile": "normal",
        "tactic": "balanced",
        "weights": {"damage": 0.5, "survival": 0.5, "support": 0.5, "mp_care": 0.5},
        "kind_preferences": {},
        "action_preferences": {},
        "context_preferences": {},
        "context_actions": {},
        "battles": 0,
        "actions": 0,
    }


# {
#   責務: [normal_items: 正しいitems.jsonの内容を作ります（所持品と取得済みイベント）]
#   処理: [1: 所持数を持つ所持品と、実在するイベントの取得済み記録を入れます]
#   引数: []
#   戻り値: [result: items.jsonの辞書（dict）]
# }
def normal_items() -> dict:
    return {
        "schema_version": 1,
        "items": {"herb": 1},
        "claimed_events": {"greenwood/orange_tree": True},
        "gold": 0,
    }


# {
#   責務: [make_normal_save: 正しいセーブ1件を作ります（state・items・手持ち2体の個体フォルダ）]
#   処理: [
#     1: state.json・items/items.json・2体分のmonster.json/ai.jsonを書きます
#   ]
#   引数: [save: セーブのフォルダ（Path）]
#   戻り値: [result: なし（None）]
# }
def make_normal_save(save: Path) -> None:
    write_json(save / "state.json", normal_state())
    write_json(save / "items" / "items.json", normal_items())
    for folder_id in (ALIVE_A, ALIVE_B):
        write_json(save / "monsters" / folder_id / "monster.json", normal_monster(folder_id))
        write_json(save / "monsters" / folder_id / "ai.json", normal_ai())


# {
#   責務: [make_link: ファイルのシンボリックリンクを作ります。権限が無くて作れない環境では、そのテストをskipします]
#   処理: [
#     1: linkからtargetへのシンボリックリンクを作ります
#     2: OSErrorになったら、理由を付けてテストをskipします
#   ]
#   引数: [
#     link: 作るリンクのパス（Path）
#     target: リンク先のファイル（Path）
#     test: skipするテストのインスタンス（unittest.TestCase）
#   ]
#   戻り値: [result: なし（None）]
# }
def make_link(link: Path, target: Path, test: unittest.TestCase) -> None:
    try:
        os.symlink(target, link)
    except OSError as error:
        test.skipTest(f"シンボリックリンクを作れないためskipします: {error}")


# {
#   責務: [tree_snapshot: セーブのフォルダ内の全ファイル・フォルダの名前と内容を、比較できる形で取ります]
#   処理: [1: 全エントリを相対パス順に並べ、ファイルは内容のバイト列、フォルダは印をつけて辞書にします]
#   引数: [root: 対象フォルダ（Path）]
#   戻り値: [result: 相対パスから内容への辞書（dict）]
# }
def tree_snapshot(root: Path) -> dict:
    snapshot: dict = {}
    for path in sorted(root.rglob("*")):
        key = path.relative_to(root).as_posix()
        snapshot[key] = path.read_bytes() if path.is_file() else "<dir>"
    return snapshot


# {
#   責務: [run_inspector: 実Godotの検査入口を1回起動し、終了コード・結果JSON・標準エラーを返します]
#   処理: [
#     1: 保存先とセーブ名を--save-root・--saveで渡し、headlessで起動します
#     2: 結果行（接頭辞つき）があればJSONとして読みます
#   ]
#   引数: [
#     save_root: セーブの保存先（Path）
#     save_name: セーブ名（str）。Noneなら--saveを付けません
#     content_root: 内容の基準（Path）。Noneなら既定の基準を使います
#   ]
#   戻り値: [result: 終了コード・結果辞書（無ければNone）・標準エラーを持つ辞書（dict）]
# }
def run_inspector(save_root: Path, save_name: str | None, content_root: Path | None = None) -> dict:
    arguments = ["--save-root=" + save_root.as_posix()]
    if save_name is not None:
        arguments.append("--save=" + save_name)
    # 内容の基準を差し替える時だけ環境変数を渡し、他は親の環境を引き継ぎます
    environment = None if content_root is None else dict(os.environ, KADOKA_CONTENT_ROOT=content_root.as_posix())
    completed = subprocess.run(
        [
            GODOT,
            "--headless",
            "--path",
            str(ROOT / "gdscript"),
            "--script",
            "res://tests/run_save_inspector.gd",
            "--",
            *arguments,
        ],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        env=environment,
        timeout=600,
    )
    report = None
    for line in completed.stdout.splitlines():
        if line.startswith(RESULT_PREFIX):
            report = json.loads(line[len(RESULT_PREFIX) :])
    return {"code": completed.returncode, "report": report, "stderr": completed.stderr}


# {
#   責務: [GDScriptSaveInspectorTests: セーブ整合性検査の表の各行・順序・終了コード・非破壊をGodotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real Godot save inspector check")
class GDScriptSaveInspectorTests(unittest.TestCase):
    # {
    #   責務: [setUp: 一時のセーブ保存先を用意し、テスト後に削除します]
    #   処理: [1: TMP_BASE配下に専用フォルダを作り、終了時に消す登録をします]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        TMP_BASE.mkdir(parents=True, exist_ok=True)
        self.base = Path(tempfile.mkdtemp(prefix="inspector-", dir=TMP_BASE))
        self.addCleanup(shutil.rmtree, self.base, True)
        self.save_root = self.base / "saves"
        self.save = self.save_root / "default"

    # {
    #   責務: [check: セーブを用意して検査し、期待する問題・終了コードになり、ファイルが変わらないことを確かめます]
    #   処理: [
    #     1: 正しいセーブを作り、arrangeで壊します
    #     2: 検査の前の内容を取り、検査を実行します
    #     3: 問題の(path, kind, severity)の一覧と終了コードを比べ、検査の後に内容が同じことを確かめます
    #   ]
    #   引数: [
    #     self: 処理対象インスタンス
    #     arrange: セーブを壊す関数（Path→None）
    #     expected: 期待する(path, kind, severity)の並び（list）
    #     expected_code: 期待する終了コード（int）
    #     content_root: 内容の基準（Path）。Noneなら既定の基準を使います
    #   ]
    #   戻り値: [result: 検査結果の辞書（dict）]
    # }
    def check(self, arrange, expected: list, expected_code: int, content_root: Path | None = None) -> dict:
        make_normal_save(self.save)
        if arrange is not None:
            arrange(self.save)
        before = tree_snapshot(self.save)
        result = run_inspector(self.save_root, "default", content_root)
        self.assertEqual(result["code"], expected_code, result["stderr"])
        self.assertIsNotNone(result["report"], result["stderr"])
        actual = [(item["path"], item["kind"], item["severity"]) for item in result["report"]["issues"]]
        self.assertEqual(actual, expected)
        self.assertEqual(tree_snapshot(self.save), before, "検査がセーブを変えました")
        return result["report"]

    # {
    #   責務: [test_normal_save_has_no_issues: 正しいセーブで問題0件、終了コード0になることを確かめます]
    #   処理: [1: 何も壊さずに検査し、ok・件数・終了コードを比べます]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_normal_save_has_no_issues(self) -> None:
        report = self.check(None, [], 0)
        self.assertTrue(report["ok"])
        self.assertEqual(report["counts"], {"error": 0, "warning": 0})

    # {
    #   責務: [test_state_version2_has_no_issues: 今の版（2）のセーブも問題0件で読めることを確かめます]
    #   処理: [
    #     1: 版2の本体（本編を終えた印を含む）を書いて検査し、問題0件・終了コード0を比べます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_state_version2_has_no_issues(self) -> None:
        # {
        #   責務: [version2: schema_versionを今の版（2）にしたstate.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: 正しい内容を作り、schema_versionを2にして、本編を終えた印を入れて書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def version2(save: Path) -> None:
            state = normal_state()
            state["schema_version"] = 2
            state["flags"]["story.main_complete"] = False
            write_json(save / "state.json", state)

        self.check(version2, [], 0)

    # {
    #   責務: [test_state_missing: state.jsonが無い時にmissing（error）が1件だけ出ることを確かめます]
    #   処理: [1: state.jsonを消して検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_state_missing(self) -> None:
        self.check(lambda save: (save / "state.json").unlink(), [("state.json", MISSING_TYPE, ERROR)], 1)

    # {
    #   責務: [test_state_corrupt: 途中で切れたstate.jsonがcorrupt（error）になることを確かめます]
    #   処理: [1: state.jsonを途中で切って検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_state_corrupt(self) -> None:
        # {
        #   責務: [cut: state.jsonを途中で切れた内容に書き換えます（arrange関数）]
        #   処理: [
        #     1: state.jsonを途中で切れたJSON文字列で上書きします
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def cut(save: Path) -> None:
            (save / "state.json").write_text('{"schema_version": 1, "map_id"', encoding="utf-8")

        self.check(cut, [("state.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_state_version0_is_unsupported: 版0のstate.jsonは未対応として、破損（error）になることを確かめます]
    #   処理: [1: schema_versionを0にして検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_state_version0_is_unsupported(self) -> None:
        # {
        #   責務: [version0: schema_versionを0にしたstate.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: 正しい内容を作り、schema_versionを0にして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def version0(save: Path) -> None:
            state = normal_state()
            state["schema_version"] = 0
            write_json(save / "state.json", state)

        self.check(version0, [("state.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_state_wrong_shape: 形が違うstate.jsonがcorrupt（error）になり、参照の検査をしないことを確かめます]
    #   処理: [1: schema_versionを今より新しい版（3）にして検査します。版2は今の版として読めるため対象外です]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_state_wrong_shape(self) -> None:
        # {
        #   責務: [unsupported: schema_versionを今より新しい値（3）にしたstate.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: 正しい内容を作り、schema_versionを3にして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def unsupported(save: Path) -> None:
            state = normal_state()
            state["schema_version"] = 3
            write_json(save / "state.json", state)

        self.check(unsupported, [("state.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_current_map_missing: 現在地のマップが無い時にbroken_reference（error）が1件出ることを確かめます]
    #   処理: [1: map_idを存在しないマップにして検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_current_map_missing(self) -> None:
        # {
        #   責務: [no_map: 存在しないマップIDを現在地にしたstate.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: map_idをno_such_mapにして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def no_map(save: Path) -> None:
            state = normal_state()
            state["map_id"] = "no_such_map"
            write_json(save / "state.json", state)

        self.check(no_map, [("state.json", BROKEN, ERROR)], 1)

    # {
    #   責務: [test_current_party_not_array: current_partyが配列でない時にcorrupt（error）が1件出ることを確かめます]
    #   処理: [1: current_partyを文字列にして検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_current_party_not_array(self) -> None:
        # {
        #   責務: [text_party: current_partyを配列でない文字列にしたstate.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: current_partyを文字列にして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def text_party(save: Path) -> None:
            state = normal_state()
            state["current_party"] = ALIVE_A
            write_json(save / "state.json", state)

        self.check(text_party, [("state.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_party_individual_missing: 手持ちの個体フォルダが無い時にbroken_reference（error）が1件出ることを確かめます]
    #   処理: [1: current_partyの1体を存在しないIDにして検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_party_individual_missing(self) -> None:
        # {
        #   責務: [ghost_member: 手持ちに存在しない個体IDを入れたstate.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: current_partyの2体目をmonster_zzzzzzにして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def ghost_member(save: Path) -> None:
            state = normal_state()
            state["current_party"] = [ALIVE_A, "monster_zzzzzz"]
            write_json(save / "state.json", state)

        self.check(ghost_member, [("state.json", BROKEN, ERROR)], 1)

    # {
    #   責務: [test_party_duplicate: 同じ個体が手持ちに2回ある時にcorrupt（error）が1件出ることを確かめます]
    #   処理: [1: current_partyに同じIDを2回入れて検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_party_duplicate(self) -> None:
        # {
        #   責務: [twice: 同じ個体を手持ちに2回入れたstate.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: current_partyを同じIDの2件にして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def twice(save: Path) -> None:
            state = normal_state()
            state["current_party"] = [ALIVE_A, ALIVE_A]
            write_json(save / "state.json", state)

        self.check(twice, [("state.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_party_resources_individual_missing: HPの記録の個体が無い時にbroken_reference（warning）が1件出て、終了コードは0になることを確かめます]
    #   処理: [1: party_resourcesに存在しない個体の記録を足して検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_party_resources_individual_missing(self) -> None:
        # {
        #   責務: [extra_record: 存在しない個体の記録をHPの記録に足したstate.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: party_resourcesにmonster_zzzzzzの記録を足して書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def extra_record(save: Path) -> None:
            state = normal_state()
            state["party_resources"]["monster_zzzzzz"] = {"hp": 1, "mp": 0}
            write_json(save / "state.json", state)

        report = self.check(extra_record, [("state.json", BROKEN, WARNING)], 0)
        self.assertTrue(report["ok"])

    # {
    #   責務: [test_items_corrupt: 所持数が負のitems.jsonがcorrupt（error）になることを確かめます]
    #   処理: [1: 所持数を-1にして検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_items_corrupt(self) -> None:
        # {
        #   責務: [negative: 所持数が負のitems.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: herbの所持数を-1にして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def negative(save: Path) -> None:
            items = normal_items()
            items["items"]["herb"] = -1
            write_json(save / "items" / "items.json", items)

        self.check(negative, [("items/items.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_items_missing: items.jsonが無い時にmissing（warning）が1件出て、終了コードは0になることを確かめます]
    #   処理: [1: items/items.jsonを消して検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_items_missing(self) -> None:
        # {
        #   責務: [remove: items/items.jsonを消します（arrange関数）]
        #   処理: [
        #     1: items/items.jsonを削除します
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def remove(save: Path) -> None:
            (save / "items" / "items.json").unlink()

        report = self.check(remove, [("items/items.json", MISSING_TYPE, WARNING)], 0)
        self.assertTrue(report["ok"])

    # {
    #   責務: [test_claimed_map_missing: 取得済みのマップが無い時にbroken_reference（warning）が1件出ることを確かめます]
    #   処理: [1: 存在しないマップの取得済み記録を入れて検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_claimed_map_missing(self) -> None:
        # {
        #   責務: [no_map: 存在しないマップの取得済み記録を入れたitems.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: claimed_eventsをno_such_map/orange_treeにして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def no_map(save: Path) -> None:
            items = normal_items()
            items["claimed_events"] = {"no_such_map/orange_tree": True}
            write_json(save / "items" / "items.json", items)

        self.check(no_map, [("items/items.json", BROKEN, WARNING)], 0)

    # {
    #   責務: [test_claimed_event_missing: マップはあるがイベントが無い取得済み記録がbroken_reference（warning）になることを確かめます]
    #   処理: [1: 存在しないイベントの取得済み記録を入れて検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_claimed_event_missing(self) -> None:
        # {
        #   責務: [no_event: マップはあるが存在しないイベントの取得済み記録を入れたitems.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: claimed_eventsをgreenwood/no_such_eventにして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def no_event(save: Path) -> None:
            items = normal_items()
            items["claimed_events"] = {"greenwood/no_such_event": True}
            write_json(save / "items" / "items.json", items)

        self.check(no_event, [("items/items.json", BROKEN, WARNING)], 0)

    # {
    #   責務: [test_monster_json_missing: 個体のmonster.jsonが無い時にmissing（error）が1件だけ出て、参照切れは出ないことを確かめます]
    #   処理: [1: 手持ちの1体のmonster.jsonを消して検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_monster_json_missing(self) -> None:
        # {
        #   責務: [remove: 手持ちの1体のmonster.jsonを消します（arrange関数）]
        #   処理: [
        #     1: monsters/monster_aaaaaa/monster.jsonを削除します
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def remove(save: Path) -> None:
            (save / "monsters" / ALIVE_A / "monster.json").unlink()

        self.check(remove, [(f"monsters/{ALIVE_A}/monster.json", MISSING_TYPE, ERROR)], 1)

    # {
    #   責務: [test_ai_json_missing: ai.jsonが無い個体はフォルダがあるため、missing（error）の1件だけになることを確かめます]
    #   処理: [1: 手持ちの1体のai.jsonを消して検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_ai_json_missing(self) -> None:
        # {
        #   責務: [remove: 手持ちの1体のai.jsonを消します（arrange関数）]
        #   処理: [
        #     1: monsters/monster_aaaaaa/ai.jsonを削除します
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def remove(save: Path) -> None:
            (save / "monsters" / ALIVE_A / "ai.json").unlink()

        self.check(remove, [(f"monsters/{ALIVE_A}/ai.json", MISSING_TYPE, ERROR)], 1)

    # {
    #   責務: [test_monster_json_corrupt: 壊れたmonster.jsonがcorrupt（error）になることを確かめます]
    #   処理: [1: monster.jsonを途中で切って検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_monster_json_corrupt(self) -> None:
        # {
        #   責務: [cut: 途中で切れたmonster.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: monster.jsonを途中で切れたJSON文字列で上書きします
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def cut(save: Path) -> None:
            (save / "monsters" / ALIVE_A / "monster.json").write_text('{"id": ', encoding="utf-8")

        self.check(cut, [(f"monsters/{ALIVE_A}/monster.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_ai_json_corrupt: 壊れたai.jsonがcorrupt（error）になることを確かめます]
    #   処理: [1: ai.jsonを途中で切って検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_ai_json_corrupt(self) -> None:
        # {
        #   責務: [cut: 途中で切れたai.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: ai.jsonを途中で切れたJSON文字列で上書きします
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def cut(save: Path) -> None:
            (save / "monsters" / ALIVE_A / "ai.json").write_text('{"schema_version": ', encoding="utf-8")

        self.check(cut, [(f"monsters/{ALIVE_A}/ai.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_monster_id_mismatch: monster.jsonのIDがフォルダ名と違う時にcorrupt（error）になることを確かめます]
    #   処理: [1: monster.jsonのidを別の値にして検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_monster_id_mismatch(self) -> None:
        # {
        #   責務: [other_id: フォルダ名と違うIDのmonster.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: monster.jsonのidをmonster_ccccccにして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def other_id(save: Path) -> None:
            write_json(save / "monsters" / ALIVE_A / "monster.json", normal_monster("monster_cccccc"))

        self.check(other_id, [(f"monsters/{ALIVE_A}/monster.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_species_missing: 個体の種族データが無い時にbroken_reference（error）になることを確かめます]
    #   処理: [1: monster.jsonの種族IDを存在しないものにして検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_species_missing(self) -> None:
        # {
        #   責務: [no_species: 存在しない種族IDのmonster.jsonを書きます（arrange関数）]
        #   処理: [
        #     1: species_idをno_such_speciesにして書きます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def no_species(save: Path) -> None:
            write_json(save / "monsters" / ALIVE_A / "monster.json", normal_monster(ALIVE_A, "no_such_species"))

        self.check(no_species, [(f"monsters/{ALIVE_A}/monster.json", BROKEN, ERROR)], 1)

    # {
    #   責務: [test_issues_are_sorted: 複数の問題が path・kind・detail の順に並ぶことと、件数・終了コード1を確かめます]
    #   処理: [
    #     1: items.jsonを壊し、ai.jsonを消し、手持ちの参照切れと取得済みの参照切れを作ります
    #     2: 期待する並び（path・kind・detailの昇順）と件数を比べます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_issues_are_sorted(self) -> None:
        # {
        #   責務: [many: 複数の問題を同時に作ります（arrange関数）]
        #   処理: [
        #     1: items.jsonを壊し、ai.jsonを消し、手持ちと取得済み記録の参照切れを作ります
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def many(save: Path) -> None:
            (save / "items" / "items.json").write_text("{", encoding="utf-8")
            (save / "monsters" / ALIVE_A / "ai.json").unlink()
            state = normal_state()
            state["current_party"] = [ALIVE_A, "monster_zzzzzz"]
            state["party_resources"]["monster_yyyyyy"] = {"hp": 1, "mp": 0}
            write_json(save / "state.json", state)

        report = self.check(
            many,
            [
                ("items/items.json", CORRUPT, ERROR),
                (f"monsters/{ALIVE_A}/ai.json", MISSING_TYPE, ERROR),
                ("state.json", BROKEN, ERROR),
                ("state.json", BROKEN, WARNING),
            ],
            1,
        )
        self.assertEqual(report["counts"], {"error": 3, "warning": 1})
        self.assertFalse(report["ok"])
        issues = report["issues"]
        self.assertEqual(issues, sorted(issues, key=lambda item: (item["path"], item["kind"], item["detail"])))

    # {
    #   責務: [test_creating_staging_folder_is_ignored: "."で始まる作成途中の個体フォルダは検査の対象外になることを確かめます]
    #   処理: [1: 壊れた内容の.pending_フォルダを作って検査し、問題が0件のままなことを確かめます]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_creating_staging_folder_is_ignored(self) -> None:
        # {
        #   責務: [staging: 壊れた内容の.pending_フォルダを作ります（arrange関数）]
        #   処理: [
        #     1: monsters/.pending_abcを作り、壊れたmonster.jsonを入れます
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def staging(save: Path) -> None:
            (save / "monsters" / ".pending_abc").mkdir()
            (save / "monsters" / ".pending_abc" / "monster.json").write_text("{", encoding="utf-8")

        self.check(staging, [], 0)

    # {
    #   責務: [test_missing_save_is_exit_two: 存在しないセーブと、不正なセーブ名が終了コード2になり、結果を出さないことを確かめます]
    #   処理: [
    #     1: 存在しないセーブ名で起動し、終了コード2・結果行なしを確かめます
    #     2: パス区切りを含む名前で起動し、同じく終了コード2になることを確かめます
    #     3: --saveを付けずに起動し、終了コード2になることを確かめます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_save_is_exit_two(self) -> None:
        make_normal_save(self.save)
        before = tree_snapshot(self.base)
        for name in ("nothing_here", "a/b"):
            result = run_inspector(self.save_root, name)
            self.assertEqual(result["code"], 2, result["stderr"])
            self.assertIsNone(result["report"])
        result = run_inspector(self.save_root, None)
        self.assertEqual(result["code"], 2, result["stderr"])
        self.assertIsNone(result["report"])
        self.assertEqual(tree_snapshot(self.base), before, "拒否された検査がファイルを変えました")

    # {
    #   責務: [test_monsters_folder_missing_adds_nothing: monstersフォルダが無い時は、monstersに関する問題を足さず、終了コード0になることを確かめます]
    #   処理: [
    #     1: 手持ちを空にしてからmonstersフォルダを消して検査します
    #     2: 問題0件・終了コード0になることを確かめます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_monsters_folder_missing_adds_nothing(self) -> None:
        # {
        #   責務: [drop_monsters: 手持ちを空にしたstate.jsonを書き、monstersフォルダを消します（arrange関数）]
        #   処理: [1: current_partyとparty_resourcesを空にしてから、monstersフォルダを削除します]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def drop_monsters(save: Path) -> None:
            state = normal_state()
            state["current_party"] = []
            state["party_resources"] = {}
            write_json(save / "state.json", state)
            shutil.rmtree(save / "monsters")

        self.check(drop_monsters, [], 0)

    # {
    #   責務: [test_monsters_as_file_is_reported_once: monstersが同名のファイルの時、問題がちょうど1件（corrupt・error）だけになることを確かめます]
    #   処理: [
    #     1: 手持ちを空にし、monstersフォルダを消してから同名のファイルを作って検査します
    #     2: monstersのcorrupt（error）が1件だけになり、終了コード1になることを確かめます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_monsters_as_file_is_reported_once(self) -> None:
        # {
        #   責務: [monsters_is_file: 手持ちを空にし、monstersフォルダを同名のファイルに置き換えます（arrange関数）]
        #   処理: [1: state.jsonを空の手持ちで書き、monstersフォルダを消してから同名のファイルを作ります]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def monsters_is_file(save: Path) -> None:
            state = normal_state()
            state["current_party"] = []
            state["party_resources"] = {}
            write_json(save / "state.json", state)
            shutil.rmtree(save / "monsters")
            (save / "monsters").write_text("not a folder", encoding="utf-8")

        self.check(monsters_is_file, [("monsters", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_party_empty_slots_are_ok: current_partyの空き枠（null）は正常として読み飛ばされ、問題0件・終了コード0になることを確かめます]
    #   処理: [1: 空き枠を含む4枠のcurrent_partyで検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_party_empty_slots_are_ok(self) -> None:
        # {
        #   責務: [empty_slots: 空き枠（null）を含む4枠のcurrent_partyを書きます（arrange関数）]
        #   処理: [1: current_partyを[ALIVE_A, null, ALIVE_B, null]にして書きます]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def empty_slots(save: Path) -> None:
            state = normal_state()
            state["current_party"] = [ALIVE_A, None, ALIVE_B, None]
            write_json(save / "state.json", state)

        self.check(empty_slots, [], 0)

    # {
    #   責務: [test_party_over_four_is_corrupt: current_partyが5枠以上の時にcorrupt（error）が1件出ることを確かめます]
    #   処理: [1: 空き枠を含む5要素のcurrent_partyで検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_party_over_four_is_corrupt(self) -> None:
        # {
        #   責務: [five_slots: 5要素のcurrent_partyを書きます（arrange関数）]
        #   処理: [1: current_partyを[ALIVE_A, ALIVE_B, null, null, null]にして書きます]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def five_slots(save: Path) -> None:
            state = normal_state()
            state["current_party"] = [ALIVE_A, ALIVE_B, None, None, None]
            write_json(save / "state.json", state)

        self.check(five_slots, [("state.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_party_non_string_is_corrupt: 空き枠以外の文字列でない値（数値）がcurrent_partyにある時にcorrupt（error）になることを確かめます]
    #   処理: [1: current_partyに数値を入れて検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_party_non_string_is_corrupt(self) -> None:
        # {
        #   責務: [number_slot: current_partyに数値を入れたstate.jsonを書きます（arrange関数）]
        #   処理: [1: current_partyを[ALIVE_A, 5]にして書きます]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def number_slot(save: Path) -> None:
            state = normal_state()
            state["current_party"] = [ALIVE_A, 5]
            write_json(save / "state.json", state)

        self.check(number_slot, [("state.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_linked_monster_json_is_reported_without_reading: monster.jsonがリンクの時、読まずにそのパスのcorrupt（error）が1件出ることを確かめます]
    #   処理: [1: monster.jsonをセーブの外の正しいファイルへのリンクにして検査します。リンクを作れない環境はskipします]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_linked_monster_json_is_reported_without_reading(self) -> None:
        # {
        #   責務: [link_monster: monster.jsonを外のファイルへのリンクに置き換えます（arrange関数）]
        #   処理: [
        #     1: 外に正しいmonster.jsonを書き、個体のmonster.jsonを消します
        #     2: 外のファイルへのリンクを作ります。作れなければskipします
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def link_monster(save: Path) -> None:
            outside = self.base / "outside_monster.json"
            write_json(outside, normal_monster(ALIVE_A))
            target = save / "monsters" / ALIVE_A / "monster.json"
            target.unlink()
            make_link(target, outside, self)

        self.check(link_monster, [(f"monsters/{ALIVE_A}/monster.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_linked_ai_json_is_reported_without_reading: ai.jsonがリンクの時、読まずにそのパスのcorrupt（error）が1件出ることを確かめます]
    #   処理: [1: ai.jsonをセーブの外の正しいファイルへのリンクにして検査します。リンクを作れない環境はskipします]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_linked_ai_json_is_reported_without_reading(self) -> None:
        # {
        #   責務: [link_ai: ai.jsonを外のファイルへのリンクに置き換えます（arrange関数）]
        #   処理: [
        #     1: 外に正しいai.jsonを書き、個体のai.jsonを消します
        #     2: 外のファイルへのリンクを作ります。作れなければskipします
        #   ]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def link_ai(save: Path) -> None:
            outside = self.base / "outside_ai.json"
            write_json(outside, normal_ai())
            target = save / "monsters" / ALIVE_A / "ai.json"
            target.unlink()
            make_link(target, outside, self)

        self.check(link_ai, [(f"monsters/{ALIVE_A}/ai.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_ai_schema_error_is_reported_on_ai_json: ai.jsonのschema_versionが未対応の時、問題はmonster.jsonではなくai.jsonのcorrupt（error）になることを確かめます]
    #   処理: [1: ai.jsonのschema_versionを999にして検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_ai_schema_error_is_reported_on_ai_json(self) -> None:
        # {
        #   責務: [ai_version: ai.jsonのschema_versionを未対応の値にして書きます（arrange関数）]
        #   処理: [1: 正しいai.jsonのschema_versionを999へ変えて書きます]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def ai_version(save: Path) -> None:
            ai = normal_ai()
            ai["schema_version"] = 999
            write_json(save / "monsters" / ALIVE_A / "ai.json", ai)

        self.check(ai_version, [(f"monsters/{ALIVE_A}/ai.json", CORRUPT, ERROR)], 1)

    # {
    #   責務: [test_species_id_mismatch_is_broken_reference: 種族データのidが個体のspecies_idと違う時にbroken_reference（error）になることを確かめます]
    #   処理: [1: 内容の基準を一時フォルダへ複写し、ball_slimeのidを変えて検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_species_id_mismatch_is_broken_reference(self) -> None:
        content = self.base / "content"
        shutil.copytree(ROOT / "data", content / "data")
        species_file = content / "data" / "species" / "ball_slime" / "species.json"

        # {
        #   責務: [wrong_species_id: 複写した内容のball_slimeのidを別の値にします（arrange関数）]
        #   処理: [1: 複写したspecies.jsonのidを別の値にして書きます]
        #   引数: [save: セーブのフォルダ（Path）]
        #   戻り値: [result: なし（None）]
        # }
        def wrong_species_id(save: Path) -> None:
            species = json.loads(species_file.read_text(encoding="utf-8"))
            species["id"] = "other_slime"
            write_json(species_file, species)

        self.check(
            wrong_species_id,
            [
                (f"monsters/{ALIVE_A}/monster.json", BROKEN, ERROR),
                (f"monsters/{ALIVE_B}/monster.json", BROKEN, ERROR),
            ],
            1,
            content,
        )

    # {
    #   責務: [test_long_name_is_rejected_not_truncated: 40文字を超えるセーブ名は切り詰めて別のセーブを検査せず、終了コード2で拒否されることを確かめます]
    #   処理: [
    #     1: 40文字のセーブを作り、41文字の名前で検査を起動します
    #     2: 終了コード2・結果なし・ファイルの不変を確かめます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_long_name_is_rejected_not_truncated(self) -> None:
        make_normal_save(self.save_root / ("a" * 40))
        before = tree_snapshot(self.base)
        result = run_inspector(self.save_root, "a" * 41)
        self.assertEqual(result["code"], 2, result["stderr"])
        self.assertIsNone(result["report"])
        self.assertEqual(tree_snapshot(self.base), before, "拒否された検査がファイルを変えました")


# {
#   責務: [run_game_probe: 実ゲームのprobe（保存・戦闘）を、指定の保存先とセーブ名で1回起動します。保存先以外は一時フォルダに限定します]
#   処理: [
#     1: 環境変数で内容の基準・保存先・セーブ名を渡し、probeスクリプトを起動します
#     2: 終了コードと標準出力を返します
#   ]
#   引数: [
#     script: res://から始まるprobeのパス（str）
#     save_root: セーブの保存先（Path）
#     legacy: 旧形式の保存先（Path）
#     arguments: -- の後ろへ渡す引数（list[str]）
#   ]
#   戻り値: [result: 終了コードと標準出力を持つ辞書（dict）]
# }
def run_game_probe(script: str, save_root: Path, legacy: Path, arguments: list[str]) -> dict:
    environment = dict(
        os.environ,
        KADOKA_CONTENT_ROOT=str(ROOT),
        KADOKA_SAVE_DIR=str(legacy),
        KADOKA_GDSCRIPT_SAVE_ROOT=str(save_root),
        KADOKA_GDSCRIPT_SAVE_NAME="default",
    )
    completed = subprocess.run(
        [GODOT, "--headless", "--path", str(ROOT / "gdscript"), "--script", script, "--", *arguments],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        env=environment,
        timeout=300,
    )
    return {"code": completed.returncode, "stdout": completed.stdout, "stderr": completed.stderr}


# {
#   責務: [GDScriptGameSaveInspectorTests: 実ゲームの処理で作ったセーブを、整合性検査が問題0件と判定することを確かめるテストです]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real game-made save check")
class GDScriptGameSaveInspectorTests(unittest.TestCase):
    # {
    #   責務: [setUp: 一時の保存先と旧形式の保存先を用意し、終了時に削除します]
    #   処理: [1: TMP_BASE配下に専用フォルダを作り、終了時に消す登録をします]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        TMP_BASE.mkdir(parents=True, exist_ok=True)
        self.base = Path(tempfile.mkdtemp(prefix="game-save-", dir=TMP_BASE))
        self.addCleanup(shutil.rmtree, self.base, True)
        self.save_root = self.base / "saves"
        self.legacy = self.base / "legacy"
        self.legacy.mkdir()
        self.save_root.mkdir()

    # {
    #   責務: [test_new_game_first_save_has_no_issues: 新規開始後の最初の保存（フィールドの保存処理）で作られたセーブが、問題0件・終了コード0になることを確かめます]
    #   処理: [
    #     1: run_save_probeで保存処理だけを実行し、セーブが作られたことを確かめます
    #     2: 検査を実行し、終了コード0・error 0件・warning 0件を確かめます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_new_game_first_save_has_no_issues(self) -> None:
        request = self.base / "probe.json"
        request.write_text(json.dumps({"actions": [{"kind": "save"}], "names": []}), encoding="utf-8")
        probe = run_game_probe("res://tests/run_save_probe.gd", self.save_root, self.legacy, [str(request)])
        self.assertEqual(probe["code"], 0, probe["stderr"])
        self.assertIn("KADOKA_SAVE_RESULT=", probe["stdout"])
        self.assertTrue((self.save_root / "default" / "state.json").is_file())
        result = run_inspector(self.save_root, "default")
        self.assertEqual(result["code"], 0, result["stderr"])
        self.assertEqual(result["report"]["counts"], {"error": 0, "warning": 0})
        self.assertEqual(result["report"]["issues"], [])

    # {
    #   責務: [test_save_after_battle_has_no_issues: 手持ちの個体がいる状態で野生戦闘を行った後のセーブも、問題0件・終了コード0になることを確かめます]
    #   処理: [
    #     1: 新規の保存を作り、run_party_hp_probeで戦闘を行わせます
    #     2: 戦闘後のセーブを検査し、終了コード0・error 0件・warning 0件を確かめます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_save_after_battle_has_no_issues(self) -> None:
        request = self.base / "probe.json"
        request.write_text(json.dumps({"actions": [{"kind": "save"}], "names": []}), encoding="utf-8")
        first = run_game_probe("res://tests/run_save_probe.gd", self.save_root, self.legacy, [str(request)])
        self.assertEqual(first["code"], 0, first["stderr"])
        battle = run_game_probe("res://tests/run_party_hp_probe.gd", self.save_root, self.legacy, [])
        self.assertEqual(battle["code"], 0, battle["stderr"])
        self.assertIn("KADOKA_PARTY_HP_RESULT=", battle["stdout"])
        result = run_inspector(self.save_root, "default")
        self.assertEqual(result["code"], 0, result["stderr"])
        self.assertEqual(result["report"]["counts"], {"error": 0, "warning": 0})
        self.assertEqual(result["report"]["issues"], [])


if __name__ == "__main__":
    unittest.main()
