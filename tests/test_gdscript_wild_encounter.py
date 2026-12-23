"""野生遭遇の契約がPythonの抽選・レベル計算と一致し、フィールドから戦闘シーンへ入って戻ることを実Godotで確認します。"""

# {
#   責務: [test_gdscript_wild_encounter: 野生遭遇の純粋契約とフィールドからの戦闘起動を検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import random
import re
import subprocess
import unittest

import test_gdscript_roster as fixture

from kadoka_engine.wild_spawn import relative_spawn_weights
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.core.spawn_levels import metal_area_level_range, wild_encounter_level

ROOT = fixture.ROOT
SPAWNS = [
    {"species_id": "slime", "weight": 48, "min_level": 5, "max_level": 9},
    {"species_id": "ghost", "weight": 42, "min_level": 6, "max_level": 10},
    {"species_id": "maru", "weight": 3.5, "min_level": 1, "max_level": 1},
]
PICK_ROLLS = [0.0, 0.1, 0.4, 0.5, 0.51, 0.9, 0.9999, 0.5169, 0.9625]


# {
#   責務: [FixedRoll: random()が固定値を返し、randintを乱数値の線形写像にするPython側の検査用乱数です]
#   フィールド: [value: 返す乱数値（float）]
# }
class FixedRoll(random.Random):
    # {
    #   責務: [random: 固定の乱数値を返します]
    #   処理: [1: 保持した値を返します]
    #   引数: [self: 固定乱数]
    #   戻り値: [result: 固定の乱数値（float）]
    # }
    def random(self):
        return self.value

    # {
    #   責務: [randint: 両端を含む範囲へ固定の乱数値を写します]
    #   処理: [1: 範囲の個数に乱数値を掛けて切り捨てます]
    #   引数: [
    #     self: 固定乱数
    #     low: 下限
    #     high: 上限
    #   ]
    #   戻り値: [result: 範囲内の整数（int）]
    # }
    def randint(self, low, high):
        return low + min(int(self.value * (high - low + 1)), high - low)


# {
#   責務: [_record: 検査用のMonsterRecordを作ります]
#   処理: [1: 種族とレベルだけを持つ保存個体を返します]
#   引数: [
#     species_id: 種族id
#     level: レベル
#   ]
#   戻り値: [result: 保存個体（MonsterRecord）]
# }
def _record(species_id, level):
    return MonsterRecord({"id": "x", "species_id": species_id, "level": level}, {})


# {
#   責務: [WildEncounterGodotTests: 契約とフィールド統合を実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real wild encounter check")
class WildEncounterGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [test_contract_matches_python_and_field_opens_battle: 契約のPython一致と、遭遇から戦闘への往復を確認します]
    #   処理: [
    #     1: 資源をimportし、Pythonの結果を先に求める
    #     2: probeを実行し、抽選・レベル・メタルエリア範囲・拒否理由・戦闘起動と復帰を照合する
    #   ]
    #   引数: [self: 専用の内容フォルダを持つテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_contract_matches_python_and_field_opens_battle(self):
        level_cases = [
            {"spawn": dict(SPAWNS[0], rolled_level=7), "context": "normal", "roll": 0.0},
            {"spawn": dict(SPAWNS[0], rolled_level=12), "context": "normal", "roll": 0.99},
            {"spawn": SPAWNS[0], "context": "normal", "roll": 0.0},
            {"spawn": SPAWNS[0], "context": "normal", "roll": 0.5},
            {"spawn": SPAWNS[0], "context": "normal", "roll": 0.9999},
            {"spawn": SPAWNS[2], "context": "normal", "roll": 0.7},
        ]
        metal_parties = [
            [_record("slime", 30)],
            [_record("kadoka", 40), _record("slime", 15)],
            [_record("slime", 50), _record("slime", 45), _record("ghost", 3)],
            [_record("maru", 5)],
        ]
        weights = relative_spawn_weights(SPAWNS)
        expected_picks = []
        for roll in PICK_ROLLS:
            rng = FixedRoll()
            rng.value = roll
            expected_picks.append(rng.choices(SPAWNS, weights=weights)[0]["species_id"])
        expected_levels = []
        for case in level_cases:
            rng = FixedRoll()
            rng.value = case["roll"]
            expected_levels.append(wild_encounter_level(case["spawn"], [], "normal", rng))
        expected_metal = [list(metal_area_level_range(party)) for party in metal_parties]
        request = {
            "spawns": SPAWNS,
            "pick_rolls": PICK_ROLLS,
            "level_cases": level_cases,
            "metal_parties": [[{"monster": member.monster} for member in party] for party in metal_parties],
        }
        fixture_path = self.content / "wild.json"
        fixture_path.write_text(json.dumps(request), encoding="utf-8")
        imported = subprocess.run(
            [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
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
        )
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_wild_encounter_probe.gd",
                "--",
                str(fixture_path),
            ],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_WILD_ENCOUNTER_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        contract = payload["contract"]
        self.assertEqual(contract["picks"], expected_picks)
        self.assertEqual(contract["levels"], expected_levels)
        self.assertEqual(contract["metal"], expected_metal)
        self.assertEqual(
            contract["rejects"], ["invalid_spawn_weights", "invalid_spawn_weights", "invalid_spawn_level", "invalid_roll"]
        )
        self.assertTrue(payload["scene"]["opened"], payload)
        self.assertEqual(payload["scene"]["enemy_species"], "slime")
        self.assertTrue(payload["scene"]["blocked_while_open"])
        self.assertTrue(payload["scene"]["blocked_by_menu"])
        self.assertEqual(payload["scene"]["party_cap"], 4)
        scene = payload["scene"]
        self.assertTrue(scene["finished"], scene)
        self.assertTrue(scene["open_after_finish"], "決着直後は戦闘画面が残る")
        self.assertTrue(scene["blocked_after_finish"], "決着後の画面でも戦闘の再開を拒否する")
        self.assertTrue(scene["menu_blocked_while_open"], "戦闘画面の表示中はメニューが開かない")
        self.assertTrue(scene["focus_kept_by_keys"], "Tab・Shift+Tab・上下左右で背面へフォーカスが抜けない")
        self.assertTrue(scene["closed"], "Enterで戻るボタンが戦闘画面を閉じる")
        self.assertFalse(scene["menu_visible_after_enter"], "Enterの後に背面のメニューが開かない")
        self.assertTrue(scene["status_before_finish"].endswith("が現れた。"), scene["status_before_finish"])
        status_after_return = scene["status_after_return"]
        # 全滅は復活の文言（復活地点へ移った時）か、理由つきの敗北の文言（移れなかった時）になります。
        self.assertTrue(
            re.fullmatch(r"戦闘に勝利しました。(経験値を\d+手に入れた。(.+?はLv\d+になった。)*)?", status_after_return)
            or status_after_return.startswith("全滅しました。")
            or status_after_return.startswith("戦闘に敗北しました。"),
            status_after_return,
        )
        self.assertTrue(scene["closed"], "戻るボタンの後に戦闘画面を閉じる")


if __name__ == "__main__":
    unittest.main()
