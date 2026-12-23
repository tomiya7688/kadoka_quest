"""全滅の後の復活地点を、実Godotの本物のフィールドと一時セーブで確認します。"""

# {
#   責務: [test_gdscript_defeat_return: 全滅の復活（復活地点・初期の教会への退避・勝利/逃走/中断の不変・保存の読み直し）を実Godotで検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
VILLAGE = {"map_id": "rokuta_village", "x": 14, "y": 10, "name": "ロクター教会"}
TOWN = {"map_id": "starting_town", "x": 18, "y": 11, "name": "はじまりの街の教会"}
BEFORE = {"x": 18, "y": 14, "direction": "front"}
DEFEAT_TEXT = "全滅しました。%sから復活しました。"


# {
#   責務: [DefeatReturnTests: 全滅の復活を実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real defeat return check")
class DefeatReturnTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [run_probe: 資源をimportしてから、指定の場面のprobeを実行し、結果の辞書を返します]
    #   処理: [1: import後に専用セーブ領域でprobeを実行し、終了コードと出力の結果行を検査して復号します]
    #   引数: [
    #     self: 専用の内容フォルダを持つテストケース
    #     scenario: 実行する場面の名前（str）
    #   ]
    #   戻り値: [result: probeの結果（dict）]
    # }
    def run_probe(self, scenario: str) -> dict:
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
        )
        result = subprocess.run(
            [
                godot,
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_defeat_return_probe.gd",
                "--",
                scenario,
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
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_DEFEAT_RETURN_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [seed: 二体のパーティと復活地点を持つ検証用セーブを作ります]
    #   処理: [
    #     1: 個体m1・m2を作り、はじまりの街の正面（18,14）に立つセーブを書きます
    #     2: revive（None）なら復活地点の項目を消して書き直し、resourcesがあれば保存済みHP・MPを足します
    #   ]
    #   引数: [
    #     self: テストケース
    #     revive: 復活地点（dict。Noneは項目なし）
    #     resources: 保存済みのHP・MP（dict。Noneは無し）
    #   ]
    #   戻り値: [result: 書いたstate（dict）]
    # }
    def seed(self, revive=VILLAGE, resources=None) -> dict:
        self.seed_record("m1")
        self.seed_record("m2")
        extra = {} if resources is None else {"party_resources": resources}
        state = self.seed_state(
            current_party=["m1", "m2"], map_id="starting_town", player=dict(BEFORE), revive_point=revive, **extra
        )
        if revive is None:
            state.pop("revive_point")
            self.write("state.json", state)
        return state

    # {
    #   責務: [wall_point: 復活地点に使う、立てないマス（壁）の座標を求めます]
    #   処理: [1: rokuta_villageのマップのブロック定義を読み、player_walkableがfalseの最初のマスを返します]
    #   引数: [self: テストケース]
    #   戻り値: [result: x・yと地点名を持つ辞書（dict）]
    # }
    def wall_point(self) -> dict:
        world = json.loads((ROOT / "data/maps/rokuta_village/map.json").read_text(encoding="utf-8"))
        for y, row in enumerate(world["tiles"]):
            for x, tile in enumerate(row):
                block = json.loads((ROOT / "data/blocks" / f"{tile}.json").read_text(encoding="utf-8"))
                if not block["player_walkable"]:
                    return {"map_id": "rokuta_village", "x": x, "y": y, "name": "壁の中"}
        self.fail("立てないマスが見つかりません")

    # {
    #   責務: [test_defeat_returns_to_saved_point_on_other_map: 別のマップで全滅しても、保存された復活地点へ正面向きで戻ることを確認します]
    #   処理: [1: 戦闘の前後の場所と文言、戦闘画面の閉じ方を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_defeat_returns_to_saved_point_on_other_map(self):
        self.seed()
        payload = self.run_probe("defeat")
        # 戦闘は出現地点のあるfresh_forestで行うため、戦う前の場所はそのマップです。
        self.assertEqual(payload["before"]["map_id"], "fresh_forest")
        self.assertEqual(payload["after"], {"map_id": "rokuta_village", "x": 14, "y": 10, "direction": "front"})
        self.assertEqual(payload["status"], DEFEAT_TEXT % "ロクター教会")
        self.assertTrue(payload["battle_closed"], payload)

    # {
    #   責務: [test_unusable_or_missing_point_falls_back_to_initial_church: 復活地点が無い・壊れている・マップが無い・壁の中の時、初期の教会へ戻ることを確認します]
    #   処理: [1: 四つの壊れた保存それぞれで全滅させ、初期の教会への移動と文言を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_unusable_or_missing_point_falls_back_to_initial_church(self):
        cases = {
            "missing": None,
            "bad_shape": {"map_id": "rokuta_village", "x": "14", "y": 10, "name": "壊れ"},
            "missing_map": {"map_id": "no_such_map", "x": 1, "y": 1, "name": "消えた地点"},
            "wall": self.wall_point(),
        }
        for label, revive in cases.items():
            with self.subTest(case=label):
                self.setUp()
                self.seed(revive=revive)
                payload = self.run_probe("defeat")
                self.assertEqual(payload["after"], {"map_id": "starting_town", "x": 18, "y": 11, "direction": "front"})
                self.assertEqual(payload["status"], DEFEAT_TEXT % TOWN["name"])

    # {
    #   責務: [test_missing_save_or_persistence_uses_initial_church: 保存が未作成・保存先が無い時も、初期の教会へ戻ることを確認します]
    #   処理: [1: 保存が無い場面と保存先が無い場面で、ハンドラーを直接呼び、初期の教会への移動を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_missing_save_or_persistence_uses_initial_church(self):
        for scenario in ("no_save", "no_persistence"):
            with self.subTest(scenario=scenario):
                self.setUp()
                payload = self.run_probe(scenario)
                self.assertEqual(payload["after"]["map_id"], "starting_town", payload)
                self.assertEqual(payload["after"]["x"], TOWN["x"])
                self.assertEqual(payload["after"]["y"], TOWN["y"])
                self.assertEqual(payload["status"], DEFEAT_TEXT % TOWN["name"])

    # {
    #   責務: [test_victory_escape_and_halt_keep_location: 勝利・逃走・中断では、場所を変えずに文言だけを出すことを確認します]
    #   処理: [1: 三つの場面それぞれで、戦闘の前後の場所が同じで、文言が期待どおりかを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_victory_escape_and_halt_keep_location(self):
        expected_status = {
            "allies": "戦闘に勝利しました。",
            "escape": "戦闘から逃げ切った。",
            "halt": "戦闘を中断しました: probe",
        }
        for scenario, status in expected_status.items():
            with self.subTest(scenario=scenario):
                self.setUp()
                self.seed()
                payload = self.run_probe(scenario)
                self.assertEqual(payload["after"], payload["before"], "場所を変えない: " + scenario)
                self.assertEqual(payload["status"], status)
                self.assertTrue(payload["battle_closed"], payload)

    # {
    #   責務: [test_defeat_save_reload_keeps_point_and_full_heal: 全滅の後に保存して読み直しても、復活地点と全快が保たれることを確認します]
    #   処理: [1: 保存済みHPのある味方で全滅させ、保存と読み直しの結果（地点・位置・HP）を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_defeat_save_reload_keeps_point_and_full_heal(self):
        self.seed(resources={"m1": {"hp": 3, "mp": 0}})
        payload = self.run_probe("defeat_save_reload")
        self.assertTrue(payload["save_ok"], payload)
        self.assertTrue(payload["reload_ok"], payload)
        self.assertEqual(payload["reloaded_map"], "rokuta_village")
        self.assertEqual(payload["reloaded_player"], {"x": 14, "y": 10, "direction": "front"})
        self.assertEqual(payload["reloaded_revive"], VILLAGE)
        self.assertEqual(payload["reloaded_resources"], {}, "全滅の後は保存済みHPを消して全快にする")

    # {
    #   責務: [test_real_battle_defeat_returns_to_point_and_heals: 本物の戦闘を味方の全滅で決着させ、復活地点へ戻り、保存HPが全快扱いになることを確認します]
    #   処理: [1: 味方のHPを1にして、ぼうぎょだけを選び続ける本物の戦闘を決着させ、戻るボタンで戻り、場所・文言・戦闘画面・保存を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_battle_defeat_returns_to_point_and_heals(self):
        self.seed(resources={"m1": {"hp": 1, "mp": 0}, "m2": {"hp": 1, "mp": 0}})
        payload = self.run_probe("defeat_battle")
        self.assertNotIn("error", payload, payload)
        self.assertEqual(payload["start_hp"], [1, 1], "保存したHPで戦闘が始まる")
        self.assertEqual(payload["winner"], "enemies", payload)
        self.assertEqual(payload["after"], {"map_id": "rokuta_village", "x": 14, "y": 10, "direction": "front"})
        self.assertEqual(payload["status"], DEFEAT_TEXT % "ロクター教会")
        self.assertTrue(payload["battle_closed"], payload)
        self.assertTrue(payload["save_ok"], payload)
        self.assertEqual(payload["reloaded_resources"], {}, "全滅の後は保存HPを残さず全快扱いにする")
        self.assertEqual(payload["reloaded_revive"], VILLAGE)

    # {
    #   責務: [test_unreadable_revive_point_stays_on_the_field: 戦闘の後でセーブが壊れて復活地点を読めない時、移動せず理由つきの敗北を出すことを確認します]
    #   処理: [1: 戦闘を始めた後にstate.jsonを壊してから全滅させ、位置・文言・戦闘画面・教会への移動を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_unreadable_revive_point_stays_on_the_field(self):
        self.seed()
        payload = self.run_probe("defeat_broken_save")
        self.assertNotIn("error", payload, payload)
        self.assertEqual(payload["after"], payload["before"], "読めない時は移動しない")
        self.assertEqual(payload["after"]["map_id"], "fresh_forest")
        self.assertTrue(payload["status"].startswith("戦闘に敗北しました。（復活地点を読めませんでした: "), payload["status"])
        self.assertNotIn("全滅しました", payload["status"])
        self.assertTrue(payload["battle_closed"], payload)


if __name__ == "__main__":
    unittest.main()
