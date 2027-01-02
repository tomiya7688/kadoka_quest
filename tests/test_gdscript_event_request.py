"""Godot版の頼みごとが、検査・足りている判定・1回だけの保存・目印を実Godotどおりに行うことを確かめます。"""

# {
#   責務: [test_gdscript_event_request: 頼みごとの契約・保存・目印を、実Godotのprobeで検査します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
#     MAP: 実データのグリーンウッドのマップ（Path）
#     EVENT: 実データの頼みごとのイベント（dict）
#     CLAIM: 頼みごとの取得済みキー（str）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from kadoka_quest.data.savedata import SaveDataManager

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
MAP = ROOT / "data" / "maps" / "greenwood" / "map.json"
EVENT = next(
    event for event in json.loads(MAP.read_text(encoding="utf-8"))["events"] if event["id"] == "apple_request_greenwood"
)
CLAIM = "greenwood/apple_request_greenwood"
# 整数の上限。所持数がこの値のとき、1つ増やすと上限を超えます。
MAX_COUNT = 9007199254740991


# {
#   責務: [request_event: テスト用の頼みごとを作ります。引数で項目を差し替えられます]
#   処理: [1: 最小の正しい頼みごとを作り、与えられた項目で上書きします]
#   引数: [changes: 上書きする項目（dict）]
#   戻り値: [result: 頼みごとのイベント（dict）]
# }
def request_event(**changes: object) -> dict:
    # 1件ずつ変える検査のため、基本の形は毎回作り直します。
    event = {
        "id": "test_request",
        "needs": [{"item_id": "apple", "quantity": 3}],
        "reward": {"items": [{"item_id": "kago", "quantity": 1}], "gold": 20},
    }
    event.update(changes)
    return event


# {
#   責務: [PARSE_CASES: 頼みごとの検査の名前、定義、期待する結果（正常ならNone）の一覧です]
# }
PARSE_CASES = [
    ("valid", request_event(), None),
    ("real_map", EVENT, None),
    ("float_whole_quantity", request_event(needs=[{"item_id": "apple", "quantity": 3.0}]), None),
    ("gold_only_reward", request_event(reward={"gold": 5}), None),
    ("items_only_reward_without_gold", request_event(reward={"items": [{"item_id": "kago", "quantity": 1}]}), None),
    ("missing_id", {k: v for k, v in request_event().items() if k != "id"}, "invalid_id"),
    ("empty_id", request_event(id=""), "invalid_id"),
    ("empty_needs", request_event(needs=[]), "invalid_needs"),
    ("needs_not_list", request_event(needs="apple"), "invalid_needs"),
    ("quantity_zero", request_event(needs=[{"item_id": "apple", "quantity": 0}]), "invalid_quantity"),
    ("quantity_100", request_event(needs=[{"item_id": "apple", "quantity": 100}]), "invalid_quantity"),
    ("quantity_fraction", request_event(needs=[{"item_id": "apple", "quantity": 1.5}]), "invalid_quantity"),
    ("quantity_bool", request_event(needs=[{"item_id": "apple", "quantity": True}]), "invalid_quantity"),
    ("quantity_string", request_event(needs=[{"item_id": "apple", "quantity": "3"}]), "invalid_quantity"),
    ("unknown_item", request_event(needs=[{"item_id": "nothing", "quantity": 1}]), "invalid_item_id"),
    (
        "duplicate_need",
        request_event(needs=[{"item_id": "apple", "quantity": 1}, {"item_id": "apple", "quantity": 2}]),
        "duplicate_item",
    ),
    ("missing_reward", {k: v for k, v in request_event().items() if k != "reward"}, "invalid_reward"),
    ("reward_not_dict", request_event(reward="kago"), "invalid_reward"),
    ("empty_reward", request_event(reward={"items": [], "gold": 0}), "empty_reward"),
    ("reward_items_not_list", request_event(reward={"items": "kago", "gold": 1}), "invalid_reward_items"),
    (
        "reward_duplicate",
        request_event(reward={"items": [{"item_id": "kago", "quantity": 1}, {"item_id": "kago", "quantity": 1}]}),
        "duplicate_item",
    ),
    ("gold_over_limit", request_event(reward={"gold": 10000000}), "invalid_gold"),
    ("gold_negative", request_event(reward={"gold": -1}), "invalid_gold"),
    ("gold_fraction", request_event(reward={"gold": 1.5}), "invalid_gold"),
]


