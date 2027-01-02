"""会話後に消える固定モブの消滅と記録を、実Godotのprobeで確認します。"""

# {
#   責務: [test_gdscript_fixed_mob_despawn: 固定モブの消滅・再入場・保存・拒否を実Godotで確認します]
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
GODOT = fixture.GODOT
PREFIX = "KADOKA_FIXED_MOB_DESPAWN_RESULT="
MAP_ID = "starting_town"
TEST_MOB_ID = "claude_test_mob"
TEST_KEY = MAP_ID + ":" + TEST_MOB_ID


# {
#   責務: [GDScriptFixedMobDespawnTests: 専用の保存先で固定モブ消滅のprobeを実行し、結果と保存内容を確認します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real fixed-mob despawn probe")
class GDScriptFixedMobDespawnTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    write = fixture.GDScriptRosterTests.write
    seed_state = fixture.GDScriptRosterTests.seed_state

    # {
    #   責務: [run_probe: 専用の保存先を指定して実Godotのprobeを実行し、操作ごとの結果を取り出します]
    #   処理: [
    #     1: 内容・保存先・セーブ名と操作の並びを要求ファイルへ書き、実Godotのprobeを起動します
    #     2: スクリプトエラーが無いことと終了コード0を確かめます
    #     3: 結果行を復号して返します
    #   ]
    #   引数: [
    #     self: テストケース
    #     steps: probeで順に実行する操作（list[dict]）
    #   ]
    #   戻り値: [result: 操作ごとの結果（list）]
    # }
    def run_probe(self, steps):
        fixture_path = self.content / "despawn-probe.json"
        request = {
            "content_root": str(self.content),
            "save_root": str(self.saves),
            "name": "default",
            "actions": steps,
        }
        fixture_path.write_text(json.dumps(request, ensure_ascii=False), encoding="utf-8")
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_fixed_mob_despawn_probe.gd",
                "--",
                str(fixture_path),
            ],
            cwd=self.content,
            env=environment,
            text=True,
            encoding="utf-8",
            errors="replace",
            capture_output=True,
            timeout=120,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1200:])
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith(PREFIX)]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr[-1200:])
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [test_despawn_removes_mob_records_key_and_stays_gone: 消した固定モブが一覧から消え、再入場でも戻らないことを確認します]
    #   処理: [
    #     1: 消える設定の固定モブを足した地図で、保存ありの消滅を実行します
    #     2: 対象が消え、キーが1回だけ記録され、再入場でも戻らないことを確かめます
    #     3: 保存されたstate.jsonにキーが入り、他の項目が変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_despawn_removes_mob_records_key_and_stays_gone(self):
        state = self.seed_state(current_party=[])
        result = self.run_probe(
            [
                {
                    "kind": "scene",
                    "map_id": MAP_ID,
                    "persist": True,
                    "mob": {
                        "id": TEST_MOB_ID,
                        "species_id": "slime",
                        "x": 18,
                        "y": 14,
                        "despawn_after_interaction": True,
                        "respawn_on_map_enter": False,
                    },
                }
            ]
        )[0]
        self.assertEqual(result["before"], [TEST_MOB_ID])
        self.assertTrue(result["applied"]["ok"], result["applied"])
        self.assertEqual(result["applied"]["key"], TEST_KEY)
        self.assertTrue(result["applied"]["persistent"])
        self.assertTrue(result["applied"]["saved"])
        self.assertEqual(result["after"], [])
        self.assertEqual(result["despawned"], [TEST_KEY])
        self.assertEqual(result["reenter"], [])
        saved = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))
        self.assertEqual(saved["despawned_fixed_mobs"], [TEST_KEY])
        # 消滅の記録以外は、元のセーブと同じ内容のままです（版と既定のフラグは保存側の形になります）。
        for key in ("map_id", "player", "current_party", "revive_point"):
            self.assertEqual(saved[key], json.loads(json.dumps(state[key], ensure_ascii=False)), key)
        for key, value in state.get("flags", {}).items():
            self.assertEqual(saved["flags"][key], value, key)

    # {
    #   責務: [test_respawn_on_enter_mob_is_not_recorded: 入り直すと戻る固定モブは記録せず、再入場で現れることを確認します]
    #   処理: [
    #     1: 入り直すと戻る設定の固定モブを足した地図で消滅を実行します
    #     2: 記録されないことと、再入場で同じ個体が戻ることを確かめます
    #     3: state.jsonが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_respawn_on_enter_mob_is_not_recorded(self):
        self.seed_state(current_party=[])
        before = (self.profile / "state.json").read_text(encoding="utf-8")
        result = self.run_probe(
            [
                {
                    "kind": "scene",
                    "map_id": MAP_ID,
                    "persist": True,
                    "mob": {
                        "id": TEST_MOB_ID,
                        "species_id": "slime",
                        "x": 18,
                        "y": 14,
                        "despawn_after_interaction": True,
                        "respawn_on_map_enter": True,
                    },
                }
            ]
        )[0]
        self.assertTrue(result["applied"]["ok"], result["applied"])
        self.assertFalse(result["applied"]["persistent"])
        self.assertEqual(result["after"], [])
        self.assertEqual(result["despawned"], [])
        self.assertEqual(result["reenter"], [TEST_MOB_ID])
        self.assertEqual((self.profile / "state.json").read_text(encoding="utf-8"), before)

    # {
    #   責務: [test_mob_without_id_is_not_recorded_and_both_return: 元のidが無い固定モブを消しても記録せず、同じ地図の他のid無しの個体を巻き込まず、入り直すと2体とも戻ることを確認します]
    #   処理: [
    #     1: 入り直すと戻る設定のid無しの固定モブを2体足した地図で、一方だけを消します
    #     2: 記録が空で、残りの1体が消えた後も、入り直すと2体とも居ることを確かめます
    #     3: state.jsonが変わらないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_mob_without_id_is_not_recorded_and_both_return(self):
        self.seed_state(current_party=[])
        before = (self.profile / "state.json").read_text(encoding="utf-8")
        result = self.run_probe(
            [
                {
                    "kind": "scene",
                    "map_id": MAP_ID,
                    "persist": True,
                    "mob": {
                        "species_id": "slime",
                        "x": 18,
                        "y": 14,
                        "despawn_after_interaction": True,
                        "respawn_on_map_enter": False,
                    },
                    "extra_mob": {
                        "species_id": "slime",
                        "x": 19,
                        "y": 14,
                        "despawn_after_interaction": True,
                        "respawn_on_map_enter": False,
                    },
                }
            ]
        )[0]
        self.assertTrue(result["applied"]["ok"], result["applied"])
        self.assertFalse(result["applied"]["persistent"])
        self.assertEqual(len(result["before"]), 2)
        self.assertEqual(len(result["after"]), 1)
        self.assertEqual(result["despawned"], [])
        self.assertEqual(result["reenter"], result["before"])
        self.assertEqual((self.profile / "state.json").read_text(encoding="utf-8"), before)

    # {
    #   責務: [test_save_without_profile_reports_reason_and_keeps_despawn: セーブが無い時は保存できず、消滅自体は続くことを確認します]
    #   処理: [
    #     1: セーブを作らずに、保存ありの消滅を実行します
    #     2: 取り除きは成功し、保存できなかった理由が返ることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_save_without_profile_reports_reason_and_keeps_despawn(self):
        result = self.run_probe(
            [
                {
                    "kind": "scene",
                    "map_id": MAP_ID,
                    "persist": True,
                    "mob": {
                        "id": TEST_MOB_ID,
                        "species_id": "slime",
                        "x": 18,
                        "y": 14,
                        "despawn_after_interaction": True,
                        "respawn_on_map_enter": False,
                    },
                }
            ]
        )[0]
        self.assertTrue(result["applied"]["ok"], result["applied"])
        self.assertFalse(result["applied"]["saved"])
        self.assertTrue(result["applied"]["message"])
        self.assertEqual(result["after"], [])
        self.assertFalse((self.profile / "state.json").exists())

    # {
    #   責務: [manual_save_after_despawn: 消える固定モブを消した後に手動保存し、読み直すまでを実行します]
    #   処理: [1: 手動保存つきの消滅の操作を組み立て、probeの結果を返します]
    #   引数: [
    #     self: テストケース
    #     extra: 操作へ足す指定（dict）
    #   ]
    #   戻り値: [result: 場面の実行結果（dict）]
    # }
    def manual_save_after_despawn(self, **extra):
        return self.run_probe(
            [
                {
                    "kind": "scene",
                    "map_id": MAP_ID,
                    "persist": True,
                    "manual_save": True,
                    "mob": {
                        "id": TEST_MOB_ID,
                        "species_id": "slime",
                        "x": 18,
                        "y": 14,
                        "despawn_after_interaction": True,
                        "respawn_on_map_enter": False,
                    },
                    **extra,
                }
            ]
        )[0]

    # {
    #   責務: [assert_despawn_survives_manual_save: 保存できなかった消滅が手動保存で書かれ、読み直しても戻らないことを確かめます]
    #   処理: [1: 消滅時は保存できず、手動保存の後はstate.jsonにキーがあり、読み直した場面にモブが居ないことを確かめます]
    #   引数: [
    #     self: テストケース
    #     result: 場面の実行結果（dict）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def assert_despawn_survives_manual_save(self, result):
        self.assertFalse(result["applied"]["saved"], result["applied"])
        self.assertTrue(result["manual"]["ok"], result["manual"])
        self.assertTrue(result["loaded_ok"])
        self.assertEqual(result["reloaded"], [])
        saved = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))
        self.assertEqual(saved["despawned_fixed_mobs"], [TEST_KEY])

    # {
    #   責務: [test_manual_save_records_despawn_made_without_save: セーブ無しで消したモブが、手動保存の後の読み直しでも戻らないことを確認します]
    #   処理: [1: セーブを作らずに消滅させてから手動保存し、読み直した結果を確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_manual_save_records_despawn_made_without_save(self):
        self.assert_despawn_survives_manual_save(self.manual_save_after_despawn())

    # {
    #   責務: [test_manual_save_records_despawn_after_failed_write: 消滅の書込みだけが失敗しても、手動保存で記録されることを確認します]
    #   処理: [1: セーブを用意して消滅の書込みを失敗させ、手動保存して読み直した結果を確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_manual_save_records_despawn_after_failed_write(self):
        self.seed_state(current_party=[])
        self.assert_despawn_survives_manual_save(self.manual_save_after_despawn(fail_despawn_save=True))

    # {
    #   責務: [test_contract_and_repeat_save_do_not_duplicate: 同じキーの記録が重複せず、順番を保つことを確認します]
    #   処理: [
    #     1: 記録の無い状態と、既に一覧を持つ状態へ別のキーを足す計画を確かめます
    #     2: 同じキーを2回保存しても、state.jsonの一覧が1件のままであることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_contract_and_repeat_save_do_not_duplicate(self):
        first = self.run_probe(
            [
                {"kind": "contract", "base": {"map_id": MAP_ID}, "key": TEST_KEY},
                {"kind": "contract", "base": {"despawned_fixed_mobs": [TEST_KEY]}, "key": TEST_KEY},
                {"kind": "contract", "base": {"despawned_fixed_mobs": [TEST_KEY]}, "key": "other:mob"},
                {"kind": "contract", "base": {"despawned_fixed_mobs": [TEST_KEY]}, "key": ""},
            ]
        )
        self.assertEqual(first[0]["despawned_fixed_mobs"], [TEST_KEY])
        self.assertEqual(first[1]["despawned_fixed_mobs"], [TEST_KEY])
        self.assertEqual(first[2]["despawned_fixed_mobs"], [TEST_KEY, "other:mob"])
        self.assertEqual(first[3]["despawned_fixed_mobs"], [TEST_KEY])
        self.seed_state(current_party=[])
        twice = self.run_probe([{"kind": "save", "key": TEST_KEY}, {"kind": "save", "key": TEST_KEY}])
        self.assertTrue(all(item["ok"] for item in twice), twice)
        saved = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))
        self.assertEqual(saved["despawned_fixed_mobs"], [TEST_KEY])


if __name__ == "__main__":
    unittest.main()
