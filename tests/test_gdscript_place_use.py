"""場所で使う道具と特技の仕掛けを、地図データと実Godotのprobeで検査します（Issue #46、#187、#188）。"""

# {
#   責務: [test_gdscript_place_use: 仕掛けの地図データが道をふさがないことと、実Godotでの動きを検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import unittest

import test_gdscript_field_item_use as item_use_fixture
import test_gdscript_kazami_hill as layout
import test_gdscript_roster as fixture

# 仕掛けごとの地図ID、イベントID、位置、歩き始めのマスです。
TRIGGERS = (
    ("rokuta_village", "rokuta_flower_bed", (18, 7), (2, 12)),
    ("rokuta_mountain", "rokuta_mountain_rock_chest", (5, 4), (15, 34)),
)


# {
#   責務: [PlaceUseLayoutTests: 仕掛けを置いた地図を、実Godotなしで検査します]
#   フィールド: []
# }
class PlaceUseLayoutTests(unittest.TestCase):
    # {
    #   責務: [test_triggers_are_on_unwalkable_blocks_and_reachable: 検証: 仕掛けが元から歩けないマスにあり、隣に歩いて行けること]
    #   処理: [1: ブロックの通行可否で歩けないマスであることと、仕掛けの有無で到達できるマスが変わらないことを確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_triggers_are_on_unwalkable_blocks_and_reachable(self) -> None:
        for map_id, event_id, cell, start in TRIGGERS:
            with self.subTest(map_id=map_id):
                world = layout.load_map(map_id)
                event = layout.event_by_id(world, event_id)
                self.assertEqual((event["type"], event["x"], event["y"]), ("use_requirement", *cell))
                # 歩けるマスに置くと、そのマスで保存したセーブが読めなくなります。
                self.assertFalse(layout.BLOCKS[world["tiles"][cell[1]][cell[0]]]["player_walkable"])
                without = dict(world, events=[other for other in world["events"] if other["id"] != event_id])
                after = layout.reachable(world, start)
                self.assertEqual(layout.reachable(without, start), after)
                self.assertTrue(layout.adjacent_reachable(cell, after))
                self.assertEqual(sum((other["x"], other["y"]) == cell for other in world["events"]), 1)


# {
#   責務: [PlaceUseGodotTests: 仕掛けの動きと画面操作を実Godotで検査します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real place use check")
class PlaceUseGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write
    run_gd = item_use_fixture.FieldItemUseTests.run_gd

    # {
    #   責務: [test_place_use_probe_passes: 範囲、拒否、保存の失敗、一度きり、キー操作がすべて期待どおりであることを確認します]
    #   処理: [
    #     1: ころがるを覚えるLv2と、覚えないLv1のボールスライムのセーブを作ります
    #     2: probeを実行し、終了コード0、SCRIPT ERRORなし、失敗一覧が空であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_place_use_probe_passes(self) -> None:
        self.seed_record("m1", species_id="ball_slime", level=2, experience=0, plus_choices=[])
        self.seed_record("m2", species_id="ball_slime", level=1, experience=0, plus_choices=[])
        self.seed_state(current_party=["m1", "m2"])
        self.write("items/items.json", {"schema_version": 1, "items": {}})
        result = self.run_gd("res://tests/run_place_use_probe.gd")
        self.assertEqual(result.returncode, 0, result.stdout[-2000:] + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_PLACE_USE_RESULT=")]
        self.assertTrue(lines, result.stdout[-2000:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload["failures"], [])
        self.assertTrue(payload["ok"])
        self.assertGreater(payload["checks"], 90)


if __name__ == "__main__":
    unittest.main()
