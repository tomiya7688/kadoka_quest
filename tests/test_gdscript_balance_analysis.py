"""GDScript版バランス分析の純粋契約をPython版と照合し、headless入口の再現性・出力形式・非破壊を実Godotで確かめます。"""

# {
#   責務: [test_gdscript_balance_analysis: balance_analyzer.pyの式とGodot側の契約の一致、同seedの再現、必須キー、順位順、データ非書換を検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from types import SimpleNamespace
import unittest

from kadoka_quest.devtools.balance_analyzer import BalanceAnalyzer

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
CONTRACT_PREFIX = "KADOKA_BALANCE_CONTRACT_RESULT="
ECONOMY_PREFIX = "KADOKA_BALANCE_ECONOMY_RESULT="
STAT_KEYS = ("attack", "defense", "speed", "magic", "hp", "mp")
REPORT_KEYS = {
    "schema_version",
    "kind",
    "seed",
    "levels",
    "battles_per_pair",
    "max_rounds",
    "learning_enabled",
    "level_100_anchor",
    "matchups",
    "rankings",
    "recommendations",
}


# {
#   責務: [_godot: 指定のGodotスクリプトを--path gdscriptでheadless実行し、結果を返します]
#   処理: [1: スクリプトと-- の後ろの引数でGodotを起動し、標準出力・標準エラー・終了コードを返します。content_rootがあれば環境変数で基準を変えます]
#   引数: [
#     script: res://から始まるスクリプトのパス（str）
#     arguments: -- の後ろへ渡す引数（list[str]）
#     content_root: data/を含む基準ディレクトリ。Noneなら正規の基準（Path | None）
#   ]
#   戻り値: [result: 終了した子プロセスの結果（subprocess.CompletedProcess）]
# }
def _godot(script: str, arguments: list[str], content_root: Path | None = None) -> subprocess.CompletedProcess:
    # content_rootを渡すと、正規dataではなくその下のdataを読む入口として実行します（壊れたdataの検査用）。
    environment = None if content_root is None else {**os.environ, "KADOKA_CONTENT_ROOT": str(content_root)}
    return subprocess.run(
        [GODOT, "--headless", "--path", str(ROOT / "gdscript"), "--script", script, "--", *arguments],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=600,
        env=environment,
    )


# {
#   責務: [_tree_digest: dataフォルダ全体の内容ハッシュを求め、分析がデータを書き換えないことの確認に使います]
#   処理: [1: dataの全ファイルをパス順に読み、相対パスと内容を一つのSHA-256へ入れます]
#   引数: []
#   戻り値: [result: 16進のダイジェスト（str）]
# }
def _tree_digest() -> str:
    digest = hashlib.sha256()
    for path in sorted((ROOT / "data").rglob("*")):
        if path.is_file():
            digest.update(path.relative_to(ROOT).as_posix().encode("utf-8"))
            digest.update(path.read_bytes())
    return digest.hexdigest()


