"""ロクター山道の地図を検査します。歩行・合流・敵の出方・宿屋・宝箱を、地図データと実Godotで確かめます。"""

# {
#   責務: [test_gdscript_rokuta_mountain: 山道の到達、脇道の合流、村との往来、安全地帯、敵の表、宿屋、宝箱を検査します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
#     BLOCKS: ブロック定義の辞書（dict）
#     MOUNTAIN: ロクター山道の地図データ（dict）
#     VILLAGE: ロクター村の地図データ（dict）
#     TOWN: はじまりの街の地図データ（dict）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
import random
import shutil
import subprocess
import tempfile
import unittest
from collections import deque
from pathlib import Path

from kadoka_engine.field_engine import FieldEngine
from kadoka_engine.hidden_enemy_controller import HiddenEnemyController
from kadoka_quest.data.savedata import SaveDataManager

import test_gdscript_roster as fixture

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
DIRECTIONS = ((1, 0), (-1, 0), (0, 1), (0, -1))
ENTRANCE = (15, 34)
SUMMIT_INN = (10, 3)
ROCKFALL_SIGN = (8, 2)
CHEST = (22, 15)
SAFE_POCKETS = (
    (13, 33),
    (14, 33),
    (15, 33),
    (16, 33),
    (17, 33),
    (13, 34),
    (14, 34),
    (15, 34),
    (16, 34),
    (17, 34),
    (18, 34),
    (19, 34),
)
SUMMIT_POCKET = [(x, y) for y in range(2, 5) for x in range(6, 11)]
BRANCH = ((20, 16), (20, 17), (21, 16), (22, 16), (23, 16), (24, 16))
EXPECTED_SPAWNS = (
    ("hane_nezumi", 35, 9, 12),
    ("hidaneko", 30, 10, 13),
    ("ghost", 20, 10, 14),
    ("kokedama", 15, 9, 12),
)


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
MOUNTAIN = load_map("rokuta_mountain")
VILLAGE = load_map("rokuta_village")
TOWN = load_map("starting_town")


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
#   処理: [1: 上下左右の歩けるマスを広げ、除外マスは通らずに集めます]
#   引数: [
#     world: 地図データ（dict）
#     start: 開始座標（tuple）
#     removed: ふさぐ座標の1つ（tuple）、複数の座標の集合（set of tuple）、またはなし（None）
#   ]
#   戻り値: [result: 届いた座標の集合（set of tuple）]
# }
def reachable(world: dict, start: tuple, removed: tuple | set | None = None) -> set:
    # 1つの座標は tuple、複数はsetで受けます。どちらも探索の中で通らないマスとして扱います。
    if removed is None:
        blocked = set()
    elif isinstance(removed, tuple):
        blocked = {removed}
    else:
        blocked = set(removed)
    seen = {start}
    queue = deque([start])
    while queue:
        x, y = queue.popleft()
        for dx, dy in DIRECTIONS:
            nxt = (x + dx, y + dy)
            if nxt in seen or nxt in blocked or not is_walkable(world, nxt):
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
#   責務: [neighbours_reach: 対象マスの上下左右のどれかが届く範囲に入るかを判定します]
#   処理: [1: 対象の四方と自分自身を見て、届く集合に含まれるものがあるかを確かめます]
#   引数: [
#     cell: 対象の座標（tuple）
#     base: 届いたマスの集合（set of tuple）
#   ]
#   戻り値: [result: 届くなら真（bool）]
# }
def neighbours_reach(cell: tuple, base: set) -> bool:
    x, y = cell
    return any((x + dx, y + dy) in base for dx, dy in DIRECTIONS + ((0, 0),))


# {
#   責務: [controller_for: 地図を敵の出現の判定に渡すコントローラを作ります]
#   処理: [1: 地図とブロック定義からFieldEngineを作り、HiddenEnemyControllerへ設定します]
#   引数: [
#     world: 地図データ（dict）
#     seed: 乱数の種（int）
#   ]
#   戻り値: [result: 設定済みのHiddenEnemyController]
# }
def controller_for(world: dict, seed: int) -> HiddenEnemyController:
    controller = HiddenEnemyController(FieldEngine(world, BLOCKS), random.Random(seed))
    controller.set_world(world, BLOCKS)
    return controller


