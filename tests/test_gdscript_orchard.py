"""こもれび果樹園の地図を検査します。歩行・一周・果物の一度きり入手を、地図データと実Godotで確かめます。"""

# {
#   責務: [test_gdscript_orchard: 果樹園の到達、一周、村との往来、果物の一度きり入手を検査します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
#     ORCHARD: 果樹園の地図データ（dict）
#     VILLAGE: ロクター村の地図データ（dict）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
from collections import deque
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from kadoka_quest.data.savedata import SaveDataManager

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
DIRECTIONS = ((1, 0), (-1, 0), (0, 1), (0, -1))
WALKABLE_BLOCKS = {"path", "safe"}


# {
#   責務: [load_map: 地図の JSON を読みます]
#   処理: [1: data/maps/<map_id>/map.json を UTF-8 で読み、辞書として返します]
#   引数: [map_id: 地図のID（str）]
#   戻り値: [result: 地図データ（dict）]
# }
def load_map(map_id: str) -> dict:
    return json.loads((ROOT / "data" / "maps" / map_id / "map.json").read_text(encoding="utf-8"))


ORCHARD = load_map("komorebi_orchard")
VILLAGE = load_map("rokuta_village")


# {
#   責務: [blocking_cells: 通れないイベントのマスを集めます]
#   処理: [1: blocking が真のイベントの座標を集合にします]
#   引数: [world: 地図データ（dict）]
#   戻り値: [result: 座標の集合（set of tuple）]
# }
def blocking_cells(world: dict) -> set:
    return {(event["x"], event["y"]) for event in world["events"] if event.get("blocking")}


# {
#   責務: [is_walkable: 指定のマスに歩けるかを判定します]
#   処理: [1: 範囲内で、道か安全地帯で、blocking のイベントが無いかを確かめます]
#   引数: [
#     world: 地図データ（dict）
#     cell: 座標（tuple）
#   ]
#   戻り値: [result: 歩けるなら真（bool）]
# }
def is_walkable(world: dict, cell: tuple) -> bool:
    x, y = cell
    if not (0 <= y < world["height"] and 0 <= x < world["width"]):
        return False
    return world["tiles"][y][x] in WALKABLE_BLOCKS and cell not in blocking_cells(world)


# {
#   責務: [reachable: 開始マスから歩いて届くマスを幅優先で集めます]
#   処理: [1: 上下左右の歩けるマスを広げ、除外マスは通らずに集めます]
#   引数: [
#     world: 地図データ（dict）
#     start: 開始座標（tuple）
#     removed: ふさぐ座標（tuple | None）
#   ]
#   戻り値: [result: 届いた座標の集合（set of tuple）]
# }
def reachable(world: dict, start: tuple, removed: tuple | None = None) -> set:
    seen = {start}
    queue = deque([start])
    while queue:
        x, y = queue.popleft()
        for dx, dy in DIRECTIONS:
            nxt = (x + dx, y + dy)
            if nxt in seen or nxt == removed or not is_walkable(world, nxt):
                continue
            seen.add(nxt)
            queue.append(nxt)
    return seen


# {
#   責務: [event_by_id: IDでイベントを探します]
#   処理: [1: 地図のeventsから同じIDのものを返します]
#   引数: [
#     world: 地図データ（dict）
#     event_id: イベントID（str）
#     ]
#   戻り値: [result: イベント（dict）]
# }
def event_by_id(world: dict, event_id: str) -> dict:
    return next(event for event in world["events"] if event["id"] == event_id)


# {
#   責務: [OrchardLayoutTests: 果樹園の地図の到達・一周・往来を検査します]
#   フィールド: []
# }
class OrchardLayoutTests(unittest.TestCase):
    # {
    #   責務: [test_targets_are_reachable_from_entrance: 検証: 木・園主・ベンチ・出口へ入口から歩いて届きます]
    #   処理: [1: 入口(12,1)から届くマスを集め、各対象の上下左右のどれかが届くことを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_targets_are_reachable_from_entrance(self) -> None:
        base = reachable(ORCHARD, (12, 1))
        targets = [event for event in ORCHARD["events"] if event["id"] != "to_rokuta_village"]
        self.assertEqual(len([e for e in targets if e.get("marker") == "tree"]), 9)
        for event in targets:
            around = [(event["x"] + dx, event["y"] + dy) for dx, dy in DIRECTIONS + ((0, 0),)]
            self.assertTrue(any(cell in base for cell in around), event["id"])
        self.assertTrue(is_walkable(ORCHARD, (12, 0)))

    # {
    #   責務: [test_loop_survives_any_single_blocked_cell: 検証: 入口の隣を除くどの1マスをふさいでも、残りの道から入口の隣へ戻れます]
    #   処理: [1: 届くマスを1つずつふさぎ、入口の隣から残りが全部届くか確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_loop_survives_any_single_blocked_cell(self) -> None:
        base = reachable(ORCHARD, (12, 1))
        for cell in sorted(base):
            if cell == (12, 1):
                continue
            after = reachable(ORCHARD, (12, 1), removed=cell)
            self.assertEqual(len(after), len(base) - 1, cell)

    # {
    #   責務: [test_village_and_orchard_connect_both_ways: 検証: 村と果樹園の出入口が互いに歩けるマスへつながります]
    #   処理: [1: 村の(14,23)の遷移先が果樹園の(12,1)、果樹園の(12,0)の遷移先が村の(14,22)であることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_village_and_orchard_connect_both_ways(self) -> None:
        to_orchard = event_by_id(VILLAGE, "to_komorebi_orchard")
        to_village = event_by_id(ORCHARD, "to_rokuta_village")
        self.assertEqual((to_orchard["x"], to_orchard["y"]), (14, 23))
        self.assertEqual(to_orchard["target"], {"map_id": "komorebi_orchard", "x": 12, "y": 1})
        self.assertEqual((to_village["x"], to_village["y"]), (12, 0))
        self.assertEqual(to_village["target"], {"map_id": "rokuta_village", "x": 14, "y": 22})
        self.assertTrue(is_walkable(ORCHARD, (12, 1)))
        self.assertTrue(is_walkable(VILLAGE, (14, 22)))
        self.assertTrue(is_walkable(VILLAGE, (14, 23)))
        self.assertTrue(is_walkable(ORCHARD, (12, 0)))


