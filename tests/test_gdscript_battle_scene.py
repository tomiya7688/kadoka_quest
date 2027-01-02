# {
#   責務: [test_gdscript_battle_scene: Godotの戦闘シーン接続の依存境界とprobeを通常のpytest検査へ接続します。]
#   フィールド: []
# }
from __future__ import annotations

import subprocess
import unittest

import test_gdscript_roster as fixture
from test_gdscript_bootstrap import run_godot

ROOT = fixture.ROOT


# {
#   責務: [BattleSceneBoundaryTests: 戦闘シーンの接続層が計算・資源更新・乱数・I/Oを持たないことを確認します。]
#   フィールド: []
# }
class BattleSceneBoundaryTests(unittest.TestCase):
    # {
    #   責務: [test_scene_application_only_mediates_session_and_view: 接続層がSessionの公開入口だけを使うことを静的に検査します。]
    #   処理: [1: 禁止する依存がないことと、行動の解決と次ラウンドの開始を委譲していることを確認します。]
    #   引数: [self: 戦闘シーンの境界を確認するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_scene_application_only_mediates_session_and_view(self):
        source = (ROOT / "gdscript/application/battle_scene_application.gd").read_text(encoding="utf-8")
        for forbidden in (
            "FileAccess",
            "DirAccess",
            "OS.",
            "randf(",
            "randi(",
            "RandomNumberGenerator",
            ".claim(",
            ".finish(",
            ".take_damage(",
            ".heal(",
            ".pay_mp(",
            ".learn(",
            "save(",
        ):
            self.assertNotIn(forbidden, source)
        for delegated in (
            ".next_actor()",
            ".begin_round(",
            ".resolve_normal_attack(",
            ".resolve_basic_defend(",
            ".battle_skills(",
            ".resolve_physical_skill(",
            ".resolve_magic_skill(",
            ".resolve_self_damage_magic_skill(",
            ".resolve_drain_mp_skill(",
            ".resolve_heal_skill(",
            ".resolve_cure_heal_skill(",
            ".resolve_speed_skill(",
            ".resolve_status_physical_skill(",
            ".inspect_party_item(",
            ".resolve_party_item(",
            ".inspect_escape(",
            ".resolve_escape(",
            ".show_state(",
        ):
            self.assertIn(delegated, source)


# {
#   責務: [BattleSceneGodotTests: 専用の内容フォルダで実Godotの戦闘シーンを開始から決着まで確認します。]
#   フィールド: [
#     setUp: 共用Rosterの一時領域準備処理
#     seed_state: 専用状態JSONの作成処理
#     seed_record: 専用個体レコードの作成処理
#     write: 専用JSONの出力処理
#   ]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real battle-scene probes")
class BattleSceneGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write

    # {
    #   責務: [test_real_godot_battle_scene_runs_to_the_end: 実Godotで操作から決着までと拒否の扱いを検証します。]
    #   処理: [
    #     1: フォントを読めるよう資源importを実行します
    #     2: probeを専用の内容フォルダで起動し、失敗一覧が空であることを確認します
    #   ]
    #   引数: [self: 専用の内容フォルダを持つテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_battle_scene_runs_to_the_end(self):
        imported = subprocess.run(
            [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        result = run_godot("res://tests/run_battle_scene_probe.gd", self.content)
        self.assertEqual(result, {"ok": True, "failures": []})
