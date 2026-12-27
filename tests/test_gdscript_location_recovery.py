"""立てなくなった保存位置・復活地点の代わりのマスを、実Godotと一時フォルダーの本物データで確かめます。"""

# {
#   責務: [test_gdscript_location_recovery: 立てなくなった保存位置の代わりのマス（壁・通れないイベント・地図の外・踏むと移るマス・同距離の順）と、保存・教会・合言葉・復活までの通し検査を実Godotで行います]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest
from collections import deque

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
TOWN = {"map_id": "starting_town", "x": 18, "y": 11, "name": "はじまりの街の教会"}
BEFORE = {"x": 18, "y": 14, "direction": "front"}
DIRECTIONS = ((0, -1), (-1, 0), (1, 0), (0, 1))
RESULT_PREFIX = "KADOKA_LOCATION_RECOVERY_RESULT="
NOTICE = "通れなくなった位置のため、近くのマスへ移しました。"
_imported = False


# {
#   責務: [reference_recovery: 代わりのマスの規則を、Godot側とは別の実装で書き直して結果を求めます]
#   処理: [
#     1: 開始位置が立てるか調べ、立てなければNoneを返します
#     2: 開始位置から広げて歩いて届くマスを集めます。踏むと移るマスは候補にも通り道にもしません
#     3: 保存位置を範囲内に丸め、距離・yが小さい順・xが小さい順で最初のマスを選びます
#   ]
#   引数: [
#     world: 地図定義（dict。eventsは地図本体とeventsフォルダーの全件）
#     blocks: ブロック定義（dict）
#     x: 保存位置のX座標（int）
#     y: 保存位置のY座標（int）
#   ]
#   戻り値: [result: (x, y)のタプル。候補が無い時はNone]
# }
def reference_recovery(world: dict, blocks: dict, x: int, y: int):
    width, height = world["width"], world["height"]
    events = world.get("events", [])

    # {
    #   責務: [walkable: 地図の範囲内で、Godotの移動規則と同じく立てるマスかを判定します]
    #   処理: [1: 範囲・通れないイベント・ブロックのplayer_walkableの順で調べます]
    #   引数: [
    #     cx: X座標（int）
    #     cy: Y座標（int）
    #   ]
    #   戻り値: [result: 立てるならtrue（bool）]
    # }
    def walkable(cx: int, cy: int) -> bool:
        if not (0 <= cx < width and 0 <= cy < height):
            return False
        if any(e["x"] == cx and e["y"] == cy and e.get("blocking", False) for e in events):
            return False
        return bool(blocks.get(world["tiles"][cy][cx], {}).get("player_walkable", False))

    # {
    #   責務: [transition: 踏むと別の地図へ移るマスかを判定します]
    #   処理: [1: 種類がtransitionで、activationが省略またはstepのイベントがあるかを調べます]
    #   引数: [
    #     cx: X座標（int）
    #     cy: Y座標（int）
    #   ]
    #   戻り値: [result: 踏むと移るならtrue（bool）]
    # }
    def transition(cx: int, cy: int) -> bool:
        return any(
            e["x"] == cx and e["y"] == cy and e.get("type") == "transition" and e.get("activation", "step") == "step"
            for e in events
        )

    origin = (world["start"]["x"], world["start"]["y"])
    if not walkable(*origin):
        return None
    seen = {origin}
    queue = deque([origin])
    reachable = []
    while queue:
        cell = queue.popleft()
        if transition(*cell):
            # 踏むと地図が変わるマスは候補にせず、そこから先へも進みません（開始位置だけは入口なので広げます）。
            if cell != origin:
                continue
        else:
            reachable.append(cell)
        for dx, dy in DIRECTIONS:
            nxt = (cell[0] + dx, cell[1] + dy)
            if nxt not in seen and walkable(*nxt):
                seen.add(nxt)
                queue.append(nxt)
    if not reachable:
        return None
    tx = min(max(x, 0), width - 1)
    ty = min(max(y, 0), height - 1)
    return min(reachable, key=lambda c: (abs(c[0] - tx) + abs(c[1] - ty), c[1], c[0]))