# {
#   責務: [GDScriptEventRequestTests: 頼みごとの検査、足りている判定、1回だけの保存、目印を実Godotで検査します]
#   フィールド: [
#     root: テスト専用の作業フォルダ（Path）
#     profile: Python版で作ったプロファイル（Path）
#     items: 所持品ファイル（Path）
#   ]
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real event request probes")
class GDScriptEventRequestTests(unittest.TestCase):
    # {
    #   責務: [setUp: 専用の保存先にPython版のプロファイルを作ります]
    #   処理: [1: 一時フォルダを作り、SaveDataManagerでdefaultプロファイルを作成します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        # 実際のセーブを触らないよう、テストごとに一時フォルダを作り、終了時に削除します。
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-gdscript-request-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.profile = SaveDataManager(self.root / "saves").create("default")
        self.items = self.profile / "items" / "items.json"

    # {
    #   責務: [write_items: 所持品ファイルを、与えた所持数と所持金で書きます]
    #   処理: [1: 所持品の文書を作り、items/items.jsonへ書きます]
    #   引数: [
    #     self: テストケース
    #     items: 道具ID別の所持数（dict）
    #     gold: 所持金。省略時は書きません（int | None）
    #     claimed: 取得済みの記録。省略時は書きません（dict | None）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def write_items(self, items: dict, gold: int | None = None, claimed: dict | None = None) -> None:
        document: dict = {"schema_version": 1, "items": items}
        if gold is not None:
            document["gold"] = gold
        if claimed is not None:
            document["claimed_events"] = claimed
        self.items.write_text(json.dumps(document, ensure_ascii=False), encoding="utf-8")

    # {
    #   責務: [run_probe: 要求を渡してprobeを実Godotで実行し、結果を受け取ります]
    #   処理: [1: 要求ファイルを書き、probeを起動して、終了コードと結果行を確かめます]
    #   引数: [
    #     self: テストケース
    #     parse_cases: 頼みごとの検査の一覧（list[tuple]）
    #     actions: 保存・計算・目印の操作（list[dict]）
    #   ]
    #   戻り値: [result: {parse: 名前ごとの結果, actions: 操作ごとの結果}（dict）]
    # }
    def run_probe(self, parse_cases: list, actions: list) -> dict:
        request = self.root / "request.json"
        request.write_text(
            json.dumps(
                {
                    "save_root": str(self.root / "saves"),
                    "name": "default",
                    "repo_root": str(ROOT),
                    "parse_cases": [{"name": name, "event": event} for name, event, _ in parse_cases],
                    "actions": actions,
                },
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_event_request_probe.gd",
                "--",
                str(request),
            ],
            cwd=self.root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1000:])
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        # 結果は1行のbase64として出力されるため、その行だけを取り出して復号します。
        for line in result.stdout.splitlines():
            if line.startswith("KADOKA_EVENT_REQUEST_RESULT="):
                return json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
        self.fail(result.stdout[-1000:] + result.stderr)

    # {
    #   責務: [snapshot: プロファイル内の全ファイルの内容を記録します]
    #   処理: [1: ファイルを再帰的に列挙し、相対パスと内容を対応づけます]
    #   引数: [self: テストケース]
    #   戻り値: [result: 相対パスと内容（dict[str, bytes]）]
    # }
    def snapshot(self) -> dict:
        # 失敗時に何も書かれていないことを比べるため、相対パスごとに内容を保存します。
        return {
            path.relative_to(self.profile).as_posix(): path.read_bytes() for path in self.profile.rglob("*") if path.is_file()
        }

    # {
    #   責務: [test_parse_accepts_real_and_rejects_each_bad_definition: 頼みごとの検査が、正常を通し、各不正をそれぞれの理由で拒否します]
    #   処理: [1: 検査の一覧をまとめて実行し、期待する識別子と一致するか、正常な定義の値が正しいかを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_parse_accepts_real_and_rejects_each_bad_definition(self) -> None:
        results = self.run_probe(PARSE_CASES, [])["parse"]
        for name, _event, expected in PARSE_CASES:
            with self.subTest(case=name):
                if expected is None:
                    self.assertTrue(results[name]["ok"], results[name])
                else:
                    self.assertFalse(results[name]["ok"], name)
                    self.assertEqual(results[name]["error"], expected)
        # 実データの頼みごとは、りんご3個と、カゴ1個と20円に解釈されます。
        self.assertEqual(results["real_map"]["needs"], [{"item_id": "apple", "quantity": 3}])
        self.assertEqual(results["real_map"]["items"], [{"item_id": "kago", "quantity": 1}])
        self.assertEqual(results["real_map"]["gold"], 20)
        self.assertEqual(results["gold_only_reward"]["gold"], 5)
        self.assertEqual(results["items_only_reward_without_gold"]["gold"], 0)

    # {
    #   責務: [test_pure_complete_is_all_or_nothing_and_never_mutates_input: 純粋な計算が、成功・不足・取得済み・上限超えで正しく、入力を変えないことを確かめます]
    #   処理: [1: 各文書を用意し、純粋な計算の結果と入力の変化の有無を比べます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_pure_complete_is_all_or_nothing_and_never_mutates_input(self) -> None:
        enough = {"schema_version": 1, "items": {"apple": 3}}
        short = {"schema_version": 1, "items": {"apple": 2}}
        claimed = {"schema_version": 1, "items": {"apple": 3}, "claimed_events": {CLAIM: True}}
        full_kago = {"schema_version": 1, "items": {"apple": 3, "kago": MAX_COUNT}}
        near_gold = {"schema_version": 1, "items": {"apple": 3}, "gold": 9999990}
        actions = [
            {"kind": "pure_complete", "event": EVENT, "document": enough, "claim_key": CLAIM},
            {"kind": "pure_complete", "event": EVENT, "document": short, "claim_key": CLAIM},
            {"kind": "pure_complete", "event": EVENT, "document": claimed, "claim_key": CLAIM},
            {"kind": "pure_complete", "event": EVENT, "document": full_kago, "claim_key": CLAIM},
            {"kind": "pure_complete", "event": EVENT, "document": near_gold, "claim_key": CLAIM},
            {"kind": "pure_complete", "event": EVENT, "document": enough, "claim_key": ""},
        ]
        ok, short_result, already, overflow, gold, empty_key = self.run_probe([], actions)["actions"]
        self.assertTrue(ok["unchanged"])
        self.assertTrue(ok["result"]["ok"])
        self.assertEqual(ok["result"]["gained"], [{"item_id": "kago", "amount": 1}])
        self.assertEqual(ok["result"]["gold_gained"], 20)
        self.assertEqual(ok["result"]["document"]["items"], {"apple": 0, "kago": 1})
        self.assertEqual(ok["result"]["document"]["gold"], 20)
        self.assertEqual(ok["result"]["document"]["claimed_events"], {CLAIM: True})
        self.assertTrue(short_result["unchanged"])
        self.assertEqual(short_result["result"]["error"], "insufficient")
        self.assertTrue(already["unchanged"])
        self.assertEqual(already["result"]["error"], "already_claimed")
        self.assertTrue(overflow["unchanged"])
        self.assertEqual(overflow["result"]["error"], "count_overflow")
        self.assertTrue(gold["unchanged"])
        self.assertEqual(gold["result"]["gold_gained"], 9)
        self.assertEqual(gold["result"]["document"]["gold"], 9999999)
        self.assertEqual(empty_key["result"]["error"], "invalid_claim_key")

    # {
    #   責務: [test_complete_request_saves_once_and_marks_the_event_claimed: 保存つきの完了が1回だけ書き、2回目は何も書かず、目印が変わることを確かめます]
    #   処理: [1: 足りる所持品で完了し、もう一度完了し、目印と保存後の文書を確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_complete_request_saves_once_and_marks_the_event_claimed(self) -> None:
        self.write_items({"apple": 3})
        names = ["person", "person_used", "unknown"]
        results = self.run_probe(
            [],
            [
                {"kind": "marker", "map_id": "greenwood", "events": [EVENT], "names": names},
                {"kind": "progress", "event": EVENT},
                {"kind": "complete", "event": EVENT, "claim_key": CLAIM},
                {"kind": "complete", "event": EVENT, "claim_key": CLAIM},
                {"kind": "marker", "map_id": "greenwood", "events": [EVENT], "names": names},
            ],
        )["actions"]
        before, progress, first, second, after = results
        self.assertEqual(before["markers"][0]["sprite"], "person")
        self.assertEqual(progress["rows"], [{"item_id": "apple", "have": 3, "need": 3}])
        self.assertTrue(progress["satisfied"])
        self.assertTrue(first["ok"])
        self.assertTrue(first["claimed"])
        self.assertEqual(first["gold"], 20)
        self.assertEqual(second["claimed"], False)
        # 2回目は書かれないため、保存された文書は1回目の結果のままです。
        stored = json.loads(self.items.read_text(encoding="utf-8"))
        self.assertEqual(stored["items"], {"apple": 0, "kago": 1})
        self.assertEqual(stored["gold"], 20)
        self.assertEqual(stored["claimed_events"], {CLAIM: True})
        self.assertEqual(after["markers"][0]["sprite"], "person_used")

    # {
    #   責務: [test_missing_items_and_failed_write_leave_everything_unchanged: 足りない時と保存が失敗した時に、何も書かれないことを確かめます]
    #   処理: [1: 足りない所持品で完了を試し、保存だけ失敗させた完了も試し、保存先の全ファイルが変わらないことを比べます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_items_and_failed_write_leave_everything_unchanged(self) -> None:
        self.write_items({"apple": 2})
        before = self.snapshot()
        results = self.run_probe(
            [],
            [
                {"kind": "progress", "event": EVENT},
                {"kind": "complete", "event": EVENT, "claim_key": CLAIM},
            ],
        )["actions"]
        self.assertEqual(results[0]["rows"], [{"item_id": "apple", "have": 2, "need": 3}])
        self.assertFalse(results[0]["satisfied"])
        self.assertEqual(results[1]["error"], "insufficient")
        self.assertEqual(self.snapshot(), before)

        self.write_items({"apple": 3})
        before = self.snapshot()
        failed = self.run_probe([], [{"kind": "complete_failing", "event": EVENT, "claim_key": CLAIM}])["actions"][0]
        self.assertEqual(failed["error"], "write_failed")
        self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_reward_overflow_writes_nothing: 報酬の道具が上限を超える時は、りんごも減らさず何も書かないことを確かめます]
    #   処理: [1: カゴを上限まで持たせて完了し、拒否の理由と保存先の全ファイルが変わらないことを比べます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_reward_overflow_writes_nothing(self) -> None:
        self.write_items({"apple": 3, "kago": MAX_COUNT})
        before = self.snapshot()
        result = self.run_probe([], [{"kind": "complete", "event": EVENT, "claim_key": CLAIM}])["actions"][0]
        self.assertEqual(result["error"], "count_overflow")
        self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_gold_is_capped_at_the_limit_on_save: 所持金が上限近くの時、保存される所持金が上限までになることを確かめます]
    #   処理: [1: 所持金を上限の手前で持たせて完了し、保存された所持金と増えた額を確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_gold_is_capped_at_the_limit_on_save(self) -> None:
        self.write_items({"apple": 3}, gold=9999990)
        result = self.run_probe([], [{"kind": "complete", "event": EVENT, "claim_key": CLAIM}])["actions"][0]
        self.assertTrue(result["ok"])
        self.assertEqual(result["gold_gained"], 9)
        self.assertEqual(result["gold"], 9999999)
        stored = json.loads(self.items.read_text(encoding="utf-8"))
        self.assertEqual(stored["gold"], 9999999)
