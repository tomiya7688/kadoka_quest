# {
#   責務: [test_battle_individual_commands: 仲間への個別命令・主人公100%従属・AI従属度判定・フォールバック・後方互換を検証する]
#   フィールド: []
# }
from __future__ import annotations

import random
import sys
import unittest
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT / "src"))

from kadoka_quest.core.ai import (
    DEFAULT_COMMAND_OBEDIENCE,
    ai_from_dict,
    ai_to_dict,
    clamp_command_obedience,
    default_ai,
    get_command_obedience,
)
from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.data.repository import GameRepository


# {
#   責務: [_make_record: テスト用のMonsterRecordを簡易生成する]
#   処理: [1: 指定の種族・ID・名前・レベル・AI辞書からMonsterRecordを構築する]
#   引数: [
#     species_id: 種族ID（str）
#     monster_id: 個体ID（str）
#     name: 表示名（str）
#     level: レベル（int）
#     ai: 個体AI辞書。Noneなら既定AIを使う（dict | None）
#   ]
#   戻り値: [result: 構築したMonsterRecord（MonsterRecord）]
# }
def _make_record(
    species_id: str,
    monster_id: str,
    name: str,
    level: int = 20,
    ai: dict | None = None,
) -> MonsterRecord:
    return MonsterRecord(
        {
            "schema_version": 1,
            "id": monster_id,
            "species_id": species_id,
            "name": name,
            "level": level,
            "plus_choices": [],
            "equipment_id": None,
        },
        default_ai() if ai is None else ai,
    )


