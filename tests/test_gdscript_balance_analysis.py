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
#   処理: [1: スクリプトと-- の後ろの引数でGodotを起動し、標準出力・標準エラー・終了コードを返します]
#   引数: [
#     script: res://から始まるスクリプトのパス（str）
#     arguments: -- の後ろへ渡す引数（list[str]）
#   ]
#   戻り値: [result: 終了した子プロセスの結果（subprocess.CompletedProcess）]
# }
def _godot(script: str, arguments: list[str]) -> subprocess.CompletedProcess:
    return subprocess.run(
        [GODOT, "--headless", "--path", str(ROOT / "gdscript"), "--script", script, "--", *arguments],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=600,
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


if __name__ == "__main__":
    unittest.main()
