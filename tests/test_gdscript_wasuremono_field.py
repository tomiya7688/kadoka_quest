"""忘れもの原っぱの地図を検査します。森との行き来、歩けるマス、到達、落とし物、道具の一度だけの入手、仲間で変わる文を、地図データと実Godotで確かめます。"""

# {
#   責務: [test_gdscript_wasuremono_field: 忘れもの原っぱの接続、到達、敵の無さ、落とし物の絵、道具の一度きり、party_textsを検査します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
#     FIELD: 忘れもの原っぱの地図データ（dict）
#     FOREST: 新緑の森の地図データ（dict）
#     OBJECTS: 置物の定義（dict）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
import zlib
from collections import deque
from pathlib import Path

from kadoka_quest.data.savedata import SaveDataManager

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
DIRECTIONS = ((1, 0), (-1, 0), (0, 1), (0, -1))
FIELD_START = (13, 16)
FIELD_GATE = (13, 17)
FOREST_EXIT = (28, 0)
FOREST_ARRIVAL = (28, 1)
FOREST_WALKABLE_BEFORE = 1245  # 変更前の新緑の森で歩けるマス数（grassとpathの数）
LOST_ITEMS = ("lone_shoe", "broken_sign", "old_box", "lost_bag", "rope_coil", "rusty_kettle")


# {
#   責務: [load_map: 地図のJSONを読みます]
#   処理: [1: data/maps/<map_id>/map.json をUTF-8で読み、辞書として返します]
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


# {
#   責務: [event_by_id: 地図のイベントをIDで探します]
#   処理: [1: イベント一覧から一致するIDの最初の項目を返します]
#   引数: [
#     world: 地図データ（dict）
#     event_id: イベントID（str）
#   ]
#   戻り値: [result: イベント（dict）。無ければ例外]
# }
def event_by_id(world: dict, event_id: str) -> dict:
    return next(event for event in world["events"] if event["id"] == event_id)


# {
#   責務: [walkable_cells: 地図の歩けるマスの集合を返します]
#   処理: [1: 地形ブロックのplayer_walkableがtrueのマスを集めます]
#   引数: [
#     world: 地図データ（dict）
#     blocks: ブロック定義（dict）
#   ]
#   戻り値: [result: (x, y) の集合（set）]
# }
def walkable_cells(world: dict, blocks: dict) -> set:
    cells = set()
    for y, row in enumerate(world["tiles"]):
        for x, tile in enumerate(row):
            if blocks[tile]["player_walkable"]:
                cells.add((x, y))
    return cells


# {
#   責務: [png_size_and_pixels: PNGの幅・高さと、透明でない画素数を読みます]
#   処理: [
#     1: PNGのIHDRから幅と高さを読みます
#     2: IDATを展開し、各画素のアルファが0より大きい数を数えます
#   ]
#   引数: [path: PNGのパス（Path）]
#   戻り値: [result: (幅, 高さ, 不透明画素数) のタプル（tuple）]
# }
def png_size_and_pixels(path: Path) -> tuple:
    data = path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", path
    width, height, depth, color_type = struct.unpack(">IIBB", data[16:26])
    idat = b""
    offset = 8
    while offset < len(data):
        length, kind = struct.unpack(">I4s", data[offset : offset + 8])
        if kind == b"IDAT":
            idat += data[offset + 8 : offset + 8 + length]
        offset += 12 + length
    channels = {6: 4, 2: 3, 3: 1}[color_type]
    # パレット形式は、tRNSの各色の透明度で画素の不透明さを決めます（無ければ全色不透明）。
    alphas: list[int] = []
    offset = 8
    while offset < len(data):
        length, kind = struct.unpack(">I4s", data[offset : offset + 8])
        if kind == b"tRNS":
            alphas = list(data[offset + 8 : offset + 8 + length])
        offset += 12 + length
    raw = zlib.decompress(idat)
    stride = width * channels
    opaque = 0
    previous = bytearray(stride)
    position = 0
    for _ in range(height):
        filter_type = raw[position]
        line = bytearray(raw[position + 1 : position + 1 + stride])
        position += 1 + stride
        # フィルタを戻して、画素のアルファを読みます（この画像は既定のフィルタ0〜4のどれでも読めるようにします）。
        for index in range(stride):
            left = line[index - channels] if index >= channels else 0
            up = previous[index]
            upleft = previous[index - channels] if index >= channels else 0
            if filter_type == 1:
                line[index] = (line[index] + left) & 255
            elif filter_type == 2:
                line[index] = (line[index] + up) & 255
            elif filter_type == 3:
                line[index] = (line[index] + (left + up) // 2) & 255
            elif filter_type == 4:
                p = left + up - upleft
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - upleft)
                pred = left if pa <= pb and pa <= pc else (up if pb <= pc else upleft)
                line[index] = (line[index] + pred) & 255
        if channels == 4:
            opaque += sum(1 for alpha in line[3::4] if alpha > 0)
        elif channels == 1:
            opaque += sum(1 for index in line if (alphas[index] if index < len(alphas) else 255) > 0)
        else:
            opaque += width
        previous = line
    return width, height, opaque


