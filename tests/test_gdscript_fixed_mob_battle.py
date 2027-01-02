"""戦闘になる固定モブとの戦闘と、勝利後の消滅を実Godotのprobeで確認します。"""

# {
#   責務: [test_gdscript_fixed_mob_battle: 固定モブのnpc_battleから戦闘を開き、勝利後に消滅するかを実Godotで確認します]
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
PREFIX = "KADOKA_FIXED_MOB_BATTLE_RESULT="
KEY = "ghost_home:maru_home"


# {
#   責務: [GDScriptFixedMobBattleTests: 専用の内容と保存先で固定モブ戦闘のprobeを実行し、結果を確認します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real fixed-mob battle probe")
class GDScriptFixedMobBattleTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    write = fixture.GDScriptRosterTests.write
    seed_state = fixture.GDScriptRosterTests.seed_state

    # {
    #   責務: [set_maru: 住処のまるを、指定の設定と強さの戦闘モブへ書き換えます]
    #   処理: [1: 複製した地図の1体目（まる）へ、interaction・level・消滅の設定を入れます]
    #   引数: [
    #     self: テストケース
    #     despawns: 勝利後に消える設定にするか（bool）
    #     level: 戦闘モブのレベル（int、既定は3）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def set_maru(self, despawns, level=3):
        path = self.content / "data/maps/ghost_home/map.json"
        source = json.loads(path.read_text(encoding="utf-8"))
        source["fixed_mobs"][0]["interaction"] = "battle"
        source["fixed_mobs"][0]["level"] = level
        source["fixed_mobs"][0]["despawn_after_interaction"] = despawns
        source["fixed_mobs"][0]["respawn_on_map_enter"] = not despawns
        path.write_text(json.dumps(source, ensure_ascii=False), encoding="utf-8")

    # {
    #   責務: [run_probe: 専用の内容と保存先で実Godotのprobeを実行し、指定の結末の観測結果を取り出します]
    #   処理: [
    #     1: 実Godotのprobeを、指定の結末（victory/escape/defeat）を環境変数で渡して起動します
    #     2: スクリプトエラーが無いことと終了コード0を確かめます
    #     3: 結果行を復号して返します
    #   ]
    #   引数: [
    #     self: テストケース
    #     mode: 戦闘の結末（str、既定はvictory）
    #   ]
    #   戻り値: [result: 観測結果（dict）]
    # }
    def run_probe(self, mode="victory"):
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
            KADOKA_FIXED_MOB_BATTLE_MODE=mode,
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_fixed_mob_battle_probe.gd",
            ],
            cwd=self.content,
            env=environment,
            text=True,
            encoding="utf-8",
            errors="replace",
            capture_output=True,
            timeout=180,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1200:])
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith(PREFIX)]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr[-1200:])
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [test_battle_mob_opens_fight_and_despawns_after_victory: 戦闘モブとの戦闘が始まり、勝利して戻ると消えて記録が保存されることを確認します]
    #   処理: [
    #     1: 消える設定の戦闘モブへ書き換え、セーブを作ってからprobeを実行します
    #     2: 話しかけの結果・文言・戦闘の敵・戦闘中の固定モブを確かめます
    #     3: 勝利後の戻りで、まるだけが消え、記録がセッションとstate.jsonへ入ることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_battle_mob_opens_fight_and_despawns_after_victory(self):
        self.seed_state(current_party=[])
        self.set_maru(True)
        actual = self.run_probe()
        self.assertTrue(actual["opened"])
        self.assertEqual(actual["mobs_before"], ["maru_home", "kadoka_home"])
        self.assertEqual(actual["talk_kind"], "npc_battle")
        self.assertEqual(actual["talk_species"], "maru")
        self.assertEqual(actual["talk_level"], 3)
        # Python版と同じく、戦闘が始まると「現れた」の文言になります。
        self.assertEqual(actual["status_after_talk"], "まる が現れた。")
        self.assertTrue(actual["battle_open"])
        self.assertEqual(actual["enemy_species"], "maru")
        # 戦闘中は固定モブを消しません。
        self.assertEqual(actual["mobs_during_battle"], ["maru_home", "kadoka_home"])
        self.assertTrue(actual["finished"])
        self.assertTrue(actual["closed"])
        self.assertEqual(actual["mobs_after_return"], ["kadoka_home"])
        self.assertEqual(actual["despawned"], [KEY])
        self.assertTrue(actual["status_after_return"].startswith("戦闘に勝利しました。"))
        saved = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))
        self.assertEqual(saved["despawned_fixed_mobs"], [KEY])

    # {
    #   責務: [test_battle_mob_without_despawn_setting_stays_after_victory: 消える設定の無い戦闘モブは、勝利後も残ることを確認します]
    #   処理: [
    #     1: 消えない設定の戦闘モブへ書き換え、probeを実行します
    #     2: 戦闘は始まるが、勝利後の戻りでも固定モブが残り、記録も保存されないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_battle_mob_without_despawn_setting_stays_after_victory(self):
        self.seed_state(current_party=[])
        self.set_maru(False)
        actual = self.run_probe()
        self.assertTrue(actual["battle_open"])
        self.assertTrue(actual["finished"])
        self.assertEqual(actual["winner"], "allies")
        self.assertTrue(actual["closed"])
        self.assertEqual(actual["mobs_after_return"], ["maru_home", "kadoka_home"])
        self.assertEqual(actual["despawned"], [])
        saved = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))
        self.assertNotIn(KEY, saved.get("despawned_fixed_mobs", []))

    # {
    #   責務: [test_battle_mob_escape_keeps_both_mobs: 消える設定の戦闘モブから逃走しても、固定モブ2体が残り、消滅の記録が無いことを確認します]
    #   処理: [
    #     1: 消える設定の戦闘モブへ書き換え、逃走の結末でprobeを実行します
    #     2: 戦闘が始まり、逃走で閉じ、勝敗の無い終わり方であることを確かめます
    #     3: 固定モブ2体が残り、セッションの消滅の記録が空で、state.jsonにキーが無いことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_battle_mob_escape_keeps_both_mobs(self):
        self.seed_state(current_party=[])
        self.set_maru(True)
        actual = self.run_probe("escape")
        self.assertTrue(actual["battle_open"])
        self.assertEqual(actual["end_kind"], "escape")
        self.assertTrue(actual["escaped"])
        self.assertEqual(actual["winner"], "")
        self.assertTrue(actual["closed"])
        self.assertEqual(actual["mobs_after_return"], ["maru_home", "kadoka_home"])
        self.assertEqual(actual["despawned"], [])
        saved = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))
        self.assertNotIn("despawned_fixed_mobs", saved)

    # {
    #   責務: [test_battle_mob_defeat_keeps_mobs_and_despawn_record_empty: 消える設定の戦闘モブに全滅しても、固定モブは消えず消滅の記録が無いことを確認します]
    #   処理: [
    #     1: 消える設定で高レベルの戦闘モブへ書き換え、味方を低レベルにして全滅の結末でprobeを実行します
    #     2: 戦闘が始まり、敵の勝利で決着して閉じたことを確かめます
    #     3: セッションの消滅の記録が空で、state.jsonにキーが無いことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_battle_mob_defeat_keeps_mobs_and_despawn_record_empty(self):
        self.seed_state(current_party=[])
        self.set_maru(True, level=30)
        actual = self.run_probe("defeat")
        self.assertTrue(actual["battle_open"])
        self.assertEqual(actual["end_kind"], "defeat")
        self.assertEqual(actual["winner"], "enemies")
        self.assertTrue(actual["finished"])
        self.assertTrue(actual["closed"])
        self.assertEqual(actual["despawned"], [])
        saved = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))
        self.assertNotIn("despawned_fixed_mobs", saved)


if __name__ == "__main__":
    unittest.main()