# {
#   責務: [BattleIndividualCommandsTests: 個別命令契約とBattleEngineの従属度判定を検証するテスト群]
#   フィールド: [
#     repository: テストで共有するGameRepository
#   ]
# }
class BattleIndividualCommandsTests(unittest.TestCase):
    # {
    #   責務: [setUp: 各テストで使うGameRepositoryを初期化する]
    #   処理: [1: GameRepositoryを構築してself.repositoryへ保持する]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        self.repository = GameRepository()

    # {
    #   責務: [test_legacy_ai_json_backward_compatibility: command_obedience欠損の既存ai.jsonが既定値0.75で後方互換読み込みできることを検証する]
    #   処理: [
    #     1: command_obedienceキーを含まない旧ai.json辞書をai_from_dict/get_command_obedienceへ渡す
    #     2: 既定値0.75補完・範囲外クランプ・不正値フォールバック・既存キー維持を確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_legacy_ai_json_backward_compatibility(self) -> None:
        legacy_ai = {
            "schema_version": 1,
            "profile": "support",
            "tactic": "careful",
            "weights": {"damage": 0.4, "survival": 0.6, "support": 0.7, "mp_care": 0.5},
            "kind_preferences": {"heal": 0.2},
            "action_preferences": {"small_heal": 0.15},
            "context_preferences": {},
            "context_actions": {},
            "battles": 5,
            "actions": 12,
            "custom_mod_flag": "keep_me",
        }
        self.assertEqual(get_command_obedience(legacy_ai), DEFAULT_COMMAND_OBEDIENCE)
        loaded = ai_from_dict(legacy_ai)
        self.assertEqual(loaded["command_obedience"], 0.75)
        self.assertEqual(loaded["custom_mod_flag"], "keep_me")
        self.assertEqual(loaded["battles"], 5)
        # 入力辞書を破壊しないこと
        self.assertNotIn("command_obedience", legacy_ai)

        exported = ai_to_dict({**legacy_ai, "command_obedience": 1.8})
        self.assertEqual(exported["command_obedience"], 1.0)
        self.assertEqual(clamp_command_obedience(-0.5), 0.0)
        self.assertEqual(clamp_command_obedience("invalid"), 0.75)
        self.assertEqual(clamp_command_obedience(True), 0.75)
        self.assertEqual(clamp_command_obedience(float("nan")), 0.75)

    # {
    #   責務: [test_hero_obeys_valid_commands_100_percent_regardless_of_seed_or_obedience_field: 主人公がシードやcommand_obedience設定に関係なく100%命令に従うことを検証する]
    #   処理: [
    #     1: command_obedience=0.0を設定した主人公へ複数シードでdefend命令を出す
    #     2: 全てのシードでdefendを実行し、受諾ログが出ることと従属抽選用の乱数を消費しないことを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_hero_obeys_valid_commands_100_percent_regardless_of_seed_or_obedience_field(self) -> None:
        for seed in range(25):
            hero_ai = default_ai(command_obedience=0.0)
            hero = _make_record("hero", "hero_1", "主人公", level=15, ai=hero_ai)
            enemy = _make_record("slime", "enemy_1", "スライム", level=10)
            engine = BattleEngine(self.repository, [hero], [enemy], rng=random.Random(seed), learning_enabled=False)
            round_logs = engine.run_round(
                [{"actor_id": "hero_1", "mode": "commanded", "skill_id": "defend", "target_id": None}]
            )
            self.assertEqual(engine.allies[0].action_history, ["defend"], f"seed={seed}")
            self.assertTrue(any("命令" in line and "受諾" in line for line in round_logs), round_logs)
            self.assertFalse(any("拒否" in line for line in round_logs), round_logs)

    # {
    #   責務: [test_ally_with_obedience_one_always_accepts_command: command_obedience=1.0の仲間が常に命令を受諾することを検証する]
    #   処理: [
    #     1: command_obedience=1.0のスライムへ複数シードでdefend命令を出す
    #     2: 全シードでdefendが実行され、受諾ログが出ることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_ally_with_obedience_one_always_accepts_command(self) -> None:
        for seed in range(20):
            ally = _make_record("slime", "ally_1", "スラりん", level=15, ai=default_ai(command_obedience=1.0))
            enemy = _make_record("slime", "enemy_1", "敵スライム", level=10)
            engine = BattleEngine(self.repository, [ally], [enemy], rng=random.Random(seed), learning_enabled=False)
            round_logs = engine.run_round(
                [{"actor_id": "ally_1", "mode": "commanded", "skill_id": "defend", "target_id": None}]
            )
            self.assertEqual(engine.allies[0].action_history, ["defend"], f"seed={seed}")
            self.assertTrue(any("命令" in line and "受諾" in line for line in round_logs), round_logs)

    # {
    #   責務: [test_ally_with_obedience_zero_refuses_and_acts_autonomously: command_obedience=0.0の仲間が命令を拒否しても棒立ちにならず通常AIで行動することを検証する]
    #   処理: [
    #     1: aggressive戦術かつcommand_obedience=0.0の仲間へdefend命令を出す
    #     2: 命令拒否ログが出つつも、棒立ちにならず通常AIが選んだ技を実行することを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_ally_with_obedience_zero_refuses_and_acts_autonomously(self) -> None:
        ai = default_ai(profile="normal", tactic="aggressive", command_obedience=0.0)
        ai["action_preferences"] = {"attack": 0.9, "defend": -0.9}
        ally = _make_record("slime", "ally_1", "きまぐれスライム", level=15, ai=ai)
        enemy = _make_record("slime", "enemy_1", "敵スライム", level=10)
        engine = BattleEngine(self.repository, [ally], [enemy], rng=random.Random(42), learning_enabled=False)
        round_logs = engine.run_round([{"actor_id": "ally_1", "mode": "commanded", "skill_id": "defend", "target_id": None}])
        self.assertEqual(len(engine.allies[0].action_history), 1)
        self.assertEqual(engine.allies[0].action_history[0], "attack")
        self.assertTrue(any("命令" in line and "拒否" in line and "自律行動" in line for line in round_logs), round_logs)

    # {
    #   責務: [test_intermediate_obedience_is_deterministic_with_fixed_seed: 中間従属度で固定シードによる決定論的な受諾と拒否の両方が起きることを検証する]
    #   処理: [
    #     1: command_obedience=0.5の仲間に対し複数シードで実行し、受諾と拒否の両方が発生することを確認する
    #     2: 同じシードで再実行すると完全に同じ結果になることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_intermediate_obedience_is_deterministic_with_fixed_seed(self) -> None:
        outcomes: list[bool] = []
        for seed in range(30):
            ally = _make_record("slime", "ally_1", "なかま", level=15, ai=default_ai(command_obedience=0.5))
            enemy = _make_record("slime", "enemy_1", "敵", level=10)
            engine = BattleEngine(self.repository, [ally], [enemy], rng=random.Random(seed), learning_enabled=False)
            logs = engine.run_round([{"actor_id": "ally_1", "mode": "commanded", "skill_id": "defend", "target_id": None}])
            accepted = any("受諾" in line for line in logs)
            refused = any("拒否" in line for line in logs)
            self.assertNotEqual(accepted, refused)
            outcomes.append(accepted)
        self.assertTrue(any(outcomes))
        self.assertTrue(any(not item for item in outcomes))

        # 固定シード再現性の確認
        ally_a = _make_record("slime", "ally_1", "なかま", level=15, ai=default_ai(command_obedience=0.5))
        enemy_a = _make_record("slime", "enemy_1", "敵", level=10)
        logs_a = BattleEngine(self.repository, [ally_a], [enemy_a], rng=random.Random(7), learning_enabled=False).run_round(
            [{"actor_id": "ally_1", "mode": "commanded", "skill_id": "defend", "target_id": None}]
        )

        ally_b = _make_record("slime", "ally_1", "なかま", level=15, ai=default_ai(command_obedience=0.5))
        enemy_b = _make_record("slime", "enemy_1", "敵", level=10)
        logs_b = BattleEngine(self.repository, [ally_b], [enemy_b], rng=random.Random(7), learning_enabled=False).run_round(
            [{"actor_id": "ally_1", "mode": "commanded", "skill_id": "defend", "target_id": None}]
        )
        self.assertEqual(logs_a, logs_b)

    # {
    #   責務: [test_target_priority_on_accept_and_discard_on_refusal: 命令受諾時は指定対象を優先し、拒否時は指定対象を破棄してAI既定対象へ戻ることを検証する]
    #   処理: [
    #     1: 敵1を瀕死・敵2を満HPにし、敵2を指定したattack命令を受諾させると敵2へ攻撃することを確認する
    #     2: 同じ盤面でobedience=0.0により命令拒否すると、指定した敵2ではなくAI既定の低HP敵1を攻撃することを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_target_priority_on_accept_and_discard_on_refusal(self) -> None:
        # 1. 受諾時は指定対象 enemy_2 を優先攻撃する
        hero = _make_record("hero", "hero_1", "主人公", level=20)
        enemy_low = _make_record("slime", "enemy_1", "てきA", level=20)
        enemy_full = _make_record("slime", "enemy_2", "てきB", level=20)
        engine = BattleEngine(self.repository, [hero], [enemy_low, enemy_full], rng=random.Random(10), learning_enabled=False)
        engine.enemies[0].hp = max(1, engine.enemies[0].stats["hp"] // 4)
        low_hp_before = engine.enemies[0].hp
        full_hp_before = engine.enemies[1].hp
        engine._take_action(
            engine.allies[0],
            engine._living(engine.enemies),
            engine._living(engine.allies),
            command_plan={"actor_id": "hero_1", "mode": "commanded", "skill_id": "attack", "target_id": "enemy_2"},
        )
        self.assertEqual(engine.enemies[0].hp, low_hp_before)
        self.assertLess(engine.enemies[1].hp, full_hp_before)

        # 2. 拒否時は指定対象 enemy_2 を破棄し、AIの既定基準（低HPの enemy_1）を狙う
        refuse_ai = default_ai(tactic="aggressive", command_obedience=0.0)
        refuse_ai["action_preferences"] = {"attack": 1.0, "defend": -1.0, "body_bash": -1.0}
        ally = _make_record("slime", "ally_1", "きまぐれ", level=20, ai=refuse_ai)
        enemy_low2 = _make_record("slime", "enemy_1", "てきA", level=20)
        enemy_full2 = _make_record("slime", "enemy_2", "てきB", level=20)
        engine2 = BattleEngine(
            self.repository, [ally], [enemy_low2, enemy_full2], rng=random.Random(10), learning_enabled=False
        )
        engine2.enemies[0].hp = max(1, engine2.enemies[0].stats["hp"] // 4)
        low_hp_before2 = engine2.enemies[0].hp
        full_hp_before2 = engine2.enemies[1].hp
        engine2._take_action(
            engine2.allies[0],
            engine2._living(engine2.enemies),
            engine2._living(engine2.allies),
            command_plan={"actor_id": "ally_1", "mode": "commanded", "skill_id": "attack", "target_id": "enemy_2"},
        )
        self.assertLess(engine2.enemies[0].hp, low_hp_before2)
        self.assertEqual(engine2.enemies[1].hp, full_hp_before2)

    # {
    #   責務: [test_unexecutable_command_falls_back_safely_to_ai: MP不足・未習得・物理封印時の命令がクラッシュせず安全に通常AIへフォールバックすることを検証する]
    #   処理: [
    #     1: MP=0でMP消費スキルを命令した場合に通常AIへフォールバックすることを確認する
    #     2: 未習得スキルIDを命令した場合に通常AIへフォールバックすることを確認する
    #     3: 物理封印中に物理技を命令した場合に通常AIへフォールバックすることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_unexecutable_command_falls_back_safely_to_ai(self) -> None:
        # MP不足ケース
        mage = _make_record("hidaneko", "ally_mage", "ヒダネコ", level=20, ai=default_ai(command_obedience=1.0))
        enemy = _make_record("slime", "enemy_1", "敵", level=10)
        engine = BattleEngine(self.repository, [mage], [enemy], rng=random.Random(1), learning_enabled=False)
        engine.allies[0].mp = 0
        logs = engine.run_round(
            [{"actor_id": "ally_mage", "mode": "commanded", "skill_id": "fireball", "target_id": "enemy_1"}]
        )
        self.assertEqual(len(engine.allies[0].action_history), 1)
        self.assertNotEqual(engine.allies[0].action_history[0], "fireball")
        self.assertTrue(any("命令を実行できず" in line and "自律行動" in line for line in logs), logs)

        # 未習得ケース
        hero = _make_record("hero", "hero_1", "主人公", level=10)
        engine2 = BattleEngine(self.repository, [hero], [enemy], rng=random.Random(2), learning_enabled=False)
        logs2 = engine2.run_round(
            [{"actor_id": "hero_1", "mode": "commanded", "skill_id": "nonexistent_skill", "target_id": None}]
        )
        self.assertEqual(len(engine2.allies[0].action_history), 1)
        self.assertTrue(any("命令を実行できず" in line for line in logs2), logs2)

        # 物理封印ケース
        hero2 = _make_record("hero", "hero_1", "主人公", level=10)
        engine3 = BattleEngine(self.repository, [hero2], [enemy], rng=random.Random(3), learning_enabled=False)
        engine3.allies[0].physical_locked = 1
        logs3 = engine3.run_round([{"actor_id": "hero_1", "mode": "commanded", "skill_id": "attack", "target_id": "enemy_1"}])
        self.assertEqual(len(engine3.allies[0].action_history), 1)
        self.assertNotEqual(engine3.allies[0].action_history[0], "attack")
        self.assertTrue(any("命令を実行できず" in line for line in logs3), logs3)

    # {
    #   責務: [test_auto_mode_and_enemies_use_standard_ai: mode=autoの味方と敵は従来通り通常AIで行動することを検証する]
    #   処理: [
    #     1: 味方にmode=auto、敵にcommanded計画を渡して1ラウンド実行する
    #     2: 味方・敵ともに命令受諾/拒否ログを出さず通常AIで行動することを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_auto_mode_and_enemies_use_standard_ai(self) -> None:
        ally = _make_record("slime", "ally_1", "なかま", level=15, ai=default_ai(command_obedience=1.0))
        enemy = _make_record("slime", "enemy_1", "敵", level=15, ai=default_ai(command_obedience=1.0))
        engine = BattleEngine(self.repository, [ally], [enemy], rng=random.Random(9), learning_enabled=False)
        logs = engine.run_round(
            [
                {"actor_id": "ally_1", "mode": "auto"},
                {"actor_id": "enemy_1", "mode": "commanded", "skill_id": "defend", "target_id": None},
            ]
        )
        self.assertFalse(any("命令" in line for line in logs), logs)
        self.assertEqual(len(engine.allies[0].action_history), 1)
        self.assertEqual(len(engine.enemies[0].action_history), 1)

    # {
    #   責務: [test_ai_learning_is_preserved_without_modifying_obedience: 命令受諾時・拒否時ともに行動結果学習が維持され、command_obedience自体は変化しないことを検証する]
    #   処理: [
    #     1: learning_enabled=Trueで命令受諾と命令拒否をそれぞれ実行する
    #     2: actionsとaction_preferencesが更新され、command_obedienceは変更されないことを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_ai_learning_is_preserved_without_modifying_obedience(self) -> None:
        # 受諾時
        ally_accept = _make_record("slime", "ally_1", "素直", level=15, ai=default_ai(command_obedience=1.0))
        enemy = _make_record("slime", "enemy_1", "敵", level=10)
        engine_accept = BattleEngine(self.repository, [ally_accept], [enemy], rng=random.Random(11), learning_enabled=True)
        engine_accept.run_round([{"actor_id": "ally_1", "mode": "commanded", "skill_id": "defend", "target_id": None}])
        self.assertEqual(ally_accept.ai["actions"], 1)
        self.assertGreater(ally_accept.ai["action_preferences"].get("defend", 0.0), 0.0)
        self.assertEqual(ally_accept.ai["command_obedience"], 1.0)

        # 拒否時
        refuse_ai = default_ai(tactic="aggressive", command_obedience=0.0)
        ally_refuse = _make_record("slime", "ally_2", "自律", level=15, ai=refuse_ai)
        enemy2 = _make_record("slime", "enemy_2", "敵", level=10)
        engine_refuse = BattleEngine(self.repository, [ally_refuse], [enemy2], rng=random.Random(12), learning_enabled=True)
        engine_refuse.run_round([{"actor_id": "ally_2", "mode": "commanded", "skill_id": "defend", "target_id": None}])
        self.assertEqual(ally_refuse.ai["actions"], 1)
        executed_skill = engine_refuse.allies[0].action_history[0]
        self.assertIn(executed_skill, ally_refuse.ai["action_preferences"])
        self.assertEqual(ally_refuse.ai["command_obedience"], 0.0)

    # {
    #   責務: [test_ally_equal_in_content_to_enemy_still_accepts_command: 敵と内容が等しい味方でも個別命令が受諾されることを検証する]
    #   処理: [
    #     1: 味方と敵に同じ内容のMonsterRecordを与え、両者が==で等しいことを確認する
    #     2: 味方へcommanded計画を渡して_take_actionを呼び、命令受諾ログと指定技の実行を確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_ally_equal_in_content_to_enemy_still_accepts_command(self) -> None:
        ally = _make_record("slime", "same_1", "おなじ", level=15, ai=default_ai(command_obedience=1.0))
        twin = _make_record("slime", "same_1", "おなじ", level=15, ai=default_ai(command_obedience=1.0))
        engine = BattleEngine(self.repository, [ally], [twin], rng=random.Random(5), learning_enabled=False)
        self.assertEqual(engine.allies[0], engine.enemies[0])
        engine._take_action(
            engine.allies[0],
            engine._living(engine.enemies),
            engine._living(engine.allies),
            command_plan={"actor_id": "same_1", "mode": "commanded", "skill_id": "defend", "target_id": None},
        )
        self.assertEqual(engine.allies[0].action_history, ["defend"])
        self.assertTrue(any("命令" in line and "受諾" in line for line in engine.log), engine.log)

    # {
    #   責務: [test_run_round_without_plans_uses_three_argument_take_action: 命令計画がない時にrun_roundが3引数の_take_actionを呼ぶことを検証する]
    #   処理: [
    #     1: _take_actionを3引数だけを受け取る代役に差し替える
    #     2: 命令なしでrun_roundを1回実行し、代役が生存者全員分呼ばれ、ラウンドログが返ることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_run_round_without_plans_uses_three_argument_take_action(self) -> None:
        hero = _make_record("hero", "hero_1", "主人公", level=15)
        enemy = _make_record("slime", "enemy_1", "スライム", level=10)
        engine = BattleEngine(self.repository, [hero], [enemy], rng=random.Random(3), learning_enabled=False)
        calls: list[str] = []

        # {
        #   責務: [stub_take_action: 3引数だけを受け取り、行動した個体名を記録する代役]
        #   処理: [1: 行動個体の名前をcallsへ追加し、command_planを受け取れば TypeError になる]
        #   引数: [
        #     actor: 行動個体（Combatant）
        #     foes: 敵候補列（list[Combatant]）
        #     friends: 友軍候補列（list[Combatant]）
        #   ]
        #   戻り値: [result: なし（None）]
        # }
        def stub_take_action(actor, foes, friends):
            calls.append(actor.name)

        engine._take_action = stub_take_action
        logs = engine.run_round()
        self.assertEqual(sorted(calls), ["スライム", "主人公"])
        self.assertTrue(any("1ターン" in line for line in logs), logs)


if __name__ == "__main__":
    unittest.main()
