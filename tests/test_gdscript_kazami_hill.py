"""風見の丘の地図を検査します。山道との行き来、歩けるマス、敵が出ないこと、ベンチ、旅人の贈り物を、地図データと実Godotで確かめます。"""

# {
#   責務: [test_gdscript_kazami_hill: 風見の丘の接続、到達、敵の表、ベンチ、旅人の贈り物を検査します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
#     BLOCKS: ブロック定義の辞書（dict）
#     HILL: 風見の丘の地図データ（dict）
#     MOUNTAIN: ロクター山道の地図データ（dict）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from collections import deque
from pathlib import Path

from kadoka_quest.data.savedata import SaveDataManager

import test_gdscript_roster as fixture

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
DIRECTIONS = ((1, 0), (-1, 0), (0, 1), (0, -1))
HILL_START = (22, 9)
HILL_EXIT = (23, 9)
MOUNTAIN_GATE = (0, 18)
MOUNTAIN_ARRIVAL = (1, 18)
MOUNTAIN_BRANCH = ((0, 18), (1, 18), (2, 18), (3, 18))
MOUNTAIN_ENTRANCE = (15, 34)
TREE = (11, 9)
SIGN = (14, 8)
BENCH = (18, 12)
TRAVELER = (8, 10)


# {
#   責務: [load_map: 地図の JSON を読みます]
#   処理: [1: data/maps/<map_id>/map.json を UTF-8 で読み、辞書として返します]
#   引数: [map_id: 地図のID（str）]
#   戻り値: [result: 地図データ（dict）]
# }
def load_map(map_id: str) -> dict:
    return json.loads((ROOT / "data" / "maps" / map_id / "map.json").read_text(encoding="utf-8"))


# {
#   責務: [load_blocks: ブロック定義をIDごとに読みます]
#   処理: [1: data/blocks の各JSONを読み、IDをキーにした辞書を返します]
#   引数: []
#   戻り値: [result: ブロック定義（dict）]
# }
def load_blocks() -> dict:
    blocks = {}
    for path in (ROOT / "data" / "blocks").glob("*.json"):
        block = json.loads(path.read_text(encoding="utf-8"))
        blocks[block["id"]] = block
    return blocks


BLOCKS = load_blocks()
HILL = load_map("kazami_hill")
MOUNTAIN = load_map("rokuta_mountain")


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
#   処理: [1: 範囲内で、ブロックが player_walkable で、blocking のイベントが無いかを確かめます]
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
    return BLOCKS[world["tiles"][y][x]]["player_walkable"] and cell not in blocking_cells(world)


# {
#   責務: [reachable: 開始マスから歩いて届くマスを幅優先で集めます]
#   処理: [1: 上下左右の歩けるマスを広げ、集めた座標の集合を返します]
#   引数: [
#     world: 地図データ（dict）
#     start: 開始座標（tuple）
#   ]
#   戻り値: [result: 届いた座標の集合（set of tuple）]
# }
def reachable(world: dict, start: tuple) -> set:
    seen = {start}
    queue = deque([start])
    while queue:
        x, y = queue.popleft()
        for dx, dy in DIRECTIONS:
            nxt = (x + dx, y + dy)
            if nxt in seen or not is_walkable(world, nxt):
                continue
            seen.add(nxt)
            queue.append(nxt)
    return seen


# {
#   責務: [event_by_id: IDでイベントを1件探します]
#   処理: [1: events からIDが一致する最初のイベントを返します]
#   引数: [
#     world: 地図データ（dict）
#     event_id: イベントID（str）
#   ]
#   戻り値: [result: イベント（dict）]
# }
def event_by_id(world: dict, event_id: str) -> dict:
    return next(event for event in world["events"] if event["id"] == event_id)


# {
#   責務: [adjacent_reachable: イベントの隣に、届く歩けるマスがあるかを判定します]
#   処理: [1: イベントの上下左右のマスが到達集合に入っているかを確かめます]
#   引数: [
#     cell: イベントの座標（tuple）
#     base: 到達できるマスの集合（set of tuple）
#   ]
#   戻り値: [result: 隣に届くマスが1つでもあれば真（bool）]
# }
def adjacent_reachable(cell: tuple, base: set) -> bool:
    x, y = cell
    return any((x + dx, y + dy) in base for dx, dy in DIRECTIONS)