# {
#   責務: [OrchardItemTests: 果物の木が一度だけ取れることを、実Godotのイベント処理で検査します]
#   フィールド: [
#     root: テスト専用の作業フォルダ（Path）
#     profile: Python版で作ったプロファイル（Path）
#     items: 所持品ファイル（Path）
#   ]
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real map item event probes")
class OrchardItemTests(unittest.TestCase):
    # {
    #   責務: [setUp: 専用の保存先にPython版のプロファイルを作ります]
    #   処理: [1: 一時フォルダを作り、SaveDataManagerでdefaultプロファイルを作成します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-orchard-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.profile = SaveDataManager(self.root / "saves").create("default")
        self.items = self.profile / "items" / "items.json"

    # {
    #   責務: [run_actions: 実Godotで操作を順に実行して結果を受け取ります]
    #   処理: [1: 要求ファイルを書き、probeを起動して、終了コードと結果行を確認します]
    #   引数: [
    #     self: テストケース
    #     actions: 操作の一覧（dict）
    #   ]
    #   戻り値: [result: 操作ごとの結果（list）]
    # }
    def run_actions(self, *actions: dict) -> list:
        request = self.root / "request.json"
        request.write_text(
            json.dumps({"save_root": str(self.root / "saves"), "name": "default", "root": str(ROOT), "actions": actions}),
            encoding="utf-8",
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_map_item_event_probe.gd",
                "--",
                str(request),
            ],
            cwd=self.root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=90,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1000:])
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        for line in result.stdout.splitlines():
            if line.startswith("KADOKA_MAP_ITEM_RESULT="):
                return json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
        self.fail(result.stdout[-1000:] + result.stderr)

    # {
    #   責務: [test_each_tree_gives_one_item_once_and_stays_claimed: 検証: 9本の木はそれぞれ1個だけ入手でき、読み直した後も二度目は入手できません]
    #   処理: [1: 地図の木のイベントから入手操作を作って実行し、個数1と取得済みを確認します。別プロセスで読み直して再度取得できないことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_each_tree_gives_one_item_once_and_stays_claimed(self) -> None:
        trees = [event for event in ORCHARD["events"] if event.get("marker") == "tree"]
        self.assertEqual(len(trees), 9)
        self.assertEqual(len({event["id"] for event in trees}), 9)
        actions = [
            {"kind": "give_once", "spec": event["then"], "claim_key": f"komorebi_orchard/{event['id']}"} for event in trees
        ]
        fruits = ("apple", "orange", "pear", "persimmon")
        before = self.stored_counts()
        first = self.run_actions(*actions)
        self.assertTrue(all(r["ok"] and not r["already_claimed"] and r["quantity"] == 1 for r in first), first)
        after_first = self.stored_counts()
        expected_gain = {"apple": 3, "orange": 2, "pear": 2, "persimmon": 2}
        self.assertEqual({k: after_first[k] - before[k] for k in fruits}, expected_gain)
        # 別のプロセスで読み直しても、二度目は入手できません。
        again = self.run_actions(*actions)
        self.assertTrue(all(r["ok"] and r["already_claimed"] and r["quantity"] == 0 for r in again), again)
        self.assertEqual(self.stored_counts(), after_first)

    # {
    #   責務: [stored_counts: 保存された果物の個数を読みます]
    #   処理: [1: items.json の果物の個数を返し、無いIDは0とします]
    #   引数: [self: テストケース]
    #   戻り値: [result: 果物IDと個数（dict）]
    # }
    def stored_counts(self) -> dict:
        items = json.loads(self.items.read_text(encoding="utf-8"))["items"] if self.items.exists() else {}
        return {k: int(items.get(k, 0)) for k in ("apple", "orange", "pear", "persimmon")}


if __name__ == "__main__":
    unittest.main()
