# {
#   責務: [test_battle_dialogue: 戦闘セリフ条件契約のPython評価器とDataValidator検証をテストする]
#   フィールド: []
# }
from __future__ import annotations

import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT / "src"))

from kadoka_engine.data_validator import DataValidator
from kadoka_quest.core.battle_dialogue import (
    evaluate_battle_dialogues,
    extract_conditions,
    matches_condition,
    select_battle_dialogue,
    validate_battle_dialogues_data,
)


# {
#   責務: [BattleDialogueContractTests: 戦闘セリフ条件の一致・不一致・優先度・未設定・バリデーションを検査する]
#   フィールド: []
# }
class BattleDialogueContractTests(unittest.TestCase):
    # {
    #   責務: [test_unset_species_returns_empty_candidates: battle_dialogues未設定・None・空配列は従来通り空を返す]
    #   処理: [1: 未設定・None・空配列・None種族で空リストとNone選択結果を検証する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_unset_species_returns_empty_candidates(self) -> None:
        event = {"event": "use_skill", "skill_id": "fireball"}
        self.assertEqual(evaluate_battle_dialogues(None, event), [])
        self.assertEqual(evaluate_battle_dialogues({"id": "slime"}, event), [])
        self.assertEqual(evaluate_battle_dialogues({"id": "slime", "battle_dialogues": None}, event), [])
        self.assertEqual(evaluate_battle_dialogues({"id": "slime", "battle_dialogues": []}, event), [])
        self.assertIsNone(select_battle_dialogue({"id": "slime"}, event))

    # {
    #   責務: [test_use_skill_and_take_hit_matching: スキル使用・被弾・属性・種族条件のAND一致と不一致を検査する]
    #   処理: [1: 条件付きエントリ群を定義し、一致・不一致イベントで候補結果を比較する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_use_skill_and_take_hit_matching(self) -> None:
        species = {
            "id": "slime",
            "battle_dialogues": [
                {"id": "cast_fire", "event": "use_skill", "skill_id": "fireball", "text": "もえろ！"},
                {
                    "id": "hit_fire_big",
                    "when": {
                        "event": "take_hit",
                        "element": "fire",
                        "min_damage": 20,
                        "species_id": "slime",
                    },
                    "text": "あついっ！",
                },
                {"id": "start", "event": "battle_start", "text": "ぷるぷる！"},
                {"id": "win", "event": "victory", "text": "やったー！"},
            ],
        }
        # スキル使用一致・不一致
        matched_skill = evaluate_battle_dialogues(species, {"event": "use_skill", "skill_id": "fireball"})
        self.assertEqual([item["id"] for item in matched_skill], ["cast_fire"])
        self.assertEqual(evaluate_battle_dialogues(species, {"event": "use_skill", "skill_id": "splash"}), [])

        # 被弾属性・ダメージ閾値・種族一致
        hit_match = {"event": "take_hit", "element": "fire", "damage": 20, "species_id": "slime"}
        self.assertEqual([item["id"] for item in evaluate_battle_dialogues(species, hit_match)], ["hit_fire_big"])
        # ダメージ未満・属性違い・種族違いはいずれも不一致
        self.assertEqual(
            evaluate_battle_dialogues(species, {"event": "take_hit", "element": "fire", "damage": 19, "species_id": "slime"}),
            [],
        )
        self.assertEqual(
            evaluate_battle_dialogues(species, {"event": "take_hit", "element": "ice", "damage": 30, "species_id": "slime"}),
            [],
        )
        self.assertEqual(
            evaluate_battle_dialogues(species, {"event": "take_hit", "element": "fire", "damage": 30, "species_id": "kadoka"}),
            [],
        )
        # battle_start / victory
        self.assertEqual(select_battle_dialogue(species, {"event": "battle_start"})["text"], "ぷるぷる！")
        self.assertEqual(select_battle_dialogue(species, {"event": "victory"})["text"], "やったー！")

    # {
    #   責務: [test_numeric_thresholds_and_missing_event_fields: max_damage・割合条件の境界値と欠損時の不一致を検査する]
    #   処理: [1: max_damage・min_damage_ratio・max_hp_ratioの境界値一致と欠損時の不一致を確認する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_numeric_thresholds_and_missing_event_fields(self) -> None:
        entry = {
            "event": "take_hit",
            "min_damage": 5,
            "max_damage": 15,
            "min_damage_ratio": 0.25,
            "max_hp_ratio": 0.5,
            "text": "まだまだ！",
        }
        self.assertTrue(
            matches_condition(
                entry,
                {"event": "take_hit", "damage": 5, "damage_ratio": 0.25, "actor_hp_ratio": 0.5},
            )
        )
        self.assertTrue(
            matches_condition(
                entry,
                {"event": "take_hit", "damage": 15, "damage_ratio": 0.6, "actor_hp_ratio": 0.1},
            )
        )
        self.assertFalse(
            matches_condition(
                entry,
                {"event": "take_hit", "damage": 16, "damage_ratio": 0.6, "actor_hp_ratio": 0.1},
            )
        )
        self.assertFalse(
            matches_condition(
                entry,
                {"event": "take_hit", "damage": 10, "damage_ratio": 0.24, "actor_hp_ratio": 0.1},
            )
        )
        self.assertFalse(
            matches_condition(
                entry,
                {"event": "take_hit", "damage": 10, "damage_ratio": 0.3, "actor_hp_ratio": 0.51},
            )
        )
        # 必要な数値キーが欠損している場合は不一致
        self.assertFalse(matches_condition(entry, {"event": "take_hit", "damage": 10}))
        # boolは数値扱いしない
        self.assertFalse(
            matches_condition(
                {"min_damage": 1, "text": "ng"},
                {"event": "take_hit", "damage": True},
            )
        )

    # {
    #   責務: [test_priority_sort_and_when_override: priority降順の安定ソートとwhenによる条件統合を確認する]
    #   処理: [1: 同priorityで定義順が維持され、高priorityが先頭になることを確認する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_priority_sort_and_when_override(self) -> None:
        species = {
            "id": "kadoka",
            "battle_dialogues": [
                {"id": "low", "event": "take_hit", "priority": 1, "text": "いてっ"},
                {"id": "high_a", "event": "take_hit", "priority": 10, "text": "痛すぎる！"},
                {"id": "high_b", "event": "take_hit", "priority": 10, "text": "効いたな！"},
                {"id": "empty_text", "event": "take_hit", "text": "   "},
            ],
        }
        matched = evaluate_battle_dialogues(species, {"event": "take_hit"})
        self.assertEqual([item["id"] for item in matched], ["high_a", "high_b", "low"])
        self.assertEqual(select_battle_dialogue(species, {"event": "take_hit"})["id"], "high_a")

        merged = extract_conditions({"event": "use_skill", "element": "fire", "when": {"element": "ice"}})
        self.assertEqual(merged, {"event": "use_skill", "element": "ice"})

    # {
    #   責務: [test_validator_accepts_valid_or_unset_and_rejects_invalid: DataValidatorと純粋検証関数の振る舞いを確認する]
    #   処理: [1: 正常定義・未設定を通し、不正な型・text欠落・条件型不正を検出する]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_validator_accepts_valid_or_unset_and_rejects_invalid(self) -> None:
        self.assertEqual(validate_battle_dialogues_data(None), [])
        self.assertEqual(
            validate_battle_dialogues_data(
                [{"text": "行くぞ！", "when": {"event": "use_skill", "skill_id": "fireball", "min_damage": 0}}]
            ),
            [],
        )
        codes = {
            item["code"]
            for item in validate_battle_dialogues_data(
                [
                    "not_a_dict",
                    {"text": ""},
                    {"text": "ok", "when": "bad"},
                    {"text": "ok", "priority": True},
                    {"text": "ok", "event": ""},
                    {"text": "ok", "min_damage": "10"},
                ]
            )
        }
        self.assertEqual(
            codes,
            {
                "species.battle_dialogue_entry_invalid",
                "species.battle_dialogue_text_invalid",
                "species.battle_dialogue_when_invalid",
                "species.battle_dialogue_priority_invalid",
                "species.battle_dialogue_condition_invalid",
            },
        )

        # DataValidator経由でspecies.jsonにbattle_dialoguesがある場合の検証を確認
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "data"
            shutil.copytree(PROJECT_ROOT / "data", root)
            species_path = root / "species" / "slime" / "species.json"
            species = json.loads(species_path.read_text(encoding="utf-8"))
            species["battle_dialogues"] = [
                {"text": "やった！", "event": "victory"},
            ]
            species_path.write_text(json.dumps(species, ensure_ascii=False), encoding="utf-8")
            self.assertEqual(DataValidator(root).validate(), [])

            species["battle_dialogues"] = [{"event": "use_skill", "min_damage": False}]
            species_path.write_text(json.dumps(species, ensure_ascii=False), encoding="utf-8")
            issue_codes = {issue["code"] for issue in DataValidator(root).validate()}
            self.assertIn("species.battle_dialogue_text_invalid", issue_codes)
            self.assertIn("species.battle_dialogue_condition_invalid", issue_codes)


if __name__ == "__main__":
    unittest.main()
