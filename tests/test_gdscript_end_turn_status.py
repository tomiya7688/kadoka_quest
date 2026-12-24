"""ターン終了時の出血ダメージ予測とSession適用を、実GodotとPython正本で比較します。"""

# {
#   責務: [test_gdscript_end_turn_status: 終了時ダメージの数値互換・順序・停止・一回適用・非変更境界を検証します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import copy
import itertools
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

import test_gdscript_roster as fixture
import test_gdscript_turn_order as turn
from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.combatant import Combatant
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.data.repository import GameRepository


# {
#   責務: [EndTurnStatusTests: 実Godotプローブの観測を実Pythonの終了時状態処理と照合します]
#   フィールド: [folder: プローブ要求JSONだけを作る専用一時領域（Path）]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real end-turn status probes")
class EndTurnStatusTests(unittest.TestCase):
    # {
    #   責務: [setUp: 実セーブと独立したプローブ要求先を用意します]
    #   処理: [1: 専用一時領域を作ります]
    #   引数: [self: 専用領域の所有者]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-end-turn-")
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)

    # {
    #   責務: [invoke: ケースを実Godotへ渡し、診断のない観測だけを返します]
    #   処理: [1: 専用JSONを書いてプローブを実行し、解析/実行診断と非ゼロ終了を失敗にします]
    #   引数: [
    #     self: 専用領域の所有者
    #     cases: プローブ専用ケースの列（list）
    #   ]
    #   戻り値: [result: 各ケースの観測（list）]
    # }
    def invoke(self, cases):
        path = self.folder / "request.json"
        path.write_text(json.dumps({"cases": cases}), encoding="utf-8")
        process = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(fixture.ROOT / "gdscript"),
                "--script",
                "res://tests/run_end_turn_status_probe.gd",
                "--",
                str(path),
            ],
            cwd=self.folder,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
        )
        self.assertEqual(process.returncode, 0, process.stderr + process.stdout)
        self.assertNotIn("SCRIPT ERROR", process.stderr)
        self.assertNotIn("ERROR:", process.stderr)
        for line in process.stdout.splitlines():
            if line.startswith("KADOKA_END_TURN_RESULT="):
                return json.loads(base64.b64decode(line.split("=", 1)[1]))["results"]
        self.fail(process.stderr + process.stdout)

    # {
    #   責務: [unit: 指定ID・速度の満HP個体を作ります]
    #   処理: [1: 共用の比較個体へ最大HPを揃えます]
    #   引数: [
    #     self: 比較先の所有者
    #     name: 個体ID（str）
    #     speed: 基本素早さ（int）
    #     hp: 最大かつ現在のHP（int）
    #   ]
    #   戻り値: [result: 六キー資源snapshot（dict）]
    # }
    def unit(self, name, speed, hp=100):
        snapshot = turn.member(name, speed, hp=hp)
        snapshot["stats"]["hp"] = hp
        return snapshot

    # {
    #   責務: [python_tick: 実Pythonの_tick_end_turn_statusで終了時ダメージを適用し、残HPを返します]
    #   処理: [1: 指定HP・最大HP・状態一覧の個体を作り、対象一体へ実処理を呼びます]
    #   引数: [
    #     self: 比較先の所有者
    #     hp: 現在HP（int）
    #     max_hp: 最大HP（int）
    #     effects: 状態一覧（list）
    #   ]
    #   戻り値: [result: 適用後HP（int）]
    # }
    def python_tick(self, hp, max_hp, effects):
        engine = BattleEngine(GameRepository(fixture.ROOT / "data"), [], [], learning_enabled=False)
        stats = turn.member("x", 10, hp=max_hp)["stats"]
        stats["hp"] = max_hp
        target = Combatant(MonsterRecord(turn.member("x")["identity"], {"keep": [12, 34]}), stats, [], {})
        target.hp, target.status_effects = hp, copy.deepcopy(effects)
        engine._tick_end_turn_status(target)
        return target.hp

    # {
    #   責務: [expected_tick: 出血はPythonの実処理、毒はGodot版の設計（6%・最低1・一回だけ）で、一覧順の残HPを求めます]
    #   処理: [1: 状態を一覧順に一件ずつ適用し、HPが0になったら止めます]
    #   引数: [
    #     self: 比較先の所有者
    #     hp: 現在HP（int）
    #     max_hp: 最大HP（int）
    #     effects: 状態一覧（list）
    #   ]
    #   戻り値: [result: 適用後HP（int）]
    # }
    def expected_tick(self, hp, max_hp, effects):
        poisoned = False
        for effect in effects:
            identifier = effect if isinstance(effect, str) else effect["id"]
            if hp <= 0:
                break
            if identifier == "bleeding":
                hp = self.python_tick(hp, max_hp, [effect])
            elif identifier == "poison" and not poisoned:
                poisoned = True
                hp = max(0, hp - max(1, int(max(1, max_hp) * 0.06)))
        return hp

    # {
    #   責務: [test_quote_matches_python_ticks: 最大HP・現在HP・出血と毒の重複/未知状態の組合せを、Pythonの出血と毒の設計値へ照合します]
    #   処理: [1: 組合せごとに残HP・合計・順序を期待値と比べ、入力保持と返却値の独立性を確認します]
    #   引数: [self: 数値互換を検証するテストケース]
    #   戻り値: [result: なし（None）。不一致はassertionで報告します]
    # }
    def test_quote_matches_python_ticks(self):
        lists = [
            [],
            ["bleeding"],
            [{"id": "bleeding"}, {"id": "bleeding", "removable": False}],
            ["poison", "bleeding", "sleep"],
            [{"id": "poison", "damage": 99}],
            ["bleeding"] * 3,
        ]
        grid = [
            (hp, max_hp, effects)
            for max_hp, effects in itertools.product((1, 49, 50, 51, 100, 999), lists)
            for hp in sorted({1, 2, 3, max(1, max_hp // 2), max_hp})
        ]
        cases = [
            {"op": "quote", "request": {"current_hp": hp, "max_hp": max_hp, "status_effects": effects}}
            for hp, max_hp, effects in grid
        ]
        for (hp, max_hp, effects), observed in zip(grid, self.invoke(cases)):
            with self.subTest(hp=hp, max_hp=max_hp, effects=effects):
                result = observed["result"]
                self.assertTrue(result["ok"], result)
                self.assertEqual(result["remaining_hp"], self.expected_tick(hp, max_hp, effects))
                self.assertEqual(result["total"], hp - result["remaining_hp"])
                self.assertEqual(sum(item["dealt"] for item in result["entries"]), result["total"])
                self.assertTrue(observed["input_preserved"] and observed["independent"])

    # {
    #   責務: [test_quote_rejects_invalid_requests: 不正な要求・HP・状態一覧を理由付きで拒否します]
    #   処理: [1: 型・未知キー・小数/負/真偽値/文字列HP・不正状態を送り、部分予測がないことを確認します]
    #   引数: [self: 拒否を検証するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_quote_rejects_invalid_requests(self):
        good = {"current_hp": 10, "max_hp": 100, "status_effects": ["bleeding"]}
        bad = [
            ("invalid_end_turn_request", [1]),
            ("unsupported_end_turn_request", {**good, "extra": 1}),
            ("invalid_end_turn_hp", {**good, "current_hp": -1}),
            ("invalid_end_turn_hp", {**good, "current_hp": 1.5}),
            ("invalid_end_turn_hp", {**good, "current_hp": True}),
            ("invalid_end_turn_hp", {**good, "current_hp": "5"}),
            ("invalid_end_turn_max_hp", {**good, "max_hp": None}),
            ("invalid_end_turn_hp", {k: v for k, v in good.items() if k != "current_hp"}),
            ("invalid_status_effects", {**good, "status_effects": "bleeding"}),
            ("invalid_status_effects", {**good, "status_effects": ["bleeding", 3]}),
        ]
        observed = self.invoke([{"op": "quote", "request": request} for _, request in bad])
        for (reason, _), item in zip(bad, observed):
            self.assertEqual(item["result"], {"ok": False, "reason": reason})

    # {
    #   責務: [test_session_applies_once_per_round_and_respects_boundaries: ラウンド終了後の一回適用・停止/死亡/逃走/未設定・再送拒否を確認します]
    #   処理: [1: 出血付き四体で終了前拒否・実適用・再送拒否・次ラウンドの再適用・逃走/死亡対象を実行します]
    #   引数: [self: Session適用を検証するテストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_session_applies_once_per_round_and_respects_boundaries(self):
        allies = [self.unit("bleeder", 30), self.unit("clean", 20), self.unit("dying", 10)]
        enemies = [self.unit("foe", 5)]
        statuses = {
            "allies": {"bleeder": ["bleeding", "bleeding"], "clean": [], "dying": ["bleeding"]},
            "enemies": {"foe": ["bleeding"]},
        }
        order = turn.participants(allies, enemies)
        bleeder, clean, dying, foe = (
            turn.key("allies", "bleeder"),
            turn.key("allies", "clean"),
            turn.key("allies", "dying"),
            turn.key("enemies", "foe"),
        )
        steps = [
            {"kind": "end_turn", "target": bleeder},
            {"kind": "round"},
            {"kind": "end_turn", "target": bleeder},
            {"kind": "end_turn", "target": bleeder},
            {"kind": "end_turn", "target": clean},
            {"kind": "end_turn", "target": foe},
            {"kind": "damage", "target": dying, "amount": 99},
            {"kind": "end_turn", "target": dying},
            {"kind": "begin", "order": [bleeder, clean, foe]},
            {"kind": "round"},
            {"kind": "flee", "target": foe},
            {"kind": "end_turn", "target": foe},
            {"kind": "end_turn", "target": {"side": "allies", "id": "ghost"}},
            {"kind": "end_turn", "target": 3},
        ]
        case = {"op": "session", "allies": allies, "enemies": enemies, "statuses": statuses, "order": order, "steps": steps}
        legacy = {**copy.deepcopy(case), "legacy": True, "steps": [{"kind": "round"}, {"kind": "end_turn", "target": bleeder}]}
        modern, old = self.invoke([case, legacy])
        results = [step["result"] for step in modern["steps"]]
        self.assertEqual(results[0], {"ok": False, "reason": "round_not_finished"})
        self.assertEqual(results[2]["total"], 4)
        self.assertEqual(results[2]["hp"], 96)
        self.assertEqual([item["dealt"] for item in results[2]["entries"]], [2, 2])
        self.assertEqual(results[3], {"ok": False, "reason": "end_turn_status_already_applied"})
        self.assertEqual((results[4]["total"], results[4]["hp"]), (0, 100))
        self.assertEqual((results[5]["total"], results[5]["hp"]), (2, 98))
        self.assertEqual((results[7]["total"], results[7]["hp"], results[7]["alive"]), (1, 0, False))
        # 次ラウンドは同じ個体へ再び一回適用でき、逃走/死亡済みは変更しません。
        self.assertTrue(results[8]["ok"], results[8])
        self.assertEqual(results[11], {"ok": True, "applied": False, "reason": "target_not_alive"})
        self.assertEqual(results[12], {"ok": False, "reason": "actor_missing"})
        self.assertEqual(results[13], {"ok": False, "reason": "invalid_actor_key"})
        self.assertEqual(old["steps"][1]["result"], {"ok": False, "reason": "status_not_configured"})
        # 状態一覧は終了時ダメージで変更されません。
        self.assertEqual(modern["statuses"]["teams"]["allies"]["bleeder"], ["bleeding", "bleeding"])


if __name__ == "__main__":
    unittest.main()