# {
#   責務: [MountainLayoutTests: ロクター山道の到達・合流・往来・安全地帯・敵の表を検査します]
#   フィールド: []
# }
class MountainLayoutTests(unittest.TestCase):
    # {
    #   責務: [test_map_shape_and_blocks_are_known: 検証: 32×36の大きさで、全マスが既存のブロックです]
    #   処理: [1: 大きさと行数・列数を確かめ、各マスのブロックIDがdata/blocksにあることを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_map_shape_and_blocks_are_known(self) -> None:
        self.assertEqual((MOUNTAIN["width"], MOUNTAIN["height"]), (32, 36))
        self.assertEqual(len(MOUNTAIN["tiles"]), 36)
        for row in MOUNTAIN["tiles"]:
            self.assertEqual(len(row), 32)
            self.assertTrue(all(block_id in BLOCKS for block_id in row))

    # {
    #   責務: [test_targets_are_reachable_from_entrance: 検証: 入口、山小屋、看板、宝箱、脇道の両端へ入口から歩いて届きます]
    #   処理: [1: 入口から届くマスを集め、各対象の四方のどれかが届くことを確認します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_targets_are_reachable_from_entrance(self) -> None:
        base = reachable(MOUNTAIN, ENTRANCE)
        self.assertTrue(neighbours_reach(SUMMIT_INN, base), "山小屋")
        self.assertTrue(neighbours_reach(ROCKFALL_SIGN, base), "岩崩れの看板")
        self.assertTrue(neighbours_reach(CHEST, base), "宝箱")
        self.assertTrue(neighbours_reach((20, 18), base), "脇道の入口")
        self.assertTrue(neighbours_reach((25, 16), base), "脇道の合流点")
        self.assertTrue(neighbours_reach((15, 35), base), "村への出口")

    # {
    #   責務: [test_branch_rejoins_main_road: 検証: 脇道は本道から出て本道へ合流し、本道の一部がふさがっても脇道から先へ進めます]
    #   処理: [1: 脇道の両端が本道に接すること、合流点が入口側より先にあること、本道の1マスを除いても合流点へ届くことを確かめます。本道の接続は探索の段階で脇道のマスを除きます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_branch_rejoins_main_road(self) -> None:
        self.assertEqual(sorted(BRANCH), sorted(cell for cell in BRANCH if MOUNTAIN["tiles"][cell[1]][cell[0]] == "path"))
        branch = set(BRANCH)
        main_start, main_end = (20, 18), (25, 16)
        self.assertIn(main_start, reachable(MOUNTAIN, ENTRANCE, removed=branch))
        self.assertIn(main_end, reachable(MOUNTAIN, ENTRANCE, removed=branch))
        self.assertLess(main_end[1], main_start[1], "合流点は入口側より先（北）にあります")
        self.assertLessEqual(len(BRANCH), 6, "脇道は短いままです")
        self.assertIn(
            main_end, reachable(MOUNTAIN, main_start, removed=(23, 18)), "本道の1マスをふさいでも脇道から先へ進めます"
        )

    # {
    #   責務: [test_main_road_has_no_dead_ends_except_the_summit: 検証: 入口から届く道に、頂上の安全地帯と入口の出口以外の行き止まりがありません]
    #   処理: [1: 入口から届くマスのうち、安全地帯と出口を除いて歩ける隣が1つ以下のマスを数えます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_main_road_has_no_dead_ends_except_the_summit(self) -> None:
        base = reachable(MOUNTAIN, ENTRANCE)
        dead_ends = []
        for x, y in sorted(base):
            if (x, y) in SAFE_POCKETS or (x, y) in SUMMIT_POCKET or (x, y) in ((15, 35), (0, 18)):
                continue
            open_sides = sum(1 for dx, dy in DIRECTIONS if (x + dx, y + dy) in base)
            if open_sides <= 1:
                dead_ends.append((x, y))
        self.assertEqual(dead_ends, [], "行き止まりは頂上の山小屋側だけにします")

    # {
    #   責務: [test_village_and_mountain_connect_both_ways: 検証: 村の東門と山道の南の入口が互いに歩けるマスへつながります]
    #   処理: [1: 村の(35,12)の遷移先が山道の(15,34)、山道の(15,35)の遷移先が村の(34,12)であることと、着く先が歩けることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_village_and_mountain_connect_both_ways(self) -> None:
        to_mountain = event_by_id(VILLAGE, "to_rokuta_mountain")
        to_village = event_by_id(MOUNTAIN, "to_rokuta_village")
        self.assertEqual((to_mountain["x"], to_mountain["y"]), (35, 12))
        self.assertEqual(to_mountain["target"], {"map_id": "rokuta_mountain", "x": 15, "y": 34})
        self.assertEqual((to_village["x"], to_village["y"]), (15, 35))
        self.assertEqual(to_village["target"], {"map_id": "rokuta_village", "x": 34, "y": 12})
        self.assertTrue(is_walkable(MOUNTAIN, ENTRANCE))
        self.assertTrue(is_walkable(VILLAGE, (34, 12)))
        self.assertTrue(is_walkable(VILLAGE, (35, 12)))
        self.assertTrue(is_walkable(MOUNTAIN, (15, 35)))

    # {
    #   責務: [test_safe_zones_are_not_sighted_by_enemies: 検証: 入口と山小屋の内側のマスは、敵が通れるマスからの視線も接触も届きません]
    #   処理: [1: 安全地帯のうち、敵が通れるマスに接していないマス（内側）について、敵の通れる全マスから視線が通らず、隣に敵の通れるマスが無いことを確かめます。道に接する縁のマスは別に一覧にします]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_safe_zones_are_not_sighted_by_enemies(self) -> None:
        controller = controller_for(MOUNTAIN, 1)
        enemy_cells = [
            (x, y)
            for y, row in enumerate(MOUNTAIN["tiles"])
            for x, block_id in enumerate(row)
            if BLOCKS[block_id]["enemy_walkable"]
        ]
        for cell in SAFE_POCKETS + tuple(SUMMIT_POCKET):
            if any((cell[0] + dx, cell[1] + dy) in enemy_cells for dx, dy in DIRECTIONS):
                continue  # 道に接する縁は下のテストで扱います。
            for enemy in enemy_cells:
                self.assertFalse(
                    controller.sees_player({"x": enemy[0], "y": enemy[1]}, cell),
                    f"{cell} が {enemy} から見える",
                )

    # {
    #   責務: [test_safe_zone_edges_only_touch_the_road: 検証: 安全地帯の縁は、本道の入口側の道に接するマスだけです]
    #   処理: [1: 安全地帯の各マスの隣のうち、ブロック定義で敵が通れるマスを集め、期待する縁の組と一致することを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_safe_zone_edges_only_touch_the_road(self) -> None:
        edges = []
        for cell in SAFE_POCKETS + tuple(SUMMIT_POCKET):
            for dx, dy in DIRECTIONS:
                nxt = (cell[0] + dx, cell[1] + dy)
                if BLOCKS[MOUNTAIN["tiles"][nxt[1]][nxt[0]]]["enemy_walkable"]:
                    edges.append((cell, nxt))
        # 村への出口(15,35)は地図の外縁にあり、敵の通れるマスからは届かない行き止まりです。
        self.assertEqual(sorted(edges), sorted([((15, 34), (15, 35)), ((19, 34), (20, 34))]))

    # {
    #   責務: [test_no_monster_spawns_near_safe_zones: 検証: 入口と山小屋の近く（四マス以内）には、敵が湧くマスがありません]
    #   処理: [1: 乱数の種を変えて敵を湧かせ、敵が1体以上湧いたうえで、どの敵も安全地帯から四マス以内にいないことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_no_monster_spawns_near_safe_zones(self) -> None:
        for seed in range(1, 31):
            for start in (ENTRANCE, SUMMIT_INN):
                controller = controller_for(MOUNTAIN, seed)
                controller.reset(start, {}, 0)
                self.assertTrue(
                    controller.monsters, f"seed={seed} start={start} 敵が湧いていません（距離の検査が空になるため）"
                )
                for monster in controller.monsters:
                    distance = abs(monster["x"] - start[0]) + abs(monster["y"] - start[1])
                    self.assertGreater(distance, 4, f"seed={seed} start={start} monster={monster['x'], monster['y']}")

    # {
    #   責務: [test_spawn_table_matches_design: 検証: 出る敵の種族・重み・レベルが設計の表と一致します]
    #   処理: [1: 出現表を種族・重み・最小最大レベルの組に直して、設計の表と比べます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_spawn_table_matches_design(self) -> None:
        table = tuple(
            (spawn["species_id"], spawn["weight"], spawn["min_level"], spawn["max_level"]) for spawn in MOUNTAIN["spawns"]
        )
        self.assertEqual(table, EXPECTED_SPAWNS)
        controller = controller_for(MOUNTAIN, 7)
        controller.reset(ENTRANCE, {}, 0)
        self.assertTrue(controller.monsters, "山道の森から敵が湧きます")
        for monster in controller.monsters:
            self.assertIn(monster["spawn"]["species_id"], {row[0] for row in EXPECTED_SPAWNS})

    # {
    #   責務: [test_events_match_the_design: 検証: 宝箱・山小屋・岩崩れの看板・出口が設計どおりの種類と中身です]
    #   処理: [1: 各イベントの種類、座標、中身を確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_events_match_the_design(self) -> None:
        inn = event_by_id(MOUNTAIN, "rokuta_mountain_inn")
        self.assertEqual((inn["type"], inn["x"], inn["y"], inn["blocking"]), ("inn", 10, 3, False))
        sign = event_by_id(MOUNTAIN, "rokuta_mountain_rockfall_sign")
        self.assertEqual((sign["type"], sign["x"], sign["y"]), ("message", 8, 2))
        self.assertIn("メタル渓谷", sign["text"])
        chest = event_by_id(MOUNTAIN, "treasure_chest_rokuta_mountain")
        self.assertEqual((chest["x"], chest["y"], chest["marker"]), (22, 15, "chest"))
        self.assertEqual(chest["then"]["type"], "give_item")
        self.assertEqual(chest["then"]["item_id"], "herb_plus")
        self.assertEqual(chest["then"]["quantity"], 1)
        self.assertTrue(chest["then"]["once"])
        self.assertEqual(MOUNTAIN["start"], {"x": 15, "y": 34})

    # {
    #   責務: [test_each_town_has_one_inn_on_a_walkable_cell: 検証: 3つの地図にそれぞれ宿屋が1つあり、歩けるマスで、宿屋のせいで通れなくならないこと]
    #   処理: [1: 地図ごとに宿屋の数と座標を数え、歩けること、ほかの地点を塞がないことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_each_town_has_one_inn_on_a_walkable_cell(self) -> None:
        for world, cell in ((TOWN, (27, 20)), (VILLAGE, (21, 3)), (MOUNTAIN, SUMMIT_INN)):
            inns = [event for event in world["events"] if event.get("type") == "inn"]
            self.assertEqual(len(inns), 1, world["id"])
            self.assertEqual((inns[0]["x"], inns[0]["y"]), cell, world["id"])
            self.assertFalse(inns[0].get("blocking", False), world["id"])
            self.assertTrue(is_walkable(world, cell), world["id"])
            start = (world["start"]["x"], world["start"]["y"])
            self.assertIn(cell, reachable(world, start), world["id"])