# {
#   責務: [GDScriptLocationRecoveryTests: 立てなくなった保存位置・復活地点の代わりのマスを、実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real location recovery check")
class GDScriptLocationRecoveryTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    write = fixture.GDScriptRosterTests.write
    seed_record = fixture.GDScriptRosterTests.seed_record

    # {
    #   責務: [map_path: 一時フォルダーの地図定義のパスを返します]
    #   処理: [1: 一時フォルダーのdata/maps/地図ID/map.jsonを返します]
    #   引数: [
    #     self: テストケース
    #     map_id: 地図ID（str）
    #   ]
    #   戻り値: [result: 地図定義のパス（Path）]
    # }
    def map_path(self, map_id: str):
        return self.content / "data" / "maps" / map_id / "map.json"

    # {
    #   責務: [load_world: 一時フォルダーの地図を、eventsフォルダーの分も含めて読みます]
    #   処理: [
    #     1: map.jsonを読み、eventsの一覧を作ります
    #     2: eventsフォルダーの各JSONのeventsを、同じ一覧へ足します（読込と同じ並びです）
    #   ]
    #   引数: [
    #     self: テストケース
    #     map_id: 地図ID（str）
    #   ]
    #   戻り値: [result: 地図定義（dict）]
    # }
    def load_world(self, map_id: str) -> dict:
        world = json.loads(self.map_path(map_id).read_text(encoding="utf-8"))
        events = list(world.get("events", []))
        folder = self.content / "data" / "maps" / map_id / "events"
        if folder.is_dir():
            for path in sorted(folder.glob("*.json")):
                events.extend(json.loads(path.read_text(encoding="utf-8")).get("events", []))
        world["events"] = events
        return world

    # {
    #   責務: [save_world: 一時フォルダーの地図定義（map.json）を書き換えます]
    #   処理: [1: 地図定義をmap.jsonへ書きます。本物のdataには触れません]
    #   引数: [
    #     self: テストケース
    #     map_id: 地図ID（str）
    #     world: 書く地図定義（dict。map.jsonの形）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def save_world(self, map_id: str, world: dict) -> None:
        self.map_path(map_id).write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")

    # {
    #   責務: [load_raw: 一時フォルダーのmap.json（eventsフォルダーを含まない、書き戻せる形）を読みます]
    #   処理: [1: map.jsonをそのまま読みます]
    #   引数: [
    #     self: テストケース
    #     map_id: 地図ID（str）
    #   ]
    #   戻り値: [result: map.jsonの内容（dict）]
    # }
    def load_raw(self, map_id: str) -> dict:
        return json.loads(self.map_path(map_id).read_text(encoding="utf-8"))

    # {
    #   責務: [blocks: 一時フォルダーのブロック定義を、ID付きの辞書で返します]
    #   処理: [1: data/blocksの各JSONをIDで引けるように読みます]
    #   引数: [self: テストケース]
    #   戻り値: [result: ブロック定義（dict）]
    # }
    def blocks(self) -> dict:
        return {
            path.stem: json.loads(path.read_text(encoding="utf-8"))
            for path in (self.content / "data" / "blocks").glob("*.json")
        }

    # {
    #   責務: [pick_site: 出発点から離れ、近くに出来事が無い、四方の立てるマスを持つ場所を決まった順で探します]
    #   処理: [
    #     1: 地図の内側を左上から順に見ます
    #     2: 半径3以内に出来事がなく、対象の周りのマスが立てる場所を最初の1つにします
    #   ]
    #   引数: [
    #     self: テストケース
    #     world: 地図定義（dict）
    #     blocks: ブロック定義（dict）
    #   ]
    #   戻り値: [result: (x, y)のタプル（tuple）]
    # }
    def pick_site(self, world: dict, blocks: dict):
        width, height = world["width"], world["height"]
        events = world["events"]
        for y in range(4, height - 4):
            for x in range(4, width - 4):
                if any(abs(e["x"] - x) <= 3 and abs(e["y"] - y) <= 3 for e in events):
                    continue
                cells = [(x, y - 1), (x, y + 1), (x + 1, y), (x - 1, y), (x - 2, y), (x - 1, y - 1), (x - 1, y + 1)]
                if all(bool(blocks[world["tiles"][cy][cx]]["player_walkable"]) for cx, cy in cells) and bool(
                    blocks[world["tiles"][y][x]]["player_walkable"]
                ):
                    return x, y
        self.fail("立てる検査用の場所が見つかりません")

    # {
    #   責務: [make_pocket: 保存位置を壁にし、その隣に歩いて届かない行き止まりのマスと、踏むと移るマスを作ります]
    #   処理: [
    #     1: 保存位置を壁にします
    #     2: 左隣を、周りを壁で囲んだ行き止まりにします（開始位置からは届かず、最も近いマスになります）
    #     3: 右隣に踏むと移るマスを置きます
    #   ]
    #   引数: [
    #     self: テストケース
    #     world: 地図定義（dict。map.jsonの形）
    #     x: 保存位置のX座標（int）
    #     y: 保存位置のY座標（int）
    #   ]
    #   戻り値: [result: なし（None）。地図定義を書き換えます]
    # }
    def make_pocket(self, world: dict, x: int, y: int) -> None:
        tiles = world["tiles"]
        tiles[y][x] = "wall"
        tiles[y][x - 2] = "wall"
        tiles[y - 1][x - 1] = "wall"
        tiles[y + 1][x - 1] = "wall"
        world["events"].append(
            {
                "id": "location_probe_transition",
                "x": x + 1,
                "y": y,
                "type": "transition",
                "activation": "step",
                "target": {"map_id": "starting_town", "x": 18, "y": 14},
            }
        )

    # {
    #   責務: [run_probe: 一時フォルダーで検査用probeを実行し、結果の辞書を返します]
    #   処理: [
    #     1: 初回だけ資源をimportします
    #     2: 指定の場面でprobeを実行し、終了コードと結果行を確かめて復号します
    #   ]
    #   引数: [
    #     self: テストケース
    #     scenario: 場面の名前（str）
    #     script: 実行するprobeのres://パス（str）
    #   ]
    #   戻り値: [result: probeの結果（dict）]
    # }
    def run_probe(self, scenario: str, script: str = "res://tests/run_location_recovery_probe.gd") -> dict:
        global _imported
        godot = str(fixture.GODOT)
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_SAVE_DIR=str(self.legacy),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
        )
        if not _imported:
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
            _imported = True
        result = subprocess.run(
            [
                godot,
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                script,
                "--",
                scenario,
            ],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith(RESULT_PREFIX)]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [seed_party: 2人の仲間と復活地点を持つ検証用セーブを、指定の位置で書きます]
    #   処理: [1: 一時フォルダーのstate.jsonへ、保存位置・復活地点・追加の項目を書きます]
    #   引数: [
    #     self: テストケース
    #     player: 保存位置（dict）
    #     revive: 復活地点（dict）
    #     map_id: 地図ID（str）
    #     extra: 追加の項目（dict）
    #   ]
    #   戻り値: [result: 書いたstate（dict）]
    # }
    def seed_party(self, player: dict, revive: dict = TOWN, map_id: str = "starting_town", **extra) -> dict:
        # 現在の版（2）で書き、読込で版の移行をさせないことで、読んだ値と書いた値を比べられるようにします。
        extra.setdefault("schema_version", 2)
        return self.seed_state(
            map_id=map_id,
            player=dict(player),
            revive_point=dict(revive),
            current_party=[],
            **extra,
        )

    # {
    #   責務: [without_player: 比べる時に、位置だけを除いたstateを返します]
    #   処理: [1: playerの項目を除いた複製を返します]
    #   引数: [state: state（dict）]
    #   戻り値: [result: playerを除いたstate（dict）]
    # }
    @staticmethod
    def without_player(state: dict) -> dict:
        return {key: value for key, value in state.items() if key != "player"}

    # {
    #   責務: [test_standable_position_is_read_as_before: 立てる位置では、移さずに今までどおり読めることを確かめます]
    #   処理: [1: 初期の正面（立てる位置）のセーブで場面を実行し、移した項目が無く、ファイルも変わらないことを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_standable_position_is_read_as_before(self):
        state = self.seed_party(BEFORE)
        payload = self.run_probe("relocate")
        self.assertTrue(payload["load"]["ok"], payload["load"])
        self.assertFalse(payload["load"]["has_relocated_key"], "立てる位置には移した項目を足さない")
        self.assertEqual(payload["load"]["value"], state)
        self.assertTrue(payload["file_unchanged_after_load"])

    # {
    #   責務: [test_wall_pocket_and_step_transition_relocate_to_reference: 壁・行き止まり・踏むと移るマスを避けて、同じ地図の近くの立てるマスへ移すことを確かめます]
    #   処理: [
    #     1: 保存位置を壁にし、隣に行き止まりと踏むと移るマスを作ります
    #     2: 期待値を別の実装で求め、probeの結果と照合します。上（y小）の候補が選ばれることも確かめます
    #     3: 移した後も、保存・教会の登録・編成の保存・合言葉・戦闘後の保存が通り、読み直すと移した位置のまま他の記録が変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_wall_pocket_and_step_transition_relocate_to_reference(self):
        blocks = self.blocks()
        x, y = self.pick_site(self.load_world("starting_town"), blocks)
        raw = self.load_raw("starting_town")
        self.make_pocket(raw, x, y)
        self.save_world("starting_town", raw)
        expected = reference_recovery(self.load_world("starting_town"), blocks, x, y)
        self.assertEqual(expected, (x, y - 1), "上の候補が同じ距離の下より先に選ばれる")
        state = self.seed_party({"x": x, "y": y, "direction": "front"})
        payload = self.run_probe("relocate")
        load = payload["load"]
        self.assertTrue(load["ok"], load)
        self.assertTrue(load["relocated"])
        self.assertTrue(load["notice"])
        self.assertNotIn("\n", load["notice"])
        self.assertEqual((load["value"]["player"]["x"], load["value"]["player"]["y"]), expected)
        self.assertEqual(load["value"]["player"]["direction"], "front")
        self.assertEqual(self.without_player(load["value"]), self.without_player(state), "位置以外は変えない")
        self.assertTrue(payload["file_unchanged_after_load"], "読むだけではファイルを書き換えない")
        self.assertTrue(payload["save_position"]["ok"], payload["save_position"])
        self.assertFalse(payload["reload_after_save"]["relocated"])
        self.assertEqual(
            (payload["reload_after_save"]["value"]["player"]["x"], payload["reload_after_save"]["value"]["player"]["y"]),
            expected,
        )
        self.assertTrue(payload["church"]["ok"], payload["church"])
        self.assertEqual(payload["reload_after_church"]["value"]["revive_point"], TOWN)
        self.assertTrue(payload["party_resources"]["ok"], payload["party_resources"])
        self.assertEqual(payload["reload_after_resources"]["value"]["party_resources"], {"m1": {"hp": 3, "mp": 1}})
        self.assertTrue(payload["ghost_begin"]["ok"], payload["ghost_begin"])
        self.assertTrue(payload["ghost_acquire"]["ok"], payload["ghost_acquire"])
        self.assertTrue(payload["party_save_again"]["ok"], payload["party_save_again"])
        final = payload["reload_final"]
        self.assertTrue(final["ok"], final)
        self.assertFalse(final["relocated"])
        self.assertEqual((final["value"]["player"]["x"], final["value"]["player"]["y"]), expected)
        self.assertEqual(final["value"]["current_party"], [])
        self.assertEqual(final["value"]["revive_point"], TOWN)

    # {
    #   責務: [test_blocking_event_is_avoided: 通れないイベントのマスを避けて、次に近い候補へ移すことを確かめます]
    #   処理: [1: 保存位置を壁にし、上の隣に通れないイベントを置き、下の候補が選ばれることを期待値と照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_blocking_event_is_avoided(self):
        blocks = self.blocks()
        x, y = self.pick_site(self.load_world("starting_town"), blocks)
        raw = self.load_raw("starting_town")
        self.make_pocket(raw, x, y)
        raw["events"].append(
            {"id": "location_probe_sign", "x": x, "y": y - 1, "type": "message", "blocking": True, "text": "検査用"}
        )
        self.save_world("starting_town", raw)
        expected = reference_recovery(self.load_world("starting_town"), blocks, x, y)
        self.assertEqual(expected, (x, y + 1))
        self.seed_party({"x": x, "y": y, "direction": "front"})
        payload = self.run_probe("relocate")
        self.assertTrue(payload["load"]["relocated"], payload["load"])
        self.assertEqual((payload["load"]["value"]["player"]["x"], payload["load"]["value"]["player"]["y"]), expected)

    # {
    #   責務: [test_relocation_is_deterministic: 同じファイルを読めば、毎回同じマスになることを確かめます]
    #   処理: [1: 同じ壁の位置で2回読み、移した先が同じで、期待値とも一致することを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_relocation_is_deterministic(self):
        blocks = self.blocks()
        x, y = self.pick_site(self.load_world("starting_town"), blocks)
        raw = self.load_raw("starting_town")
        self.make_pocket(raw, x, y)
        self.save_world("starting_town", raw)
        expected = reference_recovery(self.load_world("starting_town"), blocks, x, y)
        self.seed_party({"x": x, "y": y, "direction": "front"})
        first = self.run_probe("relocate")["load"]["value"]["player"]
        second = self.run_probe("relocate")["load"]["value"]["player"]
        self.assertEqual(first, second)
        self.assertEqual((first["x"], first["y"]), expected)

    # {
    #   責務: [test_start_wall_stays_blocked: 開始位置が立てない地図では、今までどおり拒否されファイルが変わらないことを確かめます]
    #   処理: [
    #     1: 開始位置を壁にし、保存位置をその開始位置にします
    #     2: 代わりのマスを決める入口が無いため、blocked_positionで拒否され、移した項目が無く、ファイルも変わらないことを照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_start_wall_stays_blocked(self):
        raw = self.load_raw("starting_town")
        start = raw["start"]
        raw["tiles"][start["y"]][start["x"]] = "wall"
        self.save_world("starting_town", raw)
        self.seed_party({"x": start["x"], "y": start["y"], "direction": "front"})
        payload = self.run_probe("relocate")
        self.assertFalse(payload["load"]["ok"], payload["load"])
        self.assertEqual(payload["load"]["error"], "blocked_position")
        self.assertFalse(payload["load"]["has_relocated_key"])
        self.assertTrue(payload["file_unchanged_after_load"])

    # {
    #   責務: [test_out_of_map_relocates_and_bad_records_are_refused: 地図の外の座標は移し、形が壊れた記録は今までどおり拒否することを確かめます]
    #   処理: [
    #     1: 地図の外の座標で読み、期待値と照合します
    #     2: 文字列・小数・地図IDの誤りは、移さずに拒否されることを照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_out_of_map_relocates_and_bad_records_are_refused(self):
        blocks = self.blocks()
        world = self.load_world("starting_town")
        for player in ({"x": 99, "y": 14, "direction": "front"}, {"x": -3, "y": -2, "direction": "front"}):
            with self.subTest(player=player):
                self.setUp()
                expected = reference_recovery(world, blocks, player["x"], player["y"])
                self.assertIsNotNone(expected)
                self.seed_party(player)
                payload = self.run_probe("relocate")
                self.assertTrue(payload["load"]["relocated"], payload["load"])
                self.assertEqual((payload["load"]["value"]["player"]["x"], payload["load"]["value"]["player"]["y"]), expected)
        bad_cases = (
            ({"x": "14", "y": 14, "direction": "front"}, "invalid_position", {}),
            ({"x": 1.5, "y": 14, "direction": "front"}, "invalid_position", {}),
            ({"x": 18, "y": 14, "direction": "front"}, "invalid_map", {"map_id": "no_such_map"}),
        )
        for player, error, changes in bad_cases:
            with self.subTest(player=player, changes=changes):
                self.setUp()
                self.seed_party(player, **changes)
                payload = self.run_probe("relocate")
                self.assertFalse(payload["load"]["ok"], payload["load"])
                self.assertEqual(payload["load"]["error"], error)
                self.assertFalse(payload["load"]["has_relocated_key"])
                self.assertTrue(payload["file_unchanged_after_load"])

    # {
    #   責務: [test_wall_revive_point_relocates_on_defeat: 通れなくなった復活地点は同じ地図の近くへ移して復活し、登録された記録は書き換えないことを確かめます]
    #   処理: [
    #     1: 復活地点のマップの壁を選び、期待値を別の実装で求めます
    #     2: 全滅の復活で、期待値の地点へ移り、知らせが付くことを照合します
    #     3: 読み直した復活地点と、ファイルが変わらないことを照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_wall_revive_point_relocates_on_defeat(self):
        world = json.loads(self.map_path("rokuta_village").read_text(encoding="utf-8"))
        blocks = self.blocks()
        wall = None
        for y, row in enumerate(world["tiles"]):
            for x, tile in enumerate(row):
                if not blocks[tile]["player_walkable"]:
                    wall = (x, y)
                    break
            if wall is not None:
                break
        self.assertIsNotNone(wall)
        revive = {"map_id": "rokuta_village", "x": wall[0], "y": wall[1], "name": "壁の中"}
        expected = reference_recovery(self.load_world("rokuta_village"), blocks, wall[0], wall[1])
        self.assertIsNotNone(expected)
        self.seed_party(BEFORE, revive=revive)
        payload = self.run_probe("defeat")
        defeat = payload["defeat"]
        self.assertTrue(defeat["ok"], defeat)
        self.assertEqual(defeat["map_id"], "rokuta_village")
        self.assertTrue(defeat["relocated"])
        self.assertTrue(defeat["notice"])
        self.assertEqual((defeat["entry"]["x"], defeat["entry"]["y"]), expected)
        self.assertEqual(defeat["entry"]["direction"], "front")
        self.assertEqual(payload["reload"]["value"]["revive_point"], revive, "登録された復活地点は書き換えない")
        self.assertTrue(payload["file_unchanged_after_defeat"])

    # {
    #   責務: [seed_wall_start: 立てる場所の保存位置を壁の中に変え、代わりのマスを参照実装で求めて、保存を書きます]
    #   処理: [
    #     1: 本物の地図の一時コピーで、立てる場所を選び、その場所を行き止まりの壁にします
    #     2: 参照実装で、代わりのマスを求めます
    #     3: 壁の中の位置を保存位置にしたセーブを書きます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: 保存位置の(x, y)、代わりのマス(x, y)、書いたstate（tuple）]
    # }
    def seed_wall_start(self):
        blocks = self.blocks()
        x, y = self.pick_site(self.load_world("starting_town"), blocks)
        raw = self.load_raw("starting_town")
        self.make_pocket(raw, x, y)
        self.save_world("starting_town", raw)
        expected = reference_recovery(self.load_world("starting_town"), blocks, x, y)
        self.assertIsNotNone(expected)
        state = self.seed_party({"x": x, "y": y, "direction": "front"})
        return (x, y), expected, state

    # {
    #   責務: [run_scene: 画面と中身の検査の場面を、実Godotで1回実行して結果を返します]
    #   処理: [1: run_probeを、場面用のprobeで実行します]
    #   引数: [
    #     self: テストケース
    #     scenario: 場面の名前（str）
    #   ]
    #   戻り値: [result: probeの結果（dict）]
    # }
    def run_scene(self, scenario: str) -> dict:
        return self.run_probe(scenario, script="res://tests/run_location_recovery_scene_probe.gd")

    # {
    #   責務: [test_tie_prefers_left: 距離と高さが同じで左右だけ違う候補では、左を選ぶことを確かめます]
    #   処理: [1: 小さな地図で保存位置(2,1)の代わりを求め、左の(1,1)が選ばれることを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_tie_prefers_left(self):
        payload = self.run_scene("tie")
        tie = payload["tie"]
        self.assertTrue(tie["ok"], tie)
        self.assertEqual((tie["x"], tie["y"]), (1, 1), "同じ距離・同じ高さでは左を選ぶ")

    # {
    #   責務: [test_scene_start_relocates_walks_and_saves: 本物のfield.tscnで、移した位置に立ち、知らせが出て、1歩歩けて、保存して読み直すと知らせが出ないことを確かめます]
    #   処理: [
    #     1: 壁の中の保存位置を用意し、本物の画面を起動します
    #     2: 起動直後の文言・位置、1歩の結果、保存と読み直しの文言・位置を照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_scene_start_relocates_walks_and_saves(self):
        (_, _), expected, _ = self.seed_wall_start()
        payload = self.run_scene("scene_load")
        self.assertIn(NOTICE, payload["start_status"], payload["start_status"])
        self.assertEqual((payload["start"]["x"], payload["start"]["y"]), expected)
        self.assertEqual(payload["walk"]["kind"], "moved", "移した先から1歩歩ける")
        walked = (payload["after_walk"]["x"], payload["after_walk"]["y"])
        self.assertNotEqual(walked, expected)
        self.assertTrue(payload["saved"], payload)
        self.assertNotIn(NOTICE, payload["status_after_save"])
        self.assertTrue(payload["reload"], "保存した位置を読み直せる")
        self.assertNotIn(NOTICE, payload["status_after_reload"])
        self.assertEqual((payload["after_reload"]["x"], payload["after_reload"]["y"]), walked)

    # {
    #   責務: [test_scene_defeat_relocates_revive_point: 本物のfield.tscnで、復活地点が壁の中のまま敗北すると、知らせを足して代わりのマスに立ち、登録は書き換えないことを確かめます]
    #   処理: [
    #     1: 壁の中の復活地点（rokuta_village）を用意し、本物の画面で敗北の戻りを通します
    #     2: 文言・位置・セーブの復活地点とファイルを照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_scene_defeat_relocates_revive_point(self):
        world = json.loads(self.map_path("rokuta_village").read_text(encoding="utf-8"))
        blocks = self.blocks()
        wall = None
        for y, row in enumerate(world["tiles"]):
            for x, tile in enumerate(row):
                if not blocks[tile]["player_walkable"]:
                    wall = (x, y)
                    break
            if wall is not None:
                break
        self.assertIsNotNone(wall)
        revive = {"map_id": "rokuta_village", "x": wall[0], "y": wall[1], "name": "壁の中"}
        expected = reference_recovery(self.load_world("rokuta_village"), blocks, wall[0], wall[1])
        self.seed_party(BEFORE, revive=revive)
        payload = self.run_scene("scene_defeat")
        self.assertIn("全滅しました", payload["status"], payload["status"])
        self.assertIn(NOTICE, payload["status"], payload["status"])
        self.assertEqual(payload["after"]["map_id"], "rokuta_village")
        self.assertEqual((payload["after"]["x"], payload["after"]["y"]), expected)
        self.assertTrue(payload["state_unchanged"], "敗北の処理はセーブファイルを書き換えない")
        self.assertEqual(payload["revive_point"], revive, "登録された復活地点は書き換えない")

    # {
    #   責務: [test_contents_survive_relocated_load_and_save: 仲間・持ち物・お金・頼みごとのあるセーブで、移した読込と次の保存の前後に位置以外が変わらないことを確かめます]
    #   処理: [
    #     1: 仲間2体・持ち物・お金・頼みごと・壁の中の位置を持つセーブを書きます
    #     2: 読込の値（位置以外）・保存後の読込の値・仲間と持ち物のファイルを照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_contents_survive_relocated_load_and_save(self):
        blocks = self.blocks()
        x, y = self.pick_site(self.load_world("starting_town"), blocks)
        raw = self.load_raw("starting_town")
        self.make_pocket(raw, x, y)
        self.save_world("starting_town", raw)
        expected = reference_recovery(self.load_world("starting_town"), blocks, x, y)
        self.seed_record("m1", species_id="slime")
        self.seed_record("m2", species_id="ball_slime")
        self.write("items/items.json", {"schema_version": 1, "items": {"orange": 3}})
        state = self.seed_state(
            schema_version=2,
            map_id="starting_town",
            player={"x": x, "y": y, "direction": "front"},
            revive_point=dict(TOWN),
            current_party=["m1", "m2"],
            gold=1200,
            quests={"ghost_request": {"step": 2}},
            flags={"story_complete": False, "ghost_entrance_open": False},
        )
        payload = self.run_scene("contents")
        self.assertTrue(payload["load_ok"], payload)
        self.assertTrue(payload["relocated"])
        self.assertEqual((payload["player_loaded"]["x"], payload["player_loaded"]["y"]), expected)
        for key in ("map_id", "revive_point", "current_party", "gold", "quests", "flags"):
            self.assertEqual(payload["value_loaded"][key], state[key], key)
        self.assertEqual(payload["value_after_save"], payload["value_loaded"], "次の保存の前後で位置以外は変わらない")
        self.assertTrue(payload["save_ok"], payload)
        self.assertTrue(payload["reload_ok"], payload)
        self.assertFalse(payload["relocated_after_save"])
        self.assertEqual((payload["player_after_save"]["x"], payload["player_after_save"]["y"]), expected)
        self.assertTrue(payload["keep_files_unchanged"], "仲間・持ち物のファイルは変わらない")


if __name__ == "__main__":
    unittest.main()