# {
#   責務: [GdscriptBalanceAnalysisTest: バランス分析のGodot版を検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real Godot balance analysis check")
class GdscriptBalanceAnalysisTest(unittest.TestCase):
    """Python版と同じ式・出力形式・拒否条件を、実Godotの結果で確かめます。"""

    # {
    #   責務: [test_contract_matches_python: 丸め・信頼度・耐性・順位・提案がPython版と一致することを確かめます]
    #   処理: [1: 表形式の入力をPython版の静的関数と擬似リポジトリへ通し、Godotの契約の結果と比較します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_contract_matches_python(self) -> None:
        rounds = [[2.5, 0], [4.5, 0], [3.5, 0], [0.6, 0], [12.345, 2], [0.30000000000000004, 4], [0.28125, 4]]
        confidence = [[evidence, deviation] for evidence in (5, 10, 20, 40, 70) for deviation in (0.15, 0.2, 0.3, 0.5)]
        definitions = {
            "a": {"resistances": {"fire": "weak", "ice": "strong"}},
            "b": {"resistances": {"fire": "immune", "ice": "absorb", "thunder": "strong"}},
            "c": {"resistances": {}},
            "d": {"resistances": {"fire": "weak", "ice": "weak", "thunder": "weak"}},
        }
        anchor = {
            "a": dict(zip(STAT_KEYS, (100, 80, 60, 40, 500, 50))),
            "b": dict(zip(STAT_KEYS, (60, 100, 90, 70, 450, 80))),
            "c": dict(zip(STAT_KEYS, (90, 90, 40, 90, 700, 20))),
            "d": dict(zip(STAT_KEYS, (30, 30, 30, 30, 300, 30))),
        }
        scores = {
            "a": {"wins": 38, "losses": 2, "draws": 0, "matches": 40},
            "b": {"wins": 20, "losses": 20, "draws": 0, "matches": 40},
            "c": {"wins": 9, "losses": 1, "draws": 0, "matches": 10},
            "d": {"wins": 1, "losses": 9, "draws": 0, "matches": 10},
        }
        candidates = [[delta, direction, "high"] for delta in (-2.0, -1.0, 0.0, 1.0, 2.5) for direction in (-1, 1)]
        settings = [[[1], 1, 1], [[], 1, 1], [[0], 1, 1], [[101], 1, 1], [[100], 0, 1], [[100], 1, 0], [[1, 100], 20, 80]]
        request = {
            "rounds": rounds,
            "confidence": confidence,
            "resistance": list(definitions.values()),
            "candidate": candidates,
            "settings": settings,
            "scores": scores,
            "definitions": definitions,
            "anchor_stats": anchor,
        }
        with tempfile.TemporaryDirectory(prefix="kadoka-balance-contract-") as directory:
            path = Path(directory) / "request.json"
            path.write_text(json.dumps(request), encoding="utf-8")
            process = _godot("res://tests/run_balance_contract_probe.gd", [str(path)])
        self.assertEqual(process.returncode, 0, process.stderr + process.stdout)
        self.assertNotIn("SCRIPT ERROR", process.stderr)
        line = next(item for item in process.stdout.splitlines() if item.startswith(CONTRACT_PREFIX))
        observed = json.loads(base64.b64decode(line[len(CONTRACT_PREFIX) :]))
        self.assertEqual(observed["rounds"], [round(value, digits) for value, digits in rounds])
        self.assertEqual(observed["confidence"], [BalanceAnalyzer._confidence(e, d) for e, d in confidence])
        self.assertEqual(observed["resistance"], [BalanceAnalyzer._resistance_score(item) for item in definitions.values()])
        self.assertEqual(observed["candidate"], [BalanceAnalyzer._resistance_candidate(*item) for item in candidates])
        self.assertEqual(observed["settings"], [True, False, False, False, False, False, True])
        repository = SimpleNamespace(
            list_species_ids=lambda: sorted(definitions),
            get_species=lambda species_id: SimpleNamespace(definition=definitions[species_id]),
            stats_at=lambda species_id, level: anchor[species_id],
        )
        analyzer = BalanceAnalyzer(repository)
        rows = analyzer._rankings(sorted(scores), scores)
        self.assertEqual(observed["rankings"], rows)
        self.assertEqual(observed["recommendations"], analyzer._recommendations(rows))
        self.assertGreaterEqual(len(rows), 4)

    # {
    #   責務: [test_entry_is_reproducible_and_non_destructive: 同seedの再現、必須キー、順位順、データ非書換を確かめます]
    #   処理: [
    #     1: 同じ引数で2回実行し、出力JSONのバイト列が一致することを確かめます
    #     2: 必須キー・学習無効・順位の並び・提案が自動適用されないこと（データのハッシュ不変）を確かめます
    #     3: seedを変えると履歴が変わること、不正な設定が終了コード2で拒否されることを確かめます
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_entry_is_reproducible_and_non_destructive(self) -> None:
        before = _tree_digest()
        with tempfile.TemporaryDirectory(prefix="kadoka-balance-run-") as directory:
            first, second, other = (Path(directory) / name for name in ("a.json", "b.json", "c.json"))
            base = ["--levels=1,100", "--battles=4", "--max-rounds=60", "--species=slime,hero,maru"]
            runs = [
                _godot("res://tests/run_balance_analysis.gd", [*base, "--seed=7", f"--output={first}"]),
                _godot("res://tests/run_balance_analysis.gd", [*base, "--seed=7", f"--output={second}"]),
                _godot("res://tests/run_balance_analysis.gd", [*base, "--seed=8", f"--output={other}"]),
            ]
            for process in runs:
                self.assertEqual(process.returncode, 0, process.stderr + process.stdout)
                self.assertNotIn("SCRIPT ERROR", process.stderr)
            self.assertEqual(first.read_bytes(), second.read_bytes())
            report = json.loads(first.read_text(encoding="utf-8"))
            self.assertNotEqual(first.read_bytes(), other.read_bytes())
            rejected = _godot("res://tests/run_balance_analysis.gd", ["--levels=0", f"--output={first}"])
            self.assertEqual(rejected.returncode, 2)
            unknown = _godot("res://tests/run_balance_analysis.gd", ["--species=slime,nope"])
            self.assertEqual(unknown.returncode, 2)
            single = _godot("res://tests/run_balance_analysis.gd", ["--species=slime"])
            self.assertEqual(single.returncode, 2)
        self.assertTrue(REPORT_KEYS <= set(report))
        self.assertEqual(report["schema_version"], 1)
        self.assertEqual(report["kind"], "balance_analysis")
        self.assertIs(report["learning_enabled"], False)
        self.assertIs(report["level_100_anchor"], True)
        self.assertEqual(report["levels"], [1, 100])
        self.assertEqual(len(report["matchups"]), 2 * 3)
        for matchup in report["matchups"]:
            self.assertEqual(matchup["left_wins"] + matchup["right_wins"] + matchup["draws"], 4)
            self.assertEqual(len(matchup["history"]), 4)
        rows = report["rankings"]
        keys = [(-row["win_rate"], -row["wins"], row["species_id"]) for row in rows]
        self.assertEqual(keys, sorted(keys))
        self.assertEqual([row["rank"] for row in rows], list(range(1, len(rows) + 1)))
        self.assertEqual(_tree_digest(), before)

    # {
    #   責務: [test_output_rejects_canonical_data_and_write_failure: --outputが正規data配下なら拒否しデータを変えないこと、書込めない出力先は非0で終わること、通常の出力先は成功することを確認します]
    #   処理: [
    #     1: data配下（区切り・大小文字違いを含む）を--outputに指定し、終了コード2とdata不変を確かめる
    #     2: 開けない出力先（既存ディレクトリ）で終了コード3になることを確かめる
    #     3: 通常の出力先では終了コード0でJSONが書かれることを確かめる
    #   ]
    #   引数: [self: テストケース（TestCase）]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_output_rejects_canonical_data_and_write_failure(self) -> None:
        before = _tree_digest()
        common = ["--levels=1", "--battles=1", "--max-rounds=5", "--species=slime,hero"]
        species_file = ROOT / "data" / "species" / "slime" / "species.json"
        original = species_file.read_bytes()
        targets = [
            str(species_file),
            str(species_file).replace("\\", "/").replace("/data/", "/DATA/"),
            str(ROOT / "data" / "new_report.json"),
        ]
        for target in targets:
            process = _godot("res://tests/run_balance_analysis.gd", [*common, f"--output={target}"])
            self.assertEqual(process.returncode, 2, target + process.stderr + process.stdout)
            self.assertIn("canonical data", process.stderr)
        self.assertEqual(species_file.read_bytes(), original)
        self.assertFalse((ROOT / "data" / "new_report.json").exists())
        with tempfile.TemporaryDirectory(prefix="kadoka-balance-output-") as directory:
            blocked = _godot("res://tests/run_balance_analysis.gd", [*common, f"--output={directory}"])
            self.assertEqual(blocked.returncode, 3, blocked.stderr + blocked.stdout)
            self.assertIn("cannot write", blocked.stderr)
            normal = Path(directory) / "report.json"
            ok = _godot("res://tests/run_balance_analysis.gd", [*common, f"--output={normal}"])
            self.assertEqual(ok.returncode, 0, ok.stderr + ok.stdout)
            self.assertTrue(json.loads(normal.read_text(encoding="utf-8"))["kind"] == "balance_analysis")
        self.assertEqual(_tree_digest(), before)

    # {
    #   責務: [test_levels_are_deduplicated_and_sorted: --levelsの重複と順不同をPython版のsorted(set)に合わせて正規化することを確認します]
    #   処理: [
    #     1: --levels=25,1,25 と --levels=1,25 を同じ設定で実行する
    #     2: levelsが[1, 25]で、対戦数が同じであることを確かめる
    #   ]
    #   引数: [
    #     self: テストケース（TestCase）
    #   ]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_levels_are_deduplicated_and_sorted(self) -> None:
        with tempfile.TemporaryDirectory(prefix="kadoka-balance-levels-") as directory:
            messy, clean = (Path(directory) / name for name in ("messy.json", "clean.json"))
            common = ["--battles=1", "--max-rounds=5", "--species=slime,hero"]
            runs = [
                _godot("res://tests/run_balance_analysis.gd", ["--levels=25,1,25", *common, f"--output={messy}"]),
                _godot("res://tests/run_balance_analysis.gd", ["--levels=1,25", *common, f"--output={clean}"]),
            ]
            for process in runs:
                self.assertEqual(process.returncode, 0, process.stderr + process.stdout)
            messy_report = json.loads(messy.read_text(encoding="utf-8"))
            clean_report = json.loads(clean.read_text(encoding="utf-8"))
        self.assertEqual(messy_report["levels"], [1, 25])
        self.assertEqual(len(messy_report["matchups"]), len(clean_report["matchups"]))

    # {
    #   責務: [_economy_probe: 収支の要求JSONをbalance_economy.gdのprobeへ渡し、結果のJSONを返します]
    #   処理: [1: 要求を一時ファイルへ書き、probeを実行して、Base64の結果を復号します]
    #   引数: [
    #     self: テストケース（TestCase）
    #     request: probeへ渡す要求（dict）
    #   ]
    #   戻り値: [result: probeの結果のJSON（dict）。probeが失敗すればアサーションで止まります]
    # }
    def _economy_probe(self, request: dict) -> dict:
        with tempfile.TemporaryDirectory(prefix="kadoka-balance-economy-") as directory:
            path = Path(directory) / "request.json"
            path.write_text(json.dumps(request), encoding="utf-8")
            process = _godot("res://tests/run_balance_economy_probe.gd", [str(path)])
        self.assertEqual(process.returncode, 0, process.stderr + process.stdout)
        self.assertNotIn("SCRIPT ERROR", process.stderr)
        line = next(item for item in process.stdout.splitlines() if item.startswith(ECONOMY_PREFIX))
        return json.loads(base64.b64decode(line[len(ECONOMY_PREFIX) :]))

    # {
    #   責務: [test_economy_hand_calculation: 買値の最安・売値の最高、回復の最安の果物と費用、好物の率、同額の道具ID昇順、勝ちなしのnull、減り0の費用0を手計算の値で確かめます]
    #   処理: [
    #     1: 手計算できる小さな店・果物・ドロップ表と勝敗の集計をprobeへ渡す
    #     2: 買値・売値・回復の最安・収支の行が手計算の値と一致することを確かめる
    #   ]
    #   引数: [self: テストケース（TestCase）]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_economy_hand_calculation(self) -> None:
        shops = {
            "schema_version": 1,
            "shops": {
                "a": {
                    "name": "A",
                    "items": [
                        {"item_id": "apple", "buy": 8, "sell": 4},
                        {"item_id": "pear", "buy": 6, "sell": 5},
                        {"item_id": "kago", "buy": 30, "sell": 15},
                    ],
                },
                "b": {
                    "name": "B",
                    "items": [
                        {"item_id": "apple", "buy": 7, "sell": 6},
                        {"item_id": "orange", "buy": 5, "sell": 3},
                        {"item_id": "orange_bundle", "sell": 12},
                    ],
                },
            },
        }
        fruits = {
            "schema_version": 1,
            "items": {
                "apple": {"name": "りんご", "heal_rate": 0.2, "favorites": {"slime": 0.25}},
                "pear": {"name": "なし", "heal_rate": 0.2, "favorites": {}},
                "orange": {"name": "みかん", "heal_rate": 0.2, "favorites": {"hero": 0.5}},
                "orange_bundle": {"name": "まとめ", "heal_rate": 0.2, "favorites": {}},
            },
        }
        drops = {
            "tables": {"slime": [{"item_id": "apple", "chance": 0.5}, {"item_id": "pear", "chance": 0.2}], "hero": []},
            "gold": {"slime": 4, "hero": 10},
        }
        observed = self._economy_probe(
            {
                "shops": shops,
                "fruits": fruits,
                "drops": drops,
                "levels": [1],
                "species": ["slime", "hero"],
                "outcomes": [[1, "slime", "hero", 0.4], [1, "slime", "hero", 0.6]],
                "cheapest": [
                    ["hero", 0.5, {"apple": 6, "pear": 6}],
                    ["slime", 0.0, {"pear": 6, "apple": 6}],
                    ["hero", 0.5, {"orange": 5, "apple": 5}],
                    ["hero", 0.0, {}],
                ],
            }
        )
        self.assertEqual(observed["prices"]["ok"], True)
        self.assertEqual(observed["prices"]["buy"], {"apple": 7, "pear": 6, "orange": 5, "kago": 30})  # 買値は店の最安です
        self.assertEqual(
            observed["prices"]["sell"], {"apple": 6, "pear": 5, "orange": 3, "kago": 15, "orange_bundle": 12}
        )  # 売値は店の最高です
        self.assertEqual(observed["fruits"]["ok"], True)
        cheapest = observed["cheapest"]
        self.assertEqual(cheapest[0]["item_id"], "apple")  # 同額15なので道具ID昇順のappleです
        self.assertAlmostEqual(cheapest[0]["cost"], 15.0)
        self.assertEqual(cheapest[1]["item_id"], "apple")  # 減り0は費用0で、同額なので先頭のappleです
        self.assertEqual(cheapest[1]["cost"], 0.0)
        self.assertEqual(cheapest[2]["item_id"], "orange")  # 好物の率0.5で費用5.0、apple（費用12.5）より安いです
        self.assertAlmostEqual(cheapest[2]["cost"], 5.0)
        self.assertEqual(cheapest[3], {"item_id": "", "cost": 0.0})  # 買える果物がなければ候補なしです
        rows = observed["rows"]
        self.assertEqual(
            [(row["species_id"], row["enemy_species_id"]) for row in rows], [("hero", "slime"), ("slime", "hero")]
        )
        # 勝ちがない行は、割合・回復・収支をnullにし、敵のお金と期待売値は残します。
        self.assertEqual(rows[0]["wins"], 0)
        self.assertIsNone(rows[0]["average_hp_loss_rate"])
        self.assertIsNone(rows[0]["recovery_item_id"])
        self.assertIsNone(rows[0]["recovery_cost"])
        self.assertIsNone(rows[0]["net_gold"])
        self.assertEqual(rows[0]["gold"], 4)
        self.assertAlmostEqual(rows[0]["expected_drop_value"], 4.0)  # 0.5×売値6＋0.2×売値5
        # 勝ちがある行は、平均0.5の減りを戻す費用の比較で選びます。
        # apple（好物0.25・買値7）は14.0、orange（率0.2・買値5）は12.5、pear（率0.2・買値6）は15.0なので、orangeが最安です。
        self.assertEqual(rows[1]["wins"], 2)
        self.assertAlmostEqual(rows[1]["average_hp_loss_rate"], 0.5)
        self.assertEqual(rows[1]["recovery_item_id"], "orange")
        self.assertAlmostEqual(rows[1]["recovery_cost"], 12.5)
        self.assertEqual(rows[1]["gold"], 10)
        self.assertAlmostEqual(rows[1]["net_gold"], -2.5)  # 10＋0−12.5

    # {
    #   責務: [test_economy_caps_chance_at_one: 確率が1を超える行を1として数え、確率0.5の行は確率どおりに数えることを手計算の値で確かめます]
    #   処理: [
    #     1: 売値4の道具を、確率2.0のslimeと確率0.5のghostの行で持つドロップ表をprobeへ渡す
    #     2: slimeの期待売値が4.0（4×1）、ghostの期待売値が2.0（4×0.5）になることを確かめる
    #   ]
    #   引数: [self: テストケース（TestCase）]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_economy_caps_chance_at_one(self) -> None:
        observed = self._economy_probe(
            {
                "shops": {
                    "schema_version": 1,
                    "shops": {"a": {"name": "A", "items": [{"item_id": "melon", "buy": 6, "sell": 4}]}},
                },
                "fruits": {"schema_version": 1, "items": {"apple": {"name": "りんご", "heal_rate": 0.2, "favorites": {}}}},
                "drops": {
                    "tables": {
                        "slime": [{"item_id": "melon", "chance": 2.0}],
                        "ghost": [{"item_id": "melon", "chance": 0.5}],
                    },
                    "gold": {"slime": 4, "ghost": 8},
                },
                "levels": [1],
                "species": ["ghost", "slime"],
                "outcomes": [],
            }
        )
        rows = {(row["species_id"], row["enemy_species_id"]): row for row in observed["rows"]}
        self.assertAlmostEqual(rows[("ghost", "slime")]["expected_drop_value"], 4.0)  # 確率2.0は1として、売値4×1です
        self.assertAlmostEqual(rows[("slime", "ghost")]["expected_drop_value"], 2.0)  # 確率0.5は、そのまま売値4×0.5です

    # {
    #   責務: [test_economy_rejects_broken_documents: 形が不正な店・果物の文書を、分析の失敗として理由つきで返すことを確かめます]
    #   処理: [
    #     1: 店の行が壊れた文書、店の形式が未対応の文書、果物の一覧が空の文書をprobeへ渡す
    #     2: 買値・果物の検査が失敗し、理由が返ることを確かめる
    #   ]
    #   引数: [self: テストケース（TestCase）]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_economy_rejects_broken_documents(self) -> None:
        broken_shop = {"schema_version": 1, "shops": {"greenwood": "bad"}}
        unsupported = {"schema_version": 2, "shops": {}}
        observed = self._economy_probe({"shops": broken_shop, "fruits": {"schema_version": 1, "items": {}}})
        self.assertEqual(observed["prices"], {"ok": False, "reason": "shop_invalid:greenwood"})
        self.assertEqual(observed["fruits"], {"ok": False, "reason": "fruits_invalid:invalid_items"})
        observed = self._economy_probe({"shops": unsupported})
        self.assertEqual(observed["prices"]["ok"], False)
        self.assertTrue(observed["prices"]["reason"].startswith("shops_invalid:"))

    # {
    #   責務: [test_entry_rejects_broken_market_files: 店・果物・ドロップ表が壊れている時、分析が戦闘の前に終了コード2で拒否され、0円扱いの結果を出さないことを確かめます]
    #   処理: [
    #     1: data/を一時ディレクトリへ複製し、1ファイルずつ壊して入口を実行する
    #     2: 終了コード2と理由（読めない・形が不正）が出ることを確かめる
    #   ]
    #   引数: [self: テストケース（TestCase）]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_entry_rejects_broken_market_files(self) -> None:
        common = ["--levels=1", "--battles=1", "--max-rounds=5", "--species=slime,hero"]
        cases = [
            ("data/items/shops.json", "{ broken", "invalid_json:data/items/shops.json"),
            ("data/items/shops.json", '{"schema_version": 1, "shops": {"greenwood": "bad"}}', "shop_invalid:greenwood"),
            ("data/items/fruits.json", '{"schema_version": 1, "items": {}}', "fruits_invalid:invalid_items"),
            ("data/items/drops.json", "{ broken", "invalid_json:data/items/drops.json"),
        ]
        for relative, content, reason in cases:
            with tempfile.TemporaryDirectory(prefix="kadoka-balance-market-") as directory:
                root = Path(directory)
                shutil.copytree(ROOT / "data", root / "data")
                (root / relative).write_text(content, encoding="utf-8")
                process = _godot(
                    "res://tests/run_balance_analysis.gd", [*common, f"--output={root / 'report.json'}"], content_root=root
                )
                self.assertEqual(process.returncode, 2, relative + process.stderr + process.stdout)
                self.assertIn("balance analysis rejected: " + reason, process.stderr)
                self.assertFalse((root / "report.json").exists())

    # {
    #   責務: [test_entry_economy_rows_match_matchups: 収支の行の順序・件数・勝数が対戦結果と一致し、敵のお金が正規のドロップ表と一致することを確かめます]
    #   処理: [
    #     1: 2レベル・3種族で分析を実行し、出力を読む
    #     2: 行の順序（レベル、自分、敵）と件数、既存キーと収支キーの集合を確かめる
    #     3: 各行の勝数を対戦の勝数と照合し、勝ちがない行のnull、勝ちがある行の範囲と収支の式を確かめる
    #   ]
    #   引数: [self: テストケース（TestCase）]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_entry_economy_rows_match_matchups(self) -> None:
        with tempfile.TemporaryDirectory(prefix="kadoka-balance-economy-rows-") as directory:
            output = Path(directory) / "economy.json"
            process = _godot(
                "res://tests/run_balance_analysis.gd",
                [
                    "--levels=1,100",
                    "--battles=3",
                    "--max-rounds=60",
                    "--species=slime,hero,maru",
                    "--seed=7",
                    f"--output={output}",
                ],
            )
            self.assertEqual(process.returncode, 0, process.stderr + process.stdout)
            report = json.loads(output.read_text(encoding="utf-8"))
        self.assertEqual(set(report), REPORT_KEYS | {"seed", "unsupported_skills", "resolver_rejections", "economy"})
        species = ["hero", "maru", "slime"]
        expected_order = [(level, left, right) for level in (1, 100) for left in species for right in species if left != right]
        rows = report["economy"]
        self.assertEqual([(row["level"], row["species_id"], row["enemy_species_id"]) for row in rows], expected_order)
        wins = {
            (m["level"], m["left_species_id"], m["right_species_id"]): (m["left_wins"], m["right_wins"])
            for m in report["matchups"]
        }
        drops = json.loads((ROOT / "data" / "items" / "drops.json").read_text(encoding="utf-8"))
        for row in rows:
            low, high = sorted((row["species_id"], row["enemy_species_id"]))
            left_wins, right_wins = wins[(row["level"], low, high)]
            self.assertEqual(row["wins"], left_wins if row["species_id"] == low else right_wins)
            self.assertEqual(row["gold"], drops["gold"].get(row["enemy_species_id"], 0))
            if row["wins"] == 0:
                self.assertIsNone(row["average_hp_loss_rate"])
                self.assertIsNone(row["recovery_item_id"])
                self.assertIsNone(row["recovery_cost"])
                self.assertIsNone(row["net_gold"])
                continue
            self.assertGreaterEqual(row["average_hp_loss_rate"], 0.0)
            self.assertLessEqual(row["average_hp_loss_rate"], 1.0)
            self.assertIsNotNone(row["recovery_item_id"])
            self.assertAlmostEqual(row["net_gold"], row["gold"] + row["expected_drop_value"] - row["recovery_cost"], places=2)

    # {
    #   責務: [test_entry_rejects_invalid_drop_table: ドロップ表に不正な部分があると、分析が戦闘の前に終了コード2で拒否され、場所を理由に出すことを確かめます]
    #   処理: [
    #     1: data/を一時ディレクトリへ複製し、drops.jsonを不正な文書へ差し替えて入口を実行する
    #     2: 終了コード2と、不正な場所を列挙した理由が出ること、report.jsonが作られないことを確かめる
    #   ]
    #   引数: [self: テストケース（TestCase）]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_entry_rejects_invalid_drop_table(self) -> None:
        # 分析を小さな条件で実行する共通の引数です。ドロップ表の不正だけが結果を変えるように、条件は固定します。
        common = ["--levels=1", "--battles=1", "--max-rounds=5", "--species=slime,hero"]
        # 不正な場所ごとに、入口が拒否する理由の文字列を並べます。gold・tables・fixedのそれぞれを確かめます。
        cases = [
            ('{"tables": {}, "fixed": [], "gold": []}', "invalid_drops: gold"),
            ('{"tables": {}, "fixed": [], "gold": {"slime": "5"}}', "invalid_drops: gold.slime"),
            ('{"tables": {}, "fixed": [], "gold": {"slime": 1.5}}', "invalid_drops: gold.slime"),
            ('{"tables": {}, "fixed": [], "gold": {"hero": 0}}', "invalid_drops: gold.hero"),
            (
                '{"tables": {"slime": [{"item_id": "apple", "chance": 0.5}, "x"]}, "fixed": [], "gold": {}}',
                "invalid_drops: tables.slime[1]",
            ),
            ('{"tables": {}, "fixed": [{"item_id": "apple", "amount": 1.5}], "gold": {}}', "invalid_drops: fixed[0]"),
        ]
        # 1件ごとに、data/を一時ディレクトリへ複製してdrops.jsonだけを差し替え、本物のファイルを変えません。
        for content, reason in cases:
            with tempfile.TemporaryDirectory(prefix="kadoka-balance-drops-") as directory:
                root = Path(directory)
                shutil.copytree(ROOT / "data", root / "data")
                (root / "data" / "items" / "drops.json").write_text(content, encoding="utf-8")
                # 分析の入口をGodotで実行します。出力先も一時ディレクトリに置きます。
                process = _godot(
                    "res://tests/run_balance_analysis.gd", [*common, f"--output={root / 'report.json'}"], content_root=root
                )
                # 終了コード2と理由の文字列で拒否されたことを確かめ、拒否時に報告書が作られないことを確かめます。
                self.assertEqual(process.returncode, 2, content + process.stderr + process.stdout)
                self.assertIn("balance analysis rejected: " + reason, process.stderr)
                self.assertFalse((root / "report.json").exists())

    # {
    #   責務: [test_economy_cheapest_tie_keeps_lower_id: 浮動小数の誤差だけで費用が違う2つの果物で、道具IDの昇順で先の果物が選ばれることを確かめます]
    #   処理: [
    #     1: 減り1.0-0.7と、回復率0.3・買値12の道具a、回復率0.2・買値8の道具bを probe へ渡す
    #     2: 費用の差が1e-9以下なので、道具IDの昇順で先のaが選ばれることを確かめる
    #   ]
    #   引数: [self: テストケース（TestCase）]
    #   戻り値: [result: なし（None）。不一致はアサーションで失敗します]
    # }
    def test_economy_cheapest_tie_keeps_lower_id(self) -> None:
        # 道具aと道具bの回復率と買値を並べます。どちらの費用も12で、差は浮動小数の誤差だけになるよう組みます。
        fruits = {
            "schema_version": 1,
            "items": {
                "a": {"name": "あ", "heal_rate": 0.3, "favorites": {}},
                "b": {"name": "び", "heal_rate": 0.2, "favorites": {}},
            },
        }
        # 減りを1.0-0.7で渡し、誤差を含む値で費用を求めさせます。
        observed = self._economy_probe({"fruits": fruits, "cheapest": [["slime", 1.0 - 0.7, {"a": 12, "b": 8}]]})
        # 同額とみなされるので、道具IDの昇順で先のaが残ることを確かめます。費用の値は12に近いことも確かめます。
        self.assertEqual(observed["cheapest"][0]["item_id"], "a")
        self.assertAlmostEqual(observed["cheapest"][0]["cost"], 12.0, places=9)


if __name__ == "__main__":
    unittest.main()