# {
#   責務: [MountainGodotTests: 宿屋・宝箱を実Godotで検査します]
#   フィールド: [
#     root: テスト専用の作業フォルダ（Path）
#   ]
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real rokuta probes")
class MountainGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_gd: 資源をimportしてから指定のGDScriptを実行し、標準出力と終了コードを返します]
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
    #   責務: [test_inn_in_each_town_heals_the_party: 検証: 3つの地図の宿屋で、減ったHPが保存で全快に戻ります]
    #   処理: [1: 地図ごとに減ったHPの保存を作り、宿屋イベントを処理して、実Godotが処理した宿屋が地図データの宿屋と一致するか、保存内容と表示文を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_inn_in_each_town_heals_the_party(self) -> None:
        for map_id in ("starting_town", "rokuta_village", "rokuta_mountain"):
            with self.subTest(map_id=map_id):
                self.seed_record("m1")
                self.seed_state(
                    current_party=["m1"],
                    party_resources={"m1": {"hp": 3, "mp": 0}},
                    revive_point={"map_id": "starting_town", "x": 18, "y": 11, "name": "はじまりの街の教会"},
                )
                result = self.run_gd("res://tests/run_rokuta_inn_probe.gd", map_id)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertNotIn("SCRIPT ERROR", result.stderr)
                lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_ROKUTA_INN_RESULT=")]
                self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
                payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
                self.assertEqual(payload["map_id"], map_id)
                expected_inn = next(event for event in load_map(map_id)["events"] if event.get("type") == "inn")
                self.assertEqual(payload["inn"], expected_inn, "実Godotが処理した宿屋が地図データの宿屋と一致する")
                self.assertEqual(payload["saved_before"]["party_resources"], {"m1": {"hp": 3, "mp": 0}})
                self.assertEqual(payload["status_first"], payload["inn"]["text"], "各地図の宿屋の文言を表示する")
                self.assertEqual(payload["saved_after"]["party_resources"], {}, "保存値が消えて全快に戻る")

    # {
    #   責務: [test_mountain_chest_gives_one_upper_medicine_once: 検証: 山道の宝箱は上やくそうを1個だけ入手でき、読み直した後は入手できません]
    #   処理: [1: 宝箱の then.type が give_item であることを確かめ、宝箱のイベントを実Godotで処理して、個数1と取得済みを確かめます。別の処理で読み直しても二度目は入手できません]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_mountain_chest_gives_one_upper_medicine_once(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-rokuta-chest-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        profile = SaveDataManager(self.root / "saves").create("default")
        items = profile / "items" / "items.json"
        spec = event_by_id(MOUNTAIN, "treasure_chest_rokuta_mountain")["then"]
        self.assertEqual(spec["type"], "give_item")
        actions = [{"kind": "give_once", "spec": spec, "claim_key": "rokuta_mountain/treasure_chest_rokuta_mountain"}]
        first = self.run_actions(profile, actions)
        self.assertTrue(first[0]["ok"] and not first[0]["already_claimed"] and first[0]["quantity"] == 1, first)
        after_first = json.loads(items.read_text(encoding="utf-8"))["items"]
        self.assertEqual(after_first.get("herb_plus"), 1)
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