# {
#   責務: [KazamiHillLayoutTests: 風見の丘の地図データを、実Godotなしで検査します]
#   フィールド: []
# }
class KazamiHillLayoutTests(unittest.TestCase):
    # {
    #   責務: [test_map_shape_and_identity_match_the_design: 検証: 地図のIDと名前、大きさ、開始位置、敵の出現表が設計どおりであること]
    #   処理: [1: 地図の識別子、24×18の大きさ、開始位置（22,9）、敵の出現表が空であることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_map_shape_and_identity_match_the_design(self) -> None:
        self.assertEqual((HILL["id"], HILL["display_name"]), ("kazami_hill", "風見の丘"))
        self.assertEqual((HILL["width"], HILL["height"]), (24, 18))
        self.assertEqual(len(HILL["tiles"]), 18)
        self.assertTrue(all(len(row) == 24 for row in HILL["tiles"]))
        self.assertEqual(HILL["start"], {"x": 22, "y": 9})
        self.assertEqual(HILL["spawns"], [], "敵の出現表は空です")

    # {
    #   責務: [test_outer_wall_has_only_the_east_exit: 検証: 外周は歩けないタイルで囲まれ、歩けるのは東の出入口だけであること]
    #   処理: [1: 外周のマスを調べ、歩けるマスが出入口の1つだけであることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_outer_wall_has_only_the_east_exit(self) -> None:
        width, height = HILL["width"], HILL["height"]
        edge = [(x, 0) for x in range(width)] + [(x, height - 1) for x in range(width)]
        edge += [(0, y) for y in range(height)] + [(width - 1, y) for y in range(height)]
        walkable_edge = [cell for cell in edge if is_walkable(HILL, cell)]
        self.assertEqual(walkable_edge, [HILL_EXIT])

    # {
    #   責務: [test_gate_connects_both_ways_to_walkable_cells: 検証: 山道と丘が互いに、歩けるマスへつながること]
    #   処理: [1: 山道の(0,18)の遷移先が丘の(22,9)、丘の(23,9)の遷移先が山道の(1,18)であることと、着く先が歩けることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_gate_connects_both_ways_to_walkable_cells(self) -> None:
        to_hill = event_by_id(MOUNTAIN, "to_kazami_hill")
        self.assertEqual((to_hill["x"], to_hill["y"]), MOUNTAIN_GATE)
        self.assertEqual(to_hill["type"], "transition")
        self.assertEqual(to_hill["target"], {"map_id": "kazami_hill", "x": HILL_START[0], "y": HILL_START[1]})
        to_mountain = event_by_id(HILL, "to_rokuta_mountain")
        self.assertEqual((to_mountain["x"], to_mountain["y"]), HILL_EXIT)
        self.assertEqual(to_mountain["type"], "transition")
        self.assertEqual(to_mountain["target"], {"map_id": "rokuta_mountain", "x": 1, "y": 18})
        self.assertTrue(is_walkable(HILL, HILL_START), "丘の着く先は歩けます")
        self.assertTrue(is_walkable(MOUNTAIN, MOUNTAIN_ARRIVAL), "山道の着く先は歩けます")
        self.assertNotIn(MOUNTAIN_ARRIVAL, {(event["x"], event["y"]) for event in MOUNTAIN["events"]})
        self.assertNotIn(HILL_START, {(event["x"], event["y"]) for event in HILL["events"]})

    # {
    #   責務: [test_mountain_branch_is_four_walkable_cells_from_the_entrance_road: 検証: 山道の横道が4マスの歩けるマスで、入口から届くこと]
    #   処理: [1: 横道の4マスが path であり、入口から届く集合に入ることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_mountain_branch_is_four_walkable_cells_from_the_entrance_road(self) -> None:
        for cell in MOUNTAIN_BRANCH:
            self.assertEqual(MOUNTAIN["tiles"][cell[1]][cell[0]], "path", cell)
        self.assertIn(MOUNTAIN_BRANCH[-1], reachable(MOUNTAIN, MOUNTAIN_ENTRANCE))
        self.assertIn(MOUNTAIN_ARRIVAL, reachable(MOUNTAIN, MOUNTAIN_ENTRANCE))

    # {
    #   責務: [test_every_event_is_reachable_from_the_entrance: 検証: 木、看板、ベンチ、旅人、出口の全てへ入口から歩いて届くこと]
    #   処理: [1: 入口から届くマスを集め、各イベントの隣に届くマスがあることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_every_event_is_reachable_from_the_entrance(self) -> None:
        base = reachable(HILL, HILL_START)
        for event in HILL["events"]:
            cell = (event["x"], event["y"])
            with self.subTest(event=event["id"]):
                self.assertTrue(cell in base or adjacent_reachable(cell, base), event["id"])

    # {
    #   責務: [test_tree_is_a_big_tree_in_open_grass: 検証: 中央の木は48×48の大きな木の目印で、幹のマスが blocking のイベントであり、まわりの3×3マスは草地であること]
    #   処理: [1: 木のイベントの marker と blocking を確かめ、幹のマスの真上から3×3マスが草地で、森のタイルが無いことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_tree_is_a_big_tree_in_open_grass(self) -> None:
        tree = event_by_id(HILL, "kazami_tree")
        self.assertEqual((tree["marker"], (tree["x"], tree["y"]), tree.get("blocking")), ("big_tree", TREE, True))
        self.assertEqual(HILL["tiles"][TREE[1]][TREE[0]], "grass")
        cells = [(x, y) for y in range(TREE[1] - 2, TREE[1] + 1) for x in range(TREE[0] - 1, TREE[0] + 2)]
        for x, y in cells:
            self.assertEqual(HILL["tiles"][y][x], "grass", (x, y))
        self.assertFalse(any(block == "forest" for row in HILL["tiles"] for block in row), "森のタイルは使いません")

    # {
    #   責務: [test_big_tree_is_fully_visible_from_the_entrance: 検証: 入口から見える画面の中に、大きな木の3×3マス全部が入ること]
    #   処理: [1: 入口の位置からカメラの左上を求め（field_view と同じ式）、木の3×3マスが画面の中に全部入ることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_big_tree_is_fully_visible_from_the_entrance(self) -> None:
        columns, rows = 15, 7  # 960×448の画面を64px（1マス）で数えた大きさです。
        camera_x = min(max(HILL_START[0] - (columns >> 1), 0), max(0, HILL["width"] - columns))
        camera_y = min(max(HILL_START[1] - (rows >> 1), 0), max(0, HILL["height"] - rows))
        for x in range(TREE[0] - 1, TREE[0] + 2):
            for y in range(TREE[1] - 2, TREE[1] + 1):
                self.assertTrue(camera_x <= x < camera_x + columns and camera_y <= y < camera_y + rows, (x, y))

    # {
    #   責務: [test_sign_names_the_three_directions: 検証: 看板が北のメタル渓谷、西の新緑の森、南のロクター村を示すこと]
    #   処理: [1: 看板の文の中に、北・西・南と、3つの行き先の名前があることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_sign_names_the_three_directions(self) -> None:
        sign = event_by_id(HILL, "kazami_sign")
        self.assertEqual((sign["type"], (sign["x"], sign["y"])), ("message", SIGN))
        self.assertTrue(sign.get("blocking"))
        for word in ("北", "メタル渓谷", "西", "新緑の森", "南", "ロクター村"):
            self.assertIn(word, sign["text"])

    # {
    #   責務: [test_bench_is_a_free_inn_and_traveler_gives_water_once: 検証: ベンチが無料で全快の宿屋で、旅人のまほうの水は一度だけであること]
    #   処理: [1: ベンチが inn で blocking が偽、旅人が person の give_item（magic_water 1個、once 真）であることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_bench_is_a_free_inn_and_traveler_gives_water_once(self) -> None:
        bench = event_by_id(HILL, "kazami_bench")
        self.assertEqual((bench["type"], (bench["x"], bench["y"]), bench.get("blocking", False)), ("inn", BENCH, False))
        inns = [event for event in HILL["events"] if event.get("type") == "inn"]
        self.assertEqual(len(inns), 1)
        traveler = event_by_id(HILL, "kazami_traveler")
        self.assertEqual((traveler["marker"], (traveler["x"], traveler["y"])), ("person", TRAVELER))
        spec = traveler["then"]
        self.assertEqual(spec["type"], "give_item")
        self.assertEqual((spec["item_id"], spec["quantity"], spec["once"]), ("magic_water", 1, True))
        self.assertEqual(spec["claimed_text"], "いい眺めだろう。ゆっくりしていくといいよ。")
        self.assertLessEqual(abs(TRAVELER[0] - TREE[0]) + abs(TRAVELER[1] - TREE[1]), 4, "旅人は木の近くにいます")
        self.assertLess(TRAVELER[0], 9, "旅人は入口から見た初めの画面（左端が x=9）の外にいます")
        self.assertEqual(bench.get("marker"), "bench", "ベンチの絵を使います")

    # {
    #   責務: [test_no_enemy_spawns_in_hill: 検証: 丘では敵の出現表が空で、歩いても戦闘が始まらないこと]
    #   処理: [1: 丘の地図の spawns が空であることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_no_enemy_spawns_in_hill(self) -> None:
        self.assertEqual(HILL["spawns"], [])