FIELD = load_map("wasuremono_field")
FOREST = load_map("fresh_forest")
BLOCKS = load_blocks()
OBJECTS = json.loads((ROOT / "data" / "objects" / "objects.json").read_text(encoding="utf-8"))["objects"]
# 調べられる置物と、その置物と同じマスにあるイベント（目印なし・通行停止）の対応です。
SEARCHABLE = {
    "wasuremono_shoe": "lone_shoe",
    "wasuremono_sign": "broken_sign",
    "wasuremono_kettle": "rusty_kettle",
    "wasuremono_bag": "lost_bag",
}


# {
#   責務: [path_cells: 道（path）のマスの集合を返します]
#   処理: [1: 地形がpathのマスを集めます]
#   引数: [world: 地図データ（dict）]
#   戻り値: [result: (x, y) の集合（set）]
# }
def path_cells(world: dict) -> set:
    return {(x, y) for y, row in enumerate(world["tiles"]) for x, tile in enumerate(row) if tile == "path"}


# {
#   責務: [reach_within: 指定した広さの中で、入口から四方向に届くマスを返します]
#   処理: [1: start から、allowed に含まれ、blocked に含まれないマスだけを広げます]
#   引数: [
#     start: 出発マス（tuple）
#     allowed: 通ってよいマスの集合（set）
#     blocked: 通れないマスの集合（set）
#   ]
#   戻り値: [result: 届くマスの集合（set）]
# }
def reach_within(start: tuple, allowed: set, blocked: set) -> set:
    seen = {start}
    queue = deque([start])
    while queue:
        x, y = queue.popleft()
        for dx, dy in DIRECTIONS:
            nxt = (x + dx, y + dy)
            if nxt in allowed and nxt not in seen and nxt not in blocked:
                seen.add(nxt)
                queue.append(nxt)
    return seen


# {
#   責務: [blocking_cells: 通行を止めるイベントのマスを返します]
#   処理: [1: blocking が真のイベントの座標を集めます]
#   引数: [world: 地図データ（dict）]
#   戻り値: [result: (x, y) の集合（set）]
# }
def blocking_cells(world: dict) -> set:
    return {(e["x"], e["y"]) for e in world["events"] if e.get("blocking")}


