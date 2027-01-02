"""隠れ敵の出現候補・出現抽選・フィールドAI抽選の契約を、実Godotで確認します。"""

# {
#   責務: [test_gdscript_hidden_enemy: 隠れ敵の出現契約がPython版の規則と同じ結果を返すことを実Godotで確認します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import random
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
PREFIX = "KADOKA_HIDDEN_ENEMY_RESULT="


# {
#   責務: [load_json: 正規データのJSONを読みます]
#   処理: [1: 相対パスのファイルをUTF-8で読み、辞書にして返します]
#   引数: [relative: リポジトリからの相対パス（str）]
#   戻り値: [result: 読み込んだJSON（dict）]
# }
def load_json(relative: str) -> dict:
    return json.loads((ROOT / relative).read_text(encoding="utf-8"))


# {
#   責務: [load_blocks: ブロック定義をid別の辞書にまとめます]
#   処理: [1: data/blocksの全JSONを読み、idを鍵にします]
#   引数: []
#   戻り値: [result: idからブロック定義への辞書（dict）]
# }
def load_blocks() -> dict:
    blocks = {}
    for path in sorted((ROOT / "data/blocks").glob("*.json")):
        block = json.loads(path.read_text(encoding="utf-8"))
        blocks[block["id"]] = block
    return blocks