# {
#   責務: [KazamiHillGodotTests: 風見の丘のベンチと旅人を、実Godotのprobeで検査します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real kazami hill probes")
class KazamiHillGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_gd: 実Godotで指定のスクリプトを、隔離した保存先で実行します]
    #   処理: [1: import後に専用セーブ領域でスクリプトを実行します]
    #   引数: [
    #     self: テストケース
    #     script: res://からのスクリプトパス（str）
    #     inn_map: 宿屋の地図ID（str | None）
    #   ]
    #   戻り値: [result: 実行結果（CompletedProcess）]
    # }
    def run_gd(self, script: str, inn_map: str | None = None):
        godot = str(fixture.GODOT)
        imported = subprocess.run(
            [godot, "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_SAVE_DIR=str(self.legacy),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
            KADOKA_INN_MAP=inn_map or "",
        )
        return subprocess.run(
            [godot, "--headless", "--path", str(ROOT / "gdscript"), "--script", script],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )

    # {
    #   責務: [test_bench_heals_the_party_in_kazami_hill: 検証: 風見の丘のベンチで、減ったHPが保存で全快に戻ること]
    #   処理: [1: 減ったHPの保存を作り、丘のベンチ（宿屋イベント）を実Godotで処理して、地図の宿屋と一致し、文言と保存内容を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_bench_heals_the_party_in_kazami_hill(self) -> None:
        self.seed_record("m1")
        self.seed_state(
            current_party=["m1"],
            party_resources={"m1": {"hp": 3, "mp": 0}},
            revive_point={"map_id": "starting_town", "x": 18, "y": 11, "name": "はじまりの街の教会"},
        )
        result = self.run_gd("res://tests/run_rokuta_inn_probe.gd", "kazami_hill")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_ROKUTA_INN_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload["map_id"], "kazami_hill")
        self.assertEqual(payload["inn"], event_by_id(HILL, "kazami_bench"))
        self.assertEqual(payload["saved_before"]["party_resources"], {"m1": {"hp": 3, "mp": 0}})
        self.assertEqual(payload["status_first"], payload["inn"]["text"])
        self.assertEqual(payload["saved_after"]["party_resources"], {}, "保存値が消えて全快に戻る")

    # {
    #   責務: [test_traveler_gives_magic_water_once: 検証: 旅人のまほうの水は1個だけ入手でき、読み直した後は入手できないこと]
    #   処理: [1: 旅人の then を実Godotの地図アイテム処理で2回実行し、1回目は1個入手、2回目は入手済みになることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_traveler_gives_magic_water_once(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-kazami-traveler-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        profile = SaveDataManager(self.root / "saves").create("default")
        items = profile / "items" / "items.json"
        spec = event_by_id(HILL, "kazami_traveler")["then"]
        actions = [{"kind": "give_once", "spec": spec, "claim_key": "kazami_hill/kazami_traveler"}]
        first = self.run_actions(profile, actions)
        self.assertTrue(first[0]["ok"] and not first[0]["already_claimed"] and first[0]["quantity"] == 1, first)
        after_first = json.loads(items.read_text(encoding="utf-8"))["items"]
        self.assertEqual(after_first.get("magic_water"), 1)
        again = self.run_actions(profile, actions)
        self.assertTrue(again[0]["ok"] and again[0]["already_claimed"] and again[0]["quantity"] == 0, again)
        self.assertEqual(json.loads(items.read_text(encoding="utf-8"))["items"], after_first)

    # {
    #   責務: [run_actions: 実Godotの地図アイテム処理probeで操作を順に実行し、結果の一覧を受け取ります]
    #   処理: [1: 要求ファイルを書き、probeを起動して、終了コードと結果行を確認します]
    #   引数: [
    #     self: テストケース
    #     profile: 保存先のプロファイル（Path）
    #     actions: 操作の一覧（list）
    #   ]
    #   戻り値: [result: 操作ごとの結果（list）]
    # }
    def run_actions(self, profile: Path, actions: list) -> list:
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


if __name__ == "__main__":
    unittest.main()