# {
#   責務: [subprocess_head_forest: 変更前の新緑の森の地図をgitの履歴から読みます。履歴が読めない時はNoneを返します]
#   処理: [1: HEADの data/maps/fresh_forest/map.json を読み、辞書にします。失敗時はNoneにします]
#   引数: []
#   戻り値: [result: 変更前の森の地図データ（dict）またはNone]
# }
def subprocess_head_forest() -> dict | None:
    try:
        text = subprocess.run(
            ["git", "show", "HEAD:data/maps/fresh_forest/map.json"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=True,
            timeout=30,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    return json.loads(text)


# {
#   責務: [WasuremonoFieldDataTests: 地図データの形、接続、到達、道の一周、置物と調べ物の対応、案内の立て札を検査します]
#   フィールド: []
# }
class WasuremonoFieldDataTests(unittest.TestCase):
    # {
    #   責務: [test_map_shape_and_identity_match_the_design: 地図のIDと大きさ、入口、敵の無さを確かめます]
    #   処理: [1: IDと名前、26×18マス、入口の位置、spawnsが空で入口が道であることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_map_shape_and_identity_match_the_design(self) -> None:
        self.assertEqual(FIELD["id"], "wasuremono_field")
        self.assertEqual(FIELD["display_name"], "忘れもの原っぱ")
        self.assertEqual((FIELD["width"], FIELD["height"]), (26, 18))
        self.assertEqual(len(FIELD["tiles"]), 18)
        self.assertTrue(all(len(row) == 26 for row in FIELD["tiles"]))
        self.assertEqual((FIELD["start"]["x"], FIELD["start"]["y"]), FIELD_START)
        self.assertEqual(FIELD["spawns"], [])
        self.assertEqual(FIELD["tiles"][FIELD_START[1]][FIELD_START[0]], "path")

    # {
    #   責務: [test_outer_wall_has_only_the_south_gate: 外周は壁で、南の入口だけが開いていることを確かめます]
    #   処理: [1: 外周の全マスを見て、入口（13,17）以外が壁であることを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_outer_wall_has_only_the_south_gate(self) -> None:
        tiles = FIELD["tiles"]
        border = [(x, 0) for x in range(26)] + [(x, 17) for x in range(26)]
        border += [(0, y) for y in range(18)] + [(25, y) for y in range(18)]
        for x, y in border:
            self.assertEqual(tiles[y][x], "path" if (x, y) == FIELD_GATE else "wall", (x, y))

    # {
    #   責務: [test_gate_connects_both_ways_to_walkable_cells: 南の入口と森の出口が互いの1マス内側へつながることを確かめます]
    #   処理: [
    #     1: 原っぱの入口イベントが森の (28,1) を、森の出口イベントが原っぱの (13,16) を指すことを確かめます
    #     2: 戻り先がどちらも歩けるマスであることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_gate_connects_both_ways_to_walkable_cells(self) -> None:
        gate = event_by_id(FIELD, "wasuremono_field_entrance")
        self.assertEqual((gate["x"], gate["y"]), FIELD_GATE)
        self.assertEqual(gate["activation"], "step")
        self.assertEqual(gate["target"], {"map_id": "fresh_forest", "x": 28, "y": 1})
        exit_event = event_by_id(FOREST, "wasuremono_field_exit")
        self.assertEqual((exit_event["x"], exit_event["y"]), FOREST_EXIT)
        self.assertEqual(exit_event["activation"], "step")
        self.assertEqual(exit_event["target"], {"map_id": "wasuremono_field", "x": 13, "y": 16})
        self.assertEqual(FOREST["tiles"][FOREST_EXIT[1]][FOREST_EXIT[0]], "path")
        self.assertEqual(FOREST["tiles"][FOREST_ARRIVAL[1]][FOREST_ARRIVAL[0]], "grass")

    # {
    #   責務: [test_forest_only_gains_the_exit_cell: 森は出口の1マスだけが壁から道へ変わり、歩けたマスは全て歩けるままであることを確かめます]
    #   処理: [
    #     1: 森の歩けるマス数が変更前より1だけ増えていることを確かめます
    #     2: 出口（28,0）以外の地形と出現表が、変更前（gitの履歴）と同じであることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_forest_only_gains_the_exit_cell(self) -> None:
        walkable = walkable_cells(FOREST, BLOCKS)
        self.assertEqual(len(walkable), FOREST_WALKABLE_BEFORE + 1)
        self.assertIn(FOREST_EXIT, walkable)
        head = subprocess_head_forest()
        if head is not None:
            for y, row in enumerate(FOREST["tiles"]):
                for x, tile in enumerate(row):
                    if (x, y) != FOREST_EXIT:
                        self.assertEqual(tile, head["tiles"][y][x], (x, y))
            self.assertEqual(FOREST["spawns"], head["spawns"])

    # {
    #   責務: [test_forest_sign_is_walkable_and_passable: 森の案内の立て札が通れるマスにあり、通行を止めないことを確かめます]
    #   処理: [1: (29,13) の message イベントを探し、そのマスが歩けて blocking でないことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_forest_sign_is_walkable_and_passable(self) -> None:
        sign = next(e for e in FOREST["events"] if (e["x"], e["y"]) == (29, 13))
        self.assertEqual(sign["type"], "message")
        self.assertFalse(sign.get("blocking", False))
        self.assertEqual(FOREST["tiles"][13][29], "grass")

    # {
    #   責務: [test_searchable_items_share_their_cell_with_a_markerless_event: 調べられる4つの置物が、同じマスの目印なし・通行停止のイベントと対応することを確かめます]
    #   処理: [
    #     1: 4組の置物とイベントについて、座標が一致し、置物IDが設計どおりであることを確かめます
    #     2: イベントが marker none で blocking であることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_searchable_items_share_their_cell_with_a_markerless_event(self) -> None:
        objects = {item["id"]: item for item in FIELD["objects"]}
        for event_id, object_id in SEARCHABLE.items():
            event = event_by_id(FIELD, event_id)
            self.assertEqual(event["type"], "message", event_id)
            self.assertEqual(event.get("marker"), "none", event_id)
            self.assertTrue(event.get("blocking"), event_id)
            matches = [item for item in FIELD["objects"] if item["object_id"] == object_id]
            self.assertEqual(len(matches), 1, object_id)
            self.assertEqual((matches[0]["x"], matches[0]["y"]), (event["x"], event["y"]), event_id)
        self.assertIn("wasuremono_shoe", [e["id"] for e in FIELD["events"]])
        self.assertTrue(objects)

    # {
    #   責務: [test_every_walkable_cell_is_reached_from_the_entrance: 歩ける全マスが入口から届き、調べ物の隣からも届くことを確かめます]
    #   処理: [
    #     1: 通行を止めるイベントのマス以外の歩けるマスが、すべて入口から届くことを確かめます
    #     2: 通行を止めるイベントのマスは、隣の届くマスから調べられることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_every_walkable_cell_is_reached_from_the_entrance(self) -> None:
        walkable = walkable_cells(FIELD, BLOCKS)
        blockers = blocking_cells(FIELD)
        reached = reach_within(FIELD_START, walkable, blockers)
        self.assertEqual(reached, walkable - blockers)
        for cell in blockers:
            neighbors = [(cell[0] + dx, cell[1] + dy) for dx, dy in DIRECTIONS]
            self.assertTrue(any(n in reached for n in neighbors), cell)
        for event in FIELD["events"]:
            if event["type"] == "transition":
                self.assertIn((event["x"], event["y"]), reached, event["id"])

    # {
    #   責務: [test_route_survives_blocking_any_one_of_three_loop_cells: 道の要所3マスのどれを塞いでも、残りの歩けるマスが入口から届くことを確かめます]
    #   処理: [
    #     1: 歩けるマス（草地と道）が、通行を止めるイベントを除いて入口から全て届くことを確かめます
    #     2: (13,5)、(5,7)、(20,9) のそれぞれを1マス塞ぎ、残りの歩けるマスが全て入口から届くことを確かめます
    #     3: 3マスが歩けるマス（道か草地）であることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_route_survives_blocking_any_one_of_three_loop_cells(self) -> None:
        walkable = walkable_cells(FIELD, BLOCKS)
        blockers = blocking_cells(FIELD)
        self.assertEqual(reach_within(FIELD_START, walkable, blockers), walkable - blockers)
        for cell in ((13, 5), (5, 7), (20, 9)):
            self.assertIn(cell, walkable)
            remaining = reach_within(FIELD_START, walkable - {cell}, blockers)
            self.assertEqual(remaining, walkable - blockers - {cell}, cell)

    # {
    #   責務: [test_no_enemy_spawns_and_no_blocked_entrance: 敵が出ないことと、入口から道が北へ続くことを確かめます]
    #   処理: [1: spawnsが空で、入口から北へ続く道のマス（13,12）が届くことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_no_enemy_spawns_and_no_blocked_entrance(self) -> None:
        self.assertEqual(FIELD["spawns"], [])
        reached = reach_within(FIELD_START, walkable_cells(FIELD, BLOCKS), blocking_cells(FIELD))
        self.assertIn((13, 14), reached)
        self.assertEqual(FIELD["tiles"][14][13], "path")

    # {
    #   責務: [test_lost_items_are_five_kinds_and_have_readable_images: 落とし物の置物が5種類以上あり、絵が読める大きさであることを確かめます]
    #   処理: [
    #     1: 6種の置物が定義にあり、1×1で、画像が64×64（16×16の絵の4倍）で不透明な画素を持つことを確かめます
    #     2: 地図の置物がすべて定義にあることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_lost_items_are_five_kinds_and_have_readable_images(self) -> None:
        self.assertGreaterEqual(len(LOST_ITEMS), 5)
        for object_id in LOST_ITEMS:
            definition = OBJECTS[object_id]
            self.assertEqual((definition["width"], definition["height"]), (1, 1), object_id)
            image = ROOT / "assets" / definition["image_path"]
            self.assertTrue(image.exists(), object_id)
            width, height, opaque = png_size_and_pixels(image)
            # 生成器は16×16の絵を4倍（SCALE=4）で書き出すため、64×64になります。
            self.assertEqual((width, height), (64, 64), object_id)
            self.assertGreater(opaque, 40, object_id)
        for item in FIELD["objects"]:
            self.assertIn(item["object_id"], OBJECTS, item["id"])

    # {
    #   責務: [test_bag_and_shoe_events_match_the_design: 袋が道具を1回だけ渡し、靴が仲間で変わる文を持つことを確かめます]
    #   処理: [
    #     1: 袋は道具を1回だけ渡し、道具の種類と数量が設計どおりであることを確かめます
    #     2: 靴のparty_textsが maru と kadoka の順で並ぶことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_bag_and_shoe_events_match_the_design(self) -> None:
        bag = event_by_id(FIELD, "wasuremono_bag")
        self.assertEqual(bag["then"]["type"], "give_item")
        self.assertEqual(bag["then"]["item_id"], "herb")
        self.assertEqual(bag["then"]["quantity"], 1)
        self.assertTrue(bag["then"]["once"])
        shoe = event_by_id(FIELD, "wasuremono_shoe")
        self.assertEqual([entry["species_id"] for entry in shoe["party_texts"]], ["maru", "kadoka"])


# {
#   責務: [WasuremonoFieldGodotTests: 袋の道具の一度きり、仲間で変わる文を実Godotのprobeで検査します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real wasuremono field probes")
class WasuremonoFieldGodotTests(unittest.TestCase):
    # {
    #   責務: [setUpClass: 実Godotのimportを1回行い、probeが使える状態にします]
    #   処理: [1: --editor --import --quit を実行し、終了コード0を確かめます]
    #   引数: [cls: テストクラス]
    #   戻り値: [result: なし（void）]
    # }
    @classmethod
    def setUpClass(cls) -> None:
        result = subprocess.run(
            [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
            check=False,
        )
        assert result.returncode == 0, result.stderr[-1000:]

    # {
    #   責務: [run_probe: 実Godotの指定probeを要求ファイルつきで起動し、base64の結果行を受け取ります]
    #   処理: [
    #     1: 要求をJSONで一時ディレクトリへ書き、probeを起動します
    #     2: 終了コードとSCRIPT ERRORの無さを確かめ、結果行をJSONにして返します
    #   ]
    #   引数: [
    #     self: テストケース
    #     script: probeのres://パス（str）
    #     prefix: 結果行の接頭辞（str）
    #     request: probeへ渡す要求（dict）
    #   ]
    #   戻り値: [result: probeが返した結果（list）]
    # }
    def run_probe(self, script: str, prefix: str, request: dict):
        with tempfile.TemporaryDirectory(prefix="kadoka-wasuremono-") as temporary:
            work = Path(temporary)
            request_path = work / "request.json"
            request_path.write_text(json.dumps(request), encoding="utf-8")
            result = subprocess.run(
                [str(GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--script", script, "--", str(request_path)],
                cwd=work,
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
            if line.startswith(prefix + "="):
                return json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
        self.fail(result.stdout[-1000:] + result.stderr)

    # {
    #   責務: [test_bag_gives_the_herb_once: 袋の道具は一度だけ入手でき、読み直した後も増えないことを確かめます]
    #   処理: [
    #     1: 袋のgive_itemを一時の保存先へ2回渡します
    #     2: 1回目は1個入り、2回目は取得済みで所持品が変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_bag_gives_the_herb_once(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-wasuremono-bag-")
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        profile = SaveDataManager(root / "saves").create("default")
        items = profile / "items" / "items.json"
        spec = event_by_id(FIELD, "wasuremono_bag")["then"]
        actions = [{"kind": "give_once", "spec": spec, "claim_key": "wasuremono_field/wasuremono_bag"}]
        request = {"save_root": str(root / "saves"), "name": "default", "root": str(ROOT), "actions": actions}
        first = self.run_probe("res://tests/run_map_item_event_probe.gd", "KADOKA_MAP_ITEM_RESULT", request)
        self.assertTrue(first[0]["ok"] and not first[0]["already_claimed"] and first[0]["quantity"] == 1, first)
        after_first = json.loads(items.read_text(encoding="utf-8"))["items"]
        self.assertEqual(after_first.get("herb"), 1)
        again = self.run_probe("res://tests/run_map_item_event_probe.gd", "KADOKA_MAP_ITEM_RESULT", request)
        self.assertTrue(again[0]["ok"] and again[0]["already_claimed"] and again[0]["quantity"] == 0, again)
        self.assertEqual(json.loads(items.read_text(encoding="utf-8"))["items"], after_first)

    # {
    #   責務: [test_party_texts_choose_the_first_matching_entry: party_text.gd の選択が一致・順番・不一致・形の違う項目で設計どおりであることを確かめます]
    #   処理: [
    #     1: 靴のイベントを使い、maru のみ、kadoka のみ、両方、誰もいない、項目が無い、形の違う項目を要求として渡します
    #     2: 返った文が、設計どおりの文であることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_party_texts_choose_the_first_matching_entry(self) -> None:
        shoe = event_by_id(FIELD, "wasuremono_shoe")
        maru_text = shoe["party_texts"][0]["text"]
        kadoka_text = shoe["party_texts"][1]["text"]
        plain = shoe["text"]
        broken_event = {
            "type": "message",
            "text": plain,
            "party_texts": [
                {"species_id": 3, "text": "壊れた項目"},
                {"species_id": "maru"},
                {"species_id": "kadoka", "text": ""},
                "not a dictionary",
                {"species_id": "kadoka", "text": kadoka_text},
            ],
        }
        no_party_event = {"type": "message", "text": plain}
        cases = [
            {"event": shoe, "species_ids": ["maru"], "expected": maru_text},
            {"event": shoe, "species_ids": ["kadoka"], "expected": kadoka_text},
            {"event": shoe, "species_ids": ["kadoka", "maru"], "expected": maru_text},
            {"event": shoe, "species_ids": ["slime"], "expected": plain},
            {"event": shoe, "species_ids": [], "expected": plain},
            {"event": no_party_event, "species_ids": ["maru"], "expected": plain},
            {"event": broken_event, "species_ids": ["kadoka"], "expected": kadoka_text},
            {"event": broken_event, "species_ids": ["maru"], "expected": plain},
        ]
        results = self.run_probe("res://tests/run_party_text_probe.gd", "KADOKA_PARTY_TEXT_RESULT", {"cases": cases})
        self.assertEqual(results, [case["expected"] for case in cases])

    # {
    #   責務: [test_shoe_text_follows_the_party_in_the_real_field_screen: 実際の探索画面で靴を調べ、編成の種族で文が変わることを確かめます]
    #   処理: [
    #     1: maru のみ、kadoka のみ、両方、誰もいない、の4つの編成で、靴の北の道から調べます
    #     2: 表示された文が、編成に応じた party_texts の文（両方の時は maru、誰もいない時は text）になることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（void）]
    # }
    def test_shoe_text_follows_the_party_in_the_real_field_screen(self) -> None:
        shoe = event_by_id(FIELD, "wasuremono_shoe")
        maru_text = shoe["party_texts"][0]["text"]
        kadoka_text = shoe["party_texts"][1]["text"]
        plain = shoe["text"]
        cases = [
            {"species_ids": ["maru"], "expected": maru_text},
            {"species_ids": ["kadoka"], "expected": kadoka_text},
            {"species_ids": ["kadoka", "maru"], "expected": maru_text},
            {"species_ids": [], "expected": plain},
        ]
        results = self.run_probe("res://tests/run_wasuremono_shoe_probe.gd", "KADOKA_WASUREMONO_SHOE_RESULT", {"cases": cases})
        self.assertEqual(results, [case["expected"] for case in cases])


if __name__ == "__main__":
    unittest.main()
