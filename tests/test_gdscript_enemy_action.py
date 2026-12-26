"""野生の敵が覚えた特技を、行動の選び方と戦闘の入口で実Godotにより確認します。"""

# {
#   責務: [test_gdscript_enemy_action: 敵の行動の選び方の境界と、実Godotの敵の特技probeを通常のpytest検査へ接続します]
#   フィールド: []
# }
from __future__ import annotations

import json
import subprocess
import unittest

import test_gdscript_roster as fixture
from test_gdscript_bootstrap import run_godot

ROOT = fixture.ROOT


# {
#   責務: [EnemyActionBoundaryTests: 敵の行動の選び方が、状態・予約・乱数の所有者を持たないことを確認します]
#   フィールド: []
# }
class EnemyActionBoundaryTests(unittest.TestCase):
    # {
    #   責務: [test_enemy_action_only_reads_and_chooses: 敵の行動の選び方が戦闘の変更入口や乱数の生成を使わないことを静的に検査します]
    #   処理: [1: 変更系の呼出しと乱数の生成が無いことを確認します]
    #   引数: [self: 検査のテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_enemy_action_only_reads_and_chooses(self):
        source = (ROOT / "gdscript/application/enemy_action.gd").read_text(encoding="utf-8")
        for forbidden in (
            ".resolve_",
            ".pay_mp(",
            ".take_damage(",
            ".heal(",
            ".claim(",
            ".finish(",
            ".begin_round(",
            ".next_actor(",
            "randf(",
            "randi(",
            "RandomNumberGenerator",
            "save(",
        ):
            self.assertNotIn(forbidden, source)

    # {
    #   責務: [test_forecast_uses_read_only_action_checks: 見込みダメージが、実行と同じ検査を資源の変更なしで使うことを静的に検査します]
    #   処理: [
    #     1: 敵の行動の選び方が、Sessionの見込みの入口を使うことを確認します
    #     2: 4つの行動処理のpreviewが、_validateを返すだけであることを確認します
    #   ]
    #   引数: [self: 検査のテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_forecast_uses_read_only_action_checks(self):
        source = (ROOT / "gdscript/application/enemy_action.gd").read_text(encoding="utf-8")
        self.assertIn("battle.preview_damage(", source)
        for name in ("normal_attack", "physical_skill", "magic_skill", "status_physical_skill"):
            action = (ROOT / f"gdscript/engine/{name}_action.gd").read_text(encoding="utf-8")
            self.assertIn("func preview(request: Variant) -> Dictionary:\n\treturn _validate(request)\n\n", action)

    # {
    #   責務: [test_drain_mp_candidate_uses_read_only_absorb_forecast: MP吸収の候補が、耐性を反映した読み取り専用の吸収量の見込みで外されることを静的に検査します]
    #   処理: [
    #     1: 敵の行動の選び方が、吸MPの見込みの入口を呼ぶことを確認します
    #     2: 戦闘の入口が、吸MPの行動処理のpreviewだけを使って吸収量を返すことを確認します
    #     3: 実Godotの検査に、精神無効の主人公と普通の耐性の場合の両方があることを確認します
    #   ]
    #   引数: [self: 検査のテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_drain_mp_candidate_uses_read_only_absorb_forecast(self):
        action = (ROOT / "gdscript/application/enemy_action.gd").read_text(encoding="utf-8")
        self.assertIn("battle.preview_drain_mp(", action)
        session = (ROOT / "gdscript/application/battle_session_application.gd").read_text(encoding="utf-8")
        self.assertIn("func preview_drain_mp(", session)
        self.assertIn("_drain_magic.preview(request)", session)
        probe = (ROOT / "gdscript/tests/run_enemy_action_probe.gd").read_text(encoding="utf-8")
        self.assertIn('_session_of("hero", 5, "slime", 10)', probe)
        self.assertIn("_check_drain_mp_needs_absorb()", probe)

    # {
    #   責務: [test_status_physical_candidate_uses_read_only_affliction_forecast: 状態も付ける物理の候補が、付与の見込みを読み取り専用で使うことを静的に検査します]
    #   処理: [
    #     1: 敵の行動の選び方が、状態付き物理の見込みの入口を呼ぶことを確認します
    #     2: 戦闘の入口と状態付き物理の行動処理が、読み取り専用の見込みの入口を持つことを確認します
    #   ]
    #   引数: [self: 検査のテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_status_physical_candidate_uses_read_only_affliction_forecast(self):
        action = (ROOT / "gdscript/application/enemy_action.gd").read_text(encoding="utf-8")
        self.assertIn("battle.preview_status_physical(", action)
        session = (ROOT / "gdscript/application/battle_session_application.gd").read_text(encoding="utf-8")
        self.assertIn("func preview_status_physical(", session)
        self.assertIn("_status_physical.preview_status(request)", session)
        physical = (ROOT / "gdscript/engine/status_physical_skill_action.gd").read_text(encoding="utf-8")
        self.assertIn("func preview_status(request: Variant) -> Dictionary:", physical)


# {
#   責務: [EnemyActionGodotTests: 専用の内容フォルダで実Godotの敵の特技を、行動の選び方と戦闘の入口から検査します]
#   フィールド: [
#     setUp: 共用Rosterの一時領域準備処理
#     add_enemy_skills: スライムに検査用の特技を覚えさせる処理
#   ]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real enemy action probes")
class EnemyActionGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [add_enemy_skills: 一時の内容フォルダのスライムが、検査に使う特技をレベル1から覚えるようにします]
    #   処理: [1: スライムの習得表を、通常攻撃・ぼうぎょ・たいあたり・小回復・ピオラ・集中・氷と火の魔法・MP吸収を覚える表へ置き換えます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def add_enemy_skills(self):
        learnset = self.content / "data" / "species" / "slime" / "skills.json"
        skill_ids = [
            "attack",
            "defend",
            "body_bash",
            "small_heal",
            "piora",
            "focus",
            "ice_shard",
            "fireball",
            "possess",
            "paralysis_needle",
        ]
        entries = [{"level": 1, "skill_id": skill_id} for skill_id in skill_ids]
        learnset.write_text(json.dumps({"schema_version": 1, "learnset": entries}), encoding="utf-8")
        # まひが効かない味方として、検査用の一時領域のゴーストにまひの無効を足します。実データは変えません。
        ghost = self.content / "data" / "species" / "ghost" / "species.json"
        ghost_data = json.loads(ghost.read_text(encoding="utf-8"))
        ghost_data["status_resistances"]["paralysis"] = "immune"
        ghost.write_text(json.dumps(ghost_data, ensure_ascii=False), encoding="utf-8")

    # {
    #   責務: [test_real_godot_enemy_action: 敵の特技の行動選び・実行・断り時の切り替え・敗北を実Godotで検証します]
    #   処理: [
    #     1: 検査用の習得表を書き、資源をimportします
    #     2: probeを実行し、失敗一覧が空であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_enemy_action(self):
        self.add_enemy_skills()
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
        result = run_godot("res://tests/run_enemy_action_probe.gd", self.content)
        self.assertEqual(result, {"ok": True, "failures": []})