# {
#   責務: [GDScriptHiddenEnemyTests: 隠れ敵の出現契約を実Godotのprobeで検査します]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real hidden enemy probe")
class GDScriptHiddenEnemyTests(unittest.TestCase):
    # {
    #   責務: [run_probe: 要求を渡して実Godotのprobeを実行し、操作ごとの結果を取り出します]
    #   処理: [
    #     1: 操作の並びを一時ファイルのJSONへ書き、実Godotのprobeを起動します
    #     2: スクリプトエラーが無いことと終了コード0を確かめます
    #     3: 結果行を復号して返します
    #   ]
    #   引数: [
    #     self: テストケース
    #     actions: probeで順に実行する操作（list[dict]）
    #   ]
    #   戻り値: [result: 操作ごとの結果（list）]
    # }
    def run_probe(self, actions):
        with tempfile.TemporaryDirectory(prefix="kadoka-hidden-enemy-") as directory:
            path = Path(directory) / "request.json"
            path.write_text(json.dumps({"actions": actions}, ensure_ascii=False), encoding="utf-8")
            result = subprocess.run(
                [
                    str(GODOT),
                    "--headless",
                    "--path",
                    str(ROOT / "gdscript"),
                    "--script",
                    "res://tests/run_hidden_enemy_probe.gd",
                    "--",
                    str(path),
                ],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=180,
                check=False,
            )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1200:])
        self.assertNotIn("SCRIPT ERROR", result.stderr, result.stderr[-2000:])
        lines = [line for line in result.stdout.splitlines() if line.startswith(PREFIX)]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr[-1200:])
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [test_options_and_tiles_match_python_rules: 出現候補の絞り込み・置けるマス・数の上限が、Python版の規則と同じことを確認します]
    #   処理: [
    #     1: ball_slimeとフラグ付きの項目を混ぜた出現表で、候補が規則どおり絞られることを確かめます
    #     2: 正規の森の地図で、置けるマスがPython側で計算した一覧と一致することを確かめます
    #     3: 地図の広さに応じた数の上限を確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_options_and_tiles_match_python_rules(self):
        blocks = load_blocks()
        world = load_json("data/maps/fresh_forest/map.json")
        player = [5, 6]
        expected_tiles = [
            [x, y]
            for y, row in enumerate(world["tiles"])
            for x, block_id in enumerate(row)
            if blocks.get(block_id, {}).get("enemy_spawnable")
            and blocks.get(block_id, {}).get("enemy_walkable")
            and [x, y] != player
        ]
        mixed = {
            "spawns": [
                {"species_id": "ball_slime", "weight": 10, "min_level": 1, "max_level": 2},
                {"species_id": "slime", "weight": 10, "min_level": 2, "max_level": 4},
                {"species_id": "ghost", "weight": 10, "min_level": 2, "max_level": 4, "requires_flag": "open"},
                {"species_id": "kokedama", "weight": 10, "min_level": 2, "max_level": 4, "requires_flag": "open"},
            ]
        }
        results = self.run_probe(
            [
                {"kind": "options", "world": world, "flags": {}},
                {"kind": "options", "world": mixed, "flags": {}},
                {"kind": "options", "world": mixed, "flags": {"open": True}},
                {"kind": "tiles", "world": world, "blocks": blocks, "player": player},
                {"kind": "population", "world": world},
                {"kind": "population", "world": {"width": 8, "height": 8}},
                {"kind": "population", "world": {"width": 60, "height": 60}},
            ]
        )
        self.assertEqual(results[0], [entry["species_id"] for entry in world["spawns"]])
        self.assertEqual(results[1], ["slime"])
        self.assertEqual(results[2], ["slime", "ghost", "kokedama"])
        self.assertEqual(results[3], expected_tiles)
        self.assertNotIn(player, results[3])
        # 森は48x32なので 24、8x8は12、60x60は24に収まります。
        self.assertEqual(results[4], max(12, min(24, (world["width"] * world["height"]) // 60)))
        self.assertEqual(results[5], 12)
        self.assertEqual(results[6], 24)

    # {
    #   責務: [test_draw_spawn_matches_rules: 出現率・種族・レベルの抽選が、Python版の式と同じ結果になることを確認します]
    #   処理: [
    #     1: 正規の森の出現表で、rate=100の時にpopの乱数を使わず種族とレベルが決まることを確かめます
    #     2: rate=50でpopの乱数により出現が分かれること、不正な率では出現しないことを確かめます
    #     3: 候補なし・レベルの範囲が不正では出現しないことを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_draw_spawn_matches_rules(self):
        options = load_json("data/maps/fresh_forest/map.json")["spawns"]
        weights = [float(entry.get("weight", 1)) for entry in options]
        largest = max(weights)
        relative = [value / largest for value in weights]
        expected = []
        for pick in (0.0, 0.4, 0.7, 0.999):
            target = pick * sum(relative)
            cumulative = 0.0
            chosen = options[-1]
            for entry, weight in zip(options, relative):
                cumulative += weight
                if cumulative > target:
                    chosen = entry
                    break
            expected.append(chosen)
        results = self.run_probe(
            [
                {"kind": "draw", "options": options, "rate": 100, "rolls": {"pop": 0.99, "pick": 0.0, "level": 0.0}},
                {"kind": "draw", "options": options, "rate": 100, "rolls": {"pop": 0.99, "pick": 0.4, "level": 0.999}},
                {"kind": "draw", "options": options, "rate": 100, "rolls": {"pop": 0.99, "pick": 0.7, "level": 0.5}},
                {"kind": "draw", "options": options, "rate": 100, "rolls": {"pop": 0.99, "pick": 0.999, "level": 0.0}},
                {"kind": "draw", "options": options, "rate": 50, "rolls": {"pop": 0.49, "pick": 0.0, "level": 0.0}},
                {"kind": "draw", "options": options, "rate": 50, "rolls": {"pop": 0.5, "pick": 0.0, "level": 0.0}},
                {"kind": "draw", "options": options, "rate": True, "rolls": {}},
                {"kind": "draw", "options": options, "rate": 0, "rolls": {}},
                {"kind": "draw", "options": options, "rate": 101, "rolls": {}},
                {"kind": "draw", "options": options, "rate": "50", "rolls": {}},
                {"kind": "draw", "options": [], "rate": 100, "rolls": {}},
                {
                    "kind": "draw",
                    "options": [{"species_id": "slime", "weight": 1, "min_level": 9, "max_level": 3}],
                    "rate": 100,
                    "rolls": {"pick": 0.0, "level": 0.0},
                },
            ]
        )
        # rate=100では、popの乱数が何であっても出現します。
        self.assertEqual(results[0]["spawn"]["species_id"], expected[0]["species_id"])
        self.assertEqual(results[0]["spawn"]["rolled_level"], expected[0]["min_level"])
        self.assertEqual(results[1]["spawn"]["species_id"], expected[1]["species_id"])
        self.assertEqual(results[1]["spawn"]["rolled_level"], expected[1]["max_level"])
        self.assertEqual(results[2]["spawn"]["species_id"], expected[2]["species_id"])
        self.assertEqual(results[3]["spawn"]["species_id"], expected[3]["species_id"])
        # rate=50は、popの乱数が0.5未満の時だけ出現します。
        self.assertIsNotNone(results[4]["spawn"])
        self.assertIsNone(results[5]["spawn"])
        for index in range(6, 12):
            self.assertIsNone(results[index]["spawn"], index)

    # {
    #   責務: [test_field_ai_weights_and_choice: フィールドAIの重み検査と、最初に使える表・既定値での抽選を確認します]
    #   処理: [
    #     1: 重み表の検査が、真偽値・負数・未知キー・全部0・空を拒否し、相対重みを返すことを確かめます
    #     2: 候補の表を先頭から使い、どれも使えない時は既定の重みになることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_field_ai_weights_and_choice(self):
        results = self.run_probe(
            [
                {"kind": "ai_weights", "source": {"random": 2, "chase": 1}},
                {"kind": "ai_weights", "source": {"random": True}},
                {"kind": "ai_weights", "source": {"random": -1}},
                {"kind": "ai_weights", "source": {"random": 1, "unknown": 1}},
                {"kind": "ai_weights", "source": {"random": 0, "chase": 0, "idle": 0}},
                {"kind": "ai_weights", "source": {}},
                {"kind": "ai", "sources": [{"chase": 1}, {"random": 1}], "roll": 0.5},
                {"kind": "ai", "sources": [{}, {"bogus": 1}, {"idle": 1}], "roll": 0.0},
                {"kind": "ai", "sources": [], "roll": 0.0},
                {"kind": "ai", "sources": [], "roll": 0.8},
                {"kind": "ai", "sources": [], "roll": 0.96},
            ]
        )
        self.assertEqual(results[0], [1.0, 0.5, 0.0])
        for index in range(1, 6):
            self.assertIsNone(results[index], index)
        self.assertEqual(results[6], "chase")
        self.assertEqual(results[7], "idle")
        # 既定は random 70 / chase 25 / idle 5 です。
        self.assertEqual(results[8], "random")
        self.assertEqual(results[9], "chase")
        self.assertEqual(results[10], "idle")

    # {
    #   責務: [test_place_builds_monsters_with_python_rules: 配置がPython版のresetと同じ順・同じ値で隠れ敵を作ることを確認します]
    #   処理: [
    #     1: 出現率50の小さな地図と14マス・枠ごとの乱数値を用意し、probeで配置します
    #     2: 数の上限12のうち、出現した11体だけが、候補の順・種族・レベル・フィールドAI・次の移動時刻どおりであることを確かめます
    #     3: 出現候補が無い地図では空になることを確かめます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_place_builds_monsters_with_python_rules(self):
        world = {
            "width": 16,
            "height": 16,
            "pop_rate": 50,
            "spawns": [
                {"species_id": "slime", "weight": 10, "min_level": 2, "max_level": 4},
                {"species_id": "ghost", "weight": 10, "min_level": 3, "max_level": 5, "field_ai_weights": {"chase": 1}},
            ],
            "field_ai_weights": {"random": 1},
        }
        tiles = [[index, 0] for index in range(14)]
        slot_rolls = [{"pop": 0.4, "pick": 0.0, "level": 0.0}, {"pop": 0.6}] + [
            {"pop": 0.1, "pick": 0.0, "level": 0.0} for _ in range(12)
        ]
        slot_rolls[2] = {"pop": 0.1, "pick": 0.9, "level": 0.9}
        results = self.run_probe(
            [
                {
                    "kind": "place",
                    "world": world,
                    "flags": {},
                    "tiles": tiles,
                    "now": 1000,
                    "interval": 950,
                    "slot_rolls": slot_rolls,
                    "ai_rolls": [0.5 for _ in tiles],
                    "species_ai_weights": {"slime": {"idle": 1}},
                },
                {
                    "kind": "place",
                    "world": {"width": 16, "height": 16, "spawns": [{"species_id": "ball_slime"}]},
                    "flags": {},
                    "tiles": tiles,
                    "slot_rolls": slot_rolls,
                    "ai_rolls": [0.5 for _ in tiles],
                },
            ]
        )
        placed = results[0]
        # 候補14マスのうち上限は12、そのうち2枠目が出現しないので11体です。
        self.assertEqual(len(placed), 11)
        self.assertEqual([monster["x"] for monster in placed], [0, 2] + list(range(3, 12)))
        self.assertNotIn(12, [monster["x"] for monster in placed])
        first = placed[0]
        self.assertEqual(first["spawn"]["species_id"], "slime")
        self.assertEqual(first["spawn"]["rolled_level"], 2)
        # 出現項目の表が無いスライムは地図の表（random）、表を持つゴーストは出現項目の表（chase）です。
        self.assertEqual(first["ai"], "random")
        ghost = placed[1]
        self.assertEqual(ghost["spawn"]["species_id"], "ghost")
        self.assertEqual(ghost["spawn"]["rolled_level"], 5)
        self.assertEqual(ghost["ai"], "chase")
        for monster in placed:
            self.assertEqual(monster["direction"], "front")
            self.assertEqual(monster["next_move_tick"], 1000 + 950)
        self.assertEqual(results[1], [])


if __name__ == "__main__":
    unittest.main()
