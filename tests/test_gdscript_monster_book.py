"""キャラクター図鑑を、実Godotの本物のフィールドと一時セーブで確認します。"""

# {
#   責務: [test_gdscript_monster_book: 図鑑の記録・保存・読み直し・壊れた図鑑・新しい版・知らない種族・メニューとEscを実Godotで検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import re
import subprocess
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
BOOK = "monster_book.json"
ELEMENT_IDS = ["fire", "ice", "wind", "thunder", "light", "dark", "mental", "poison", "paralysis"]
MENU_LABELS = [
    "なかま・パーティ",
    "冒険を保存する",
    "保存した冒険を読む",
    "もちもの",
    "せってい",
    "図鑑",
    "とくぎ",
    "探索へ戻る",
]
BEFORE = {"x": 18, "y": 14, "direction": "front"}


# {
#   責務: [MonsterBookTests: 図鑑の場面ごとに実Godotのprobeを動かし、その結果を検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real monster book check")
class MonsterBookTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_probe: 資源をimportしてから、指定の場面のprobeを実行し、結果の辞書を返します]
    #   処理: [1: import後に一時セーブでprobeを実行し、終了コードと出力の結果行を検査して復号します]
    #   引数: [
    #     self: 専用の内容フォルダを持つテストケース
    #     scenario: 実行する場面の名前（str）
    #     expect_ok: 終了コード0を期待するかどうか（bool）
    #   ]
    #   戻り値: [result: probeの結果（dict）]
    # }
    def run_probe(self, scenario: str, expect_ok: bool = True) -> dict:
        godot = str(fixture.GODOT)
        imported = subprocess.run(
            [godot, "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_SAVE_DIR=str(self.legacy),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
            KADOKA_GDSCRIPT_SETTINGS_PATH=str(self.content / "settings.json"),
        )
        result = subprocess.run(
            [
                godot,
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_monster_book_probe.gd",
                "--",
                scenario,
            ],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-1500:])
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_MONSTER_BOOK_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr[-1200:])
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        if expect_ok:
            self.assertEqual(result.returncode, 0, json.dumps(payload, ensure_ascii=False)[:1500] + result.stderr[-800:])
        return payload

    # {
    #   責務: [seed_party: 味方一体（maru）と、はじまりの街の正面に立つセーブを書きます]
    #   処理: [1: 個体m1を作り、セーブの状態を書きます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def seed_party(self) -> None:
        self.seed_record("m1", species_id="maru")
        self.seed_state(current_party=["m1"], map_id="starting_town", player=dict(BEFORE))

    # {
    #   責務: [species_total: 図鑑の全体の数（hero以外の種族数）を、data/speciesの実ファイルから数えます]
    #   処理: [1: data/speciesのフォルダのうち、heroを除くものを数えます]
    #   引数: [self: テストケース]
    #   戻り値: [result: 図鑑の全体の数（int）]
    # }
    def species_total(self) -> int:
        folders = [path.name for path in (ROOT / "data/species").iterdir() if (path / "species.json").is_file()]
        return len([name for name in folders if name != "hero"])

    # {
    #   責務: [rows_by_id: 一覧の項目を、見ている種族の名前で引けるように並べ直します]
    #   処理: [1: 見ている項目（id付き）だけを、IDから項目への辞書にします]
    #   引数: [
    #     self: テストケース
    #     book: 図鑑の一覧（dict）
    #   ]
    #   戻り値: [result: IDから項目への辞書（dict）]
    # }
    def rows_by_id(self, book: dict) -> dict:
        return {row["id"]: row for row in book["rows"] if row.get("seen")}

    # {
    #   責務: [test_flow_records_battle_talk_and_ledger_and_saves: 戦う・話す・台帳・保存の流れで、段階ごとに項目が増え、一つの種族は一項目のままか確かめます]
    #   処理: [
    #     1: 味方の台帳から仲間にした種族が最初から一つ出ることを確かめます
    #     2: 野生の種族と2回戦い、一項目のまま戦った情報が出ることを確かめます
    #     3: 固定キャラクターに話すと見た種族が増え、未発見の種族は「？？？」だけであることを確かめます
    #     4: 保存後に図鑑ファイルへ書かれ、主人公が載らないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_flow_records_battle_talk_and_ledger_and_saves(self):
        self.seed_party()
        payload = self.run_probe("flow")
        total = self.species_total()
        before = payload["before"]
        self.assertEqual(before["total"], total)
        self.assertEqual(before["found"], 1)
        self.assertTrue(self.rows_by_id(before)["maru"]["acquired"])

        battled = payload["after_battle"]
        slime = self.rows_by_id(battled)["slime"]
        self.assertTrue(slime["battled"])
        self.assertFalse(slime["acquired"])
        self.assertTrue(slime["detail"]["resistances"], "戦った種族は属性の強さと弱さが出る")
        self.assertEqual(sum(1 for row in battled["rows"] if row["label"] == slime["label"]), 1)
        self.assertEqual(battled["found"], 2)
        # 戦闘の開始で図鑑ファイルへ書かれ、話しかけただけでは書かれないことを確かめます。
        after_battle = json.loads(payload["file_after_battle"])
        self.assertTrue(after_battle["species"]["slime"]["battled"])
        self.assertEqual(payload["file_after_talk"], payload["file_after_battle"], "話しかけただけでは書かない")
        # 戦闘の開始で書かれる時、仲間の台帳から統合された acquired も一緒に入ります。
        self.assertTrue(after_battle["species"]["maru"]["acquired"])
        ghost = [row for row in battled["rows"] if row.get("id") == "ghost"]
        self.assertEqual(ghost, [], "見ていない種族はIDも名前も出さない")
        unseen = [row for row in battled["rows"] if not row["seen"]]
        self.assertTrue(unseen and all(row["label"] == "？？？" and row["detail"] == {} for row in unseen))

        self.assertEqual(payload["battle_second"], True)
        self.assertNotIn("hero", json.dumps(payload["after_talk"]["rows"], ensure_ascii=False))
        kadoka = self.rows_by_id(payload["after_talk"])["kadoka"]
        self.assertFalse(kadoka["battled"])
        self.assertEqual(payload["after_talk"]["found"], 3)

        saved = json.loads(payload["file_after_save"])
        self.assertEqual(saved["schema_version"], 1)
        self.assertEqual(set(saved["species"]), {"maru", "slime", "kadoka"})
        self.assertTrue(saved["species"]["slime"]["battled"])
        self.assertTrue(saved["species"]["kadoka"]["seen"])
        self.assertTrue(payload["saved"])

    # {
    #   責務: [test_reload_keeps_records_after_saving: 保存した図鑑が、別の起動で読み直した後も残ることを確かめます]
    #   処理: [1: 流れの後に、新しい起動で図鑑を開いて、戦った・見た種族が残ることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_reload_keeps_records_after_saving(self):
        self.seed_party()
        self.run_probe("flow")
        payload = self.run_probe("reload")
        rows = self.rows_by_id(payload["book"])
        self.assertTrue(rows["slime"]["battled"])
        self.assertTrue(rows["kadoka"]["seen"])
        self.assertTrue(rows["maru"]["acquired"])
        self.assertEqual(payload["book"]["found"], 3)

    # {
    #   責務: [test_unsaved_adventure_writes_on_first_save: 一度も保存していない冒険では、話しかけても図鑑ファイルが無く、最初の保存で書かれることを確かめます]
    #   処理: [1: 新しいプロファイルで固定キャラクターに話し、保存の前後で図鑑ファイルの有無を比べます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_unsaved_adventure_writes_on_first_save(self):
        payload = self.run_probe("unsaved")
        self.assertFalse(payload["state_before"])
        self.assertTrue(payload["talked"])
        self.assertFalse(payload["file_before_save"], "保存の前に図鑑ファイルを作らない")
        self.assertTrue(payload["saved"])
        saved = json.loads(payload["file_after_save"])
        self.assertTrue(saved["species"]["kadoka"]["seen"])
        self.assertNotIn("hero", saved["species"], "主人公は図鑑に載せない")

    # {
    #   責務: [test_broken_book_is_moved_aside_and_screen_opens: 壊れた図鑑を退避し、空から始めて画面が開くことを確かめます]
    #   処理: [
    #     1: 壊れたJSONの図鑑を置いて起動し、画面を開きます
    #     2: 退避した元の内容と、仲間の台帳から戻った記録を確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_broken_book_is_moved_aside_and_screen_opens(self):
        self.seed_party()
        broken_text = "{ broken"
        (self.profile / BOOK).write_text(broken_text, encoding="utf-8")
        payload = self.run_probe("broken")
        self.assertTrue(payload["visible"])
        self.assertTrue(payload["broken_exists"])
        self.assertEqual((self.profile / (BOOK + ".broken")).read_text(encoding="utf-8"), broken_text)
        self.assertEqual(payload["book"]["found"], 1)
        self.assertTrue(json.loads(payload["book_file_after"])["species"]["maru"]["acquired"])

    # {
    #   責務: [test_broken_book_is_untouched_until_the_next_save: 壊れた図鑑は、開いただけでは元のまま残り、保存の時に退避されることを確かめます]
    #   処理: [
    #     1: 壊れたJSONの図鑑を置いて画面を開き、ファイルと退避先の有無を記録します
    #     2: 保存し、退避先が出来て、元の内容が退避先へ移ったことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_broken_book_is_untouched_until_the_next_save(self):
        self.seed_party()
        broken_text = "{ broken"
        (self.profile / BOOK).write_text(broken_text, encoding="utf-8")
        payload = self.run_probe("broken")
        self.assertFalse(payload["broken_before_save"], "開いただけでは退避しない")
        self.assertEqual(payload["book_file_before_save"], broken_text)
        self.assertTrue(payload["saved"])
        self.assertTrue(payload["broken_exists"])
        self.assertEqual((self.profile / (BOOK + ".broken")).read_text(encoding="utf-8"), broken_text)

    # {
    #   責務: [test_party_only_adventure_save_does_not_create_book: 仲間がいるだけの冒険を、戦いも会話もせずに保存しても図鑑ファイルが増えないことを確かめます]
    #   処理: [
    #     1: 仲間の台帳だけがある状態で保存し、図鑑ファイルの有無が変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_party_only_adventure_save_does_not_create_book(self):
        self.seed_party()
        payload = self.run_probe("save_only")
        self.assertTrue(payload["saved"])
        self.assertFalse(payload["file_before"])
        self.assertFalse(payload["file_after"], "仲間だけでは図鑑を書かない")

    # {
    #   責務: [test_opening_lists_and_talking_do_not_write: 仲間の一覧と図鑑を開いて閉じ、話しかけても、プロファイルの全ファイルのバイト列が変わらないことを確かめます]
    #   処理: [
    #     1: 操作の前後で、プロファイルのフォルダの全ファイルの中身を比べます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_opening_lists_and_talking_do_not_write(self):
        self.seed_party()
        payload = self.run_probe("quiet")
        self.assertTrue(payload["talked"])
        self.assertTrue(payload["files_before"], "比べる元のファイルがある")
        self.assertEqual(payload["files_after"], payload["files_before"])
        self.assertNotIn(BOOK, payload["files_after"], "図鑑ファイルはまだ作られない")

    # {
    #   責務: [test_newer_version_is_not_read_or_written: 今より新しい版の図鑑を読まず、戦っても保存してもファイルを変えないことを確かめます]
    #   処理: [
    #     1: 版2の図鑑を置いて起動し、理由が画面に出て開くことを確かめます
    #     2: 戦って保存し、図鑑ファイルのバイト列が元のままかを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_newer_version_is_not_read_or_written(self):
        self.seed_party()
        original = json.dumps({"schema_version": 2, "species": {"slime": {"seen": True}}}).encode("utf-8")
        (self.profile / BOOK).write_bytes(original)
        payload = self.run_probe("newer")
        self.assertTrue(payload["visible"])
        self.assertIn("新しい", payload["book"]["notice"])
        # 版の新しいファイルの中身は読まないため、台帳からの仲間（maru）だけが出ます。
        self.assertEqual(payload["book"]["found"], 1)
        self.assertNotIn("slime", self.rows_by_id(payload["book"]))
        self.assertEqual((self.profile / BOOK).read_bytes(), original)
        self.assertEqual(payload["file_after_save"].encode("utf-8"), original)

    # {
    #   責務: [test_unknown_species_are_kept_but_hidden: 知らない種族IDは画面に出さずファイルに残し、真偽値でない値は偽として読むことを確かめます]
    #   処理: [
    #     1: 知らないIDと不正な値を含む図鑑を置いて起動します
    #     2: 戦って保存し、知らないIDが残ることと、不正な値が偽になることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_unknown_species_are_kept_but_hidden(self):
        self.seed_party()
        self.write(
            BOOK,
            {
                "schema_version": 1,
                "species": {
                    "zz_unknown": {"seen": True, "battled": True, "acquired": False},
                    "slime": {"seen": "yes", "battled": True, "acquired": False},
                },
            },
        )
        payload = self.run_probe("unknown")
        self.assertEqual(payload["book"]["total"], self.species_total())
        self.assertNotIn("zz_unknown", json.dumps(payload["book"]["rows"], ensure_ascii=False))
        saved = json.loads(payload["file_after_save"])
        self.assertEqual(saved["species"]["zz_unknown"], {"seen": True, "battled": True, "acquired": False})
        self.assertTrue(saved["species"]["slime"]["seen"])
        # 出た種族は出現表の重みで決まるため、プローブが記録した実際の種族が battled になることを確かめます。
        self.assertTrue(saved["species"][payload["battled_species"]]["battled"])

    # {
    #   責務: [test_menu_opens_book_and_escape_closes_it: メニューの「図鑑」から開き、保存のキーが効かず、Escで閉じることを確かめます]
    #   処理: [
    #     1: メニューの項目名の順番を確かめます
    #     2: 図鑑を開き、表示中は保存のキーが効かないことを確かめます
    #     3: Escで閉じ、メニューの操作が戻ることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_menu_opens_book_and_escape_closes_it(self):
        self.seed_party()
        payload = self.run_probe("ui")
        self.assertEqual(payload["labels"], MENU_LABELS)
        self.assertTrue(payload["opened"])
        self.assertFalse(payload["menu_visible"])
        self.assertTrue(payload["menu_button_disabled"])
        self.assertTrue(payload["save_key_blocked_while_open"])
        self.assertTrue(payload["closed_by_escape"])
        self.assertFalse(payload["menu_button_disabled_after"])

    # {
    #   責務: [test_detail_shows_japanese_names_and_no_ids: 種族の詳細に、属性・系統の表示名が出て、英字のIDが本文に出ないことを確かめます]
    #   処理: [
    #     1: メタルスライムを見た・戦った・仲間にしたとして図鑑を書きます
    #     2: 図鑑の詳細を開き、系統と、種類ごとにまとめた強い・弱いの行が本文にあることを確かめます
    #     3: 本文に属性・系統・種族のIDが単語として出ないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_detail_shows_japanese_names_and_no_ids(self):
        self.seed_party()
        self.write(
            BOOK,
            {
                "schema_version": 1,
                "species": {"metal_slime": {"seen": True, "battled": True, "acquired": True}},
            },
        )
        payload = self.run_probe("detail")
        body = payload["body"]
        lines = body.split("\n")
        self.assertIn("系統: スライム", lines)
        strong = [line for line in lines if line.startswith("強い: ")]
        weak = [line for line in lines if line.startswith("弱い: ")]
        self.assertEqual(len(strong), 1, body)
        self.assertEqual(len(weak), 1, body)
        self.assertIn("火", strong[0])
        self.assertIn("まひ", weak[0])
        self.assertNotIn("強い・弱い:", body)
        self.assertNotIn("特に強い・弱いはありません", body)
        # 説明文の「HP」のような英字は本文の一部なので、属性・系統・種族のIDが単語として出ないことを確かめます。
        ids = ["metal_slime", "slime", "ghost", "round_ghost", "human"] + list(ELEMENT_IDS)
        for identifier in ids:
            self.assertIsNone(re.search(r"\b" + identifier + r"\b", body), body)

    # {
    #   責務: [test_detail_fits_screen_and_pages_with_page_keys: メタルスライムの全文が説明欄に収まり、長い本文はPageDownで動き、選び直すと先頭へ戻ることを確かめます]
    #   処理: [
    #     1: 本文の高さが説明欄の高さ以下であることを確かめます（スクロール無しで全文が見える）
    #     2: 長い本文でPageDownを送り、説明欄の位置が増えたことを確かめます
    #     3: 別の種族を選び直すと、説明欄の位置が0へ戻ることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_detail_fits_screen_and_pages_with_page_keys(self):
        self.seed_party()
        self.write(
            BOOK,
            {
                "schema_version": 1,
                "species": {"metal_slime": {"seen": True, "battled": True, "acquired": True}},
            },
        )
        payload = self.run_probe("detail")
        self.assertLessEqual(payload["body_height"], payload["scroll_height"], payload)
        self.assertTrue(payload["portrait_shown"])
        self.assertEqual(payload["scroll_before_page_down"], 0)
        self.assertGreater(payload["scroll_after_page_down"], 0, payload)
        self.assertEqual(payload["scroll_after_reselect"], 0, payload)

    # {
    #   責務: [test_display_tables_cover_all_species: 属性と系統の表示名の表が、全種族の耐性と系統を覆っていることを確かめます]
    #   処理: [
    #     1: data/speciesの各species.jsonから、耐性のキーと系統を集めます
    #     2: monster_book_view.gdのELEMENT_LABELSとFAMILY_LABELSのキーを読みます
    #     3: 集めたものが表に全て含まれることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_display_tables_cover_all_species(self):
        elements: set[str] = set()
        families: set[str] = set()
        for path in (ROOT / "data/species").iterdir():
            species_file = path / "species.json"
            if not species_file.is_file():
                continue
            data = json.loads(species_file.read_text(encoding="utf-8"))
            elements.update(data.get("resistances", {}).keys())
            if data.get("family"):
                families.add(data["family"])
        source = (ROOT / "gdscript/ui/monster_book_view.gd").read_text(encoding="utf-8")
        element_table = re.search(r"const ELEMENT_LABELS := \{(.*?)\n\}", source, re.S).group(1)
        family_table = re.search(r"const FAMILY_LABELS := \{(.*?)\}", source, re.S).group(1)
        self.assertTrue(elements and families)
        element_keys = set(re.findall(r'"(\w+)":', element_table))
        family_keys = set(re.findall(r'"(\w+)":', family_table))
        self.assertEqual(elements - element_keys, set(), "表示名の無い属性")
        self.assertEqual(families - family_keys, set(), "表示名の無い系統")

    # {
    #   責務: [test_save_failure_notice_clears_after_successful_save: 図鑑を書けなかった時の知らせが、次の保存の成功で消えることを確かめます]
    #   処理: [
    #     1: 図鑑ファイルの場所をふさいで保存し、失敗の知らせが出ることを確かめます
    #     2: ふさぎを外して保存し直し、知らせが消えて図鑑が書けたことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_save_failure_notice_clears_after_successful_save(self):
        self.seed_party()
        payload = self.run_probe("save_fail")
        self.assertTrue(payload["saved_while_blocked"])
        self.assertIn("保存できませんでした", payload["notice_failed"])
        self.assertEqual(payload["notice_after"], "")
        self.assertTrue(payload["book_written"])

    # {
    #   責務: [test_status_resistance_shown_after_battle: 戦った種族の状態異常への耐性が、属性と同じ形で出ることを確かめます]
    #   処理: [
    #     1: 戦ったゴーストと、状態異常への耐性の無いスライムを図鑑に書きます
    #     2: ゴーストの説明に「状態・無効: 出血、毒」が出て、スライムには状態の行が出ないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_status_resistance_shown_after_battle(self):
        self.seed_party()
        self.write(
            BOOK,
            {
                "schema_version": 1,
                "species": {
                    "ghost": {"seen": True, "battled": True, "acquired": False},
                    "slime": {"seen": True, "battled": True, "acquired": False},
                },
            },
        )
        payload = self.run_probe("status")
        self.assertIn("状態・無効: 出血、毒", payload["ghost_body"].split("\n"))
        self.assertNotIn("状態・", payload["slime_body"])

    # {
    #   責務: [test_status_resistance_hidden_before_battle: 見ただけ・未発見の種族には状態異常の耐性を出さないことを確かめます]
    #   処理: [
    #     1: ゴーストを見ただけの図鑑を書いて、説明に状態の行が出ないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_status_resistance_hidden_before_battle(self):
        self.seed_party()
        self.write(BOOK, {"schema_version": 1, "species": {"ghost": {"seen": True, "battled": False, "acquired": False}}})
        payload = self.run_probe("status")
        self.assertNotIn("状態・", payload["ghost_body"])
        self.assertNotIn("出血", payload["ghost_body"])

    # {
    #   責務: [test_unknown_status_id_is_shown_raw: 表に無い状態異常のIDと耐性が、画面を落とさずにそのまま出ることを確かめます]
    #   処理: [
    #     1: 試験用の保存先のゴーストの定義に、表に無い状態異常IDを足します
    #     2: 戦ったゴーストの説明に、そのIDと知らない耐性の文字が出て、表示が落ちないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_unknown_status_id_is_shown_raw(self):
        self.seed_party()
        ghost_file = self.content / "data/species/ghost/species.json"
        definition = json.loads(ghost_file.read_text(encoding="utf-8"))
        definition["status_resistances"] = {"bleeding": "immune", "zz_status": "weak", "sleep": "zz_level"}
        ghost_file.write_text(json.dumps(definition, ensure_ascii=False), encoding="utf-8")
        self.write(BOOK, {"schema_version": 1, "species": {"ghost": {"seen": True, "battled": True, "acquired": False}}})
        payload = self.run_probe("status")
        lines = payload["ghost_body"].split("\n")
        self.assertIn("状態・無効: 出血", lines)
        self.assertIn("状態・弱い: zz_status", lines)
        self.assertIn("状態・zz_level: 眠り", lines)

    # {
    #   責務: [test_save_inspector_accepts_monster_book: 保存データの検査が図鑑ファイルを異常として報告しないことを確かめます]
    #   処理: [1: 図鑑のある保存データを検査し、図鑑の名前が異常の中に無いことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_save_inspector_accepts_monster_book(self):
        self.seed_party()
        self.write(BOOK, {"schema_version": 1, "species": {"slime": {"seen": True, "battled": True, "acquired": False}}})
        payload = self.run_probe("inspector")
        self.assertTrue(payload["inspect"]["ok"], payload)
        self.assertNotIn(BOOK, json.dumps(payload["inspect"], ensure_ascii=False))


if __name__ == "__main__":
    unittest.main()
