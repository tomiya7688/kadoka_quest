# {
#   責務: [test_context_router_cli: CODEMAP タスクコンテキストルーターのパース・スコアリング・フォールバック・CLI出力を検証する]
#   フィールド: []
# }
from __future__ import annotations

import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
ROUTER_SCRIPT = ROOT / "tools" / "context-router" / "script" / "route_context.py"
CODEMAP_PATH = ROOT / "docs" / "CODEMAP.md"
EXPECTED_CANDIDATE_KEYS = {
    "section",
    "task_type",
    "implementation",
    "tests",
    "spec",
    "boundary",
    "score",
}


# {
#   責務: [load_router_module: route_context.py をファイルパスから動的に読み込む]
#   処理: [1: importlib.util でモジュール仕様を作成し、実行して返す]
#   引数: []
#   戻り値: [module: 読み込み済みの route_context モジュール（Any）]
# }
def load_router_module():
    spec = importlib.util.spec_from_file_location("route_context_tool", ROUTER_SCRIPT)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load module: {ROUTER_SCRIPT}")
    module = importlib.util.module_from_spec(spec)
    # dataclass デコレータの型解決に sys.modules 登録が必要なため先に登録する。
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


# {
#   責務: [ContextRouterCliTests: 代表クエリ・フォールバック・曖昧判定・決定的出力・CLI動作を検証する]
#   フィールド: [
#     router: テスト対象モジュール（Any）
#     codemap_text: テスト開始時に読み込んだ docs/CODEMAP.md 全文（str）
#   ]
# }
class ContextRouterCliTests(unittest.TestCase):
    # {
    #   責務: [setUp: 各テストで共通利用するルーターモジュールと CODEMAP 本文を準備する]
    #   処理: [1: ルーターモジュールと docs/CODEMAP.md の UTF-8 テキストを読み込む]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        self.router = load_router_module()
        self.codemap_text = CODEMAP_PATH.read_text(encoding="utf-8")

    # {
    #   責務: [test_representative_queries_return_compact_relevant_candidates: battle/field/UI/build/context/GDScript の代表クエリを検証する]
    #   処理: [
    #     1: 各代表クエリを既定件数で実行し、候補件数と許可7キー制約を確認する
    #     2: 各領域の代表的な実装・タスク種別が上位候補に含まれ、具体クエリで不要な fallback が出ないことを確認する
    #   ]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_representative_queries_return_compact_relevant_candidates(self) -> None:
        expectations = (
            ("battle", "core/battle.py", False),
            ("field", "field_engine.py", False),
            ("UI", "UI / input", False),
            ("build", "build_core", False),
            ("context", "remote-context", False),
            ("GDScript", "gdscript", True),
        )
        for query, expected_fragment, expects_fallback in expectations:
            with self.subTest(query=query):
                result = self.router.route_codemap(self.codemap_text, query)
                candidates = result["candidates"]
                self.assertGreaterEqual(len(candidates), 1)
                self.assertLessEqual(len(candidates), 5)
                for candidate in candidates:
                    self.assertEqual(EXPECTED_CANDIDATE_KEYS, set(candidate.keys()))
                    self.assertGreater(candidate["score"], 0)

                joined = "\n".join(json.dumps(item, ensure_ascii=False) for item in candidates).lower()
                self.assertIn(expected_fragment.lower(), joined)
                if expects_fallback:
                    self.assertEqual("docs/context/ROUTES.md", result["fallback"])
                    self.assertTrue(result["hint"])
                else:
                    self.assertIsNone(result["fallback"])

    # {
    #   責務: [test_issue_title_query_routes_to_context_and_workflow_rows: Issue タイトル由来の短いクエリから該当行を返すことを確認する]
    #   処理: [1: Issue #329 のタイトルをクエリとして渡し、コンテキスト/作業選択系の行が上位に返ることを検証する]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_issue_title_query_routes_to_context_and_workflow_rows(self) -> None:
        query = "[Context] CODEMAP の該当行だけを返す task context router を追加する"
        result = self.router.route_codemap(self.codemap_text, query, limit=3)
        self.assertEqual(3, len(result["candidates"]))
        self.assertIsNone(result["fallback"])
        combined_tests = " ".join(item["tests"] for item in result["candidates"])
        self.assertIn("test_context_router.py", combined_tests)

    # {
    #   責務: [test_no_match_and_empty_query_return_explicit_fallback: 該当なしと空クエリが明示的な fallback とヒントを返すことを確認する]
    #   処理: [1: 存在しない語と空白のみのクエリを渡し、候補空と ROUTES.md 案内を検証する]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_no_match_and_empty_query_return_explicit_fallback(self) -> None:
        for query in ("nonexistent_xyz_qwerty_999", "   "):
            with self.subTest(query=query):
                result = self.router.route_codemap(self.codemap_text, query)
                self.assertEqual([], result["candidates"])
                self.assertEqual("low", result["confidence"])
                self.assertEqual("docs/context/ROUTES.md", result["fallback"])
                self.assertTrue(result["hint"])

    # {
    #   責務: [test_ambiguous_many_ties_and_low_confidence_return_fallback: 同点多数や低信頼一致で fallback とヒントを返すことを確認する]
    #   処理: [
    #     1: 同点候補が limit を超える合成 CODEMAP で曖昧判定が働くことを確認する
    #     2: 境界列の単語のみに弱く一致する場合に低信頼 fallback が返ることを確認する
    #     3: 実 CODEMAP の広範語「未接続」でも fallback が返ることを確認する
    #   ]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_ambiguous_many_ties_and_low_confidence_return_fallback(self) -> None:
        tied_markdown = "\n".join(
            [
                "# CODEMAP",
                "| タスク種別 | 主実装 | 関連テスト | 仕様書・データ | 境界 |",
                "| --- | --- | --- | --- | --- |",
                "| 共通処理A | `alpha_a.py` | `test_a.py` | `spec_a.md` | 境界A |",
                "| 共通処理B | `alpha_b.py` | `test_b.py` | `spec_b.md` | 境界B |",
                "| 共通処理C | `alpha_c.py` | `test_c.py` | `spec_c.md` | 境界C |",
                "| 共通処理D | `alpha_d.py` | `test_d.py` | `spec_d.md` | 境界D |",
            ]
        )
        tied_result = self.router.route_codemap(tied_markdown, "共通処理", limit=2)
        self.assertEqual(2, len(tied_result["candidates"]))
        self.assertEqual("low", tied_result["confidence"])
        self.assertEqual("docs/context/ROUTES.md", tied_result["fallback"])
        self.assertIn("同点", tied_result["hint"])

        weak_markdown = "\n".join(
            [
                "# CODEMAP",
                "| タスク種別 | 主実装 | 関連テスト | 仕様書・データ | 境界 |",
                "| --- | --- | --- | --- | --- |",
                "| 戦闘規則 | `core/battle.py` | `test_core.py` | `docs/spec.md` | 一時メモとして仮置きです |",
            ]
        )
        weak_result = self.router.route_codemap(weak_markdown, "仮置き")
        self.assertEqual(1, len(weak_result["candidates"]))
        self.assertEqual("low", weak_result["confidence"])
        self.assertEqual("docs/context/ROUTES.md", weak_result["fallback"])

        broad_real = self.router.route_codemap(self.codemap_text, "未接続", limit=5)
        self.assertEqual(5, len(broad_real["candidates"]))
        self.assertEqual("docs/context/ROUTES.md", broad_real["fallback"])

    # {
    #   責務: [test_parses_tables_with_blank_lines_and_updates_without_sync: 空行入りテーブル解析と CODEMAP 更新時の自動反映を検証する]
    #   処理: [
    #     1: 実 CODEMAP の空行を挟む行（追跡経路分散）が正しく検索できることを確認する
    #     2: 一時 CODEMAP へ新しい行を追加すると別インデックス更新なしで即座にヒットすることを確認する
    #   ]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_parses_tables_with_blank_lines_and_updates_without_sync(self) -> None:
        chase_result = self.router.route_codemap(self.codemap_text, "chase_traffic")
        self.assertEqual("追跡経路分散", chase_result["candidates"][0]["task_type"])
        self.assertEqual("敵の表示・逃走・報酬・出現Lv", chase_result["candidates"][0]["section"])

        updated_codemap = (
            self.codemap_text
            + "\n## 新規領域\n\n| タスク種別 | 主実装 | 関連テスト | 仕様書 | 境界 |\n| --- | --- | --- | --- | --- |\n"
            + "| 天候同期 | `core/weather_sync.py` | `test_weather_sync.py` | `docs/weather.md` | 外部通信しません |\n"
        )
        weather_result = self.router.route_codemap(updated_codemap, "weather_sync")
        self.assertEqual("天候同期", weather_result["candidates"][0]["task_type"])
        self.assertEqual("新規領域", weather_result["candidates"][0]["section"])

    # {
    #   責務: [test_cli_deterministic_text_and_json_output: CLI のテキスト出力・JSON 出力・決定的出力・不正 limit エラーを検証する]
    #   処理: [
    #     1: --json 付きおよび既定テキスト出力で CLI を2回実行し、標準出力が完全一致することを確認する
    #     2: --codemap で一時ファイルを受け取り、--limit 0 で終了コード 2 を返すことを確認する
    #   ]
    #   引数: [self: テストケースインスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_cli_deterministic_text_and_json_output(self) -> None:
        json_cmd = [sys.executable, str(ROUTER_SCRIPT), "battle", "--limit", "3", "--json"]
        first_json = subprocess.run(json_cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", check=True)
        second_json = subprocess.run(json_cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", check=True)
        self.assertEqual(first_json.stdout, second_json.stdout)

        payload = json.loads(first_json.stdout)
        self.assertEqual(3, len(payload["candidates"]))
        for candidate in payload["candidates"]:
            self.assertEqual(EXPECTED_CANDIDATE_KEYS, set(candidate.keys()))

        text_cmd = [sys.executable, str(ROUTER_SCRIPT), "nonexistent_fallback_case"]
        text_run = subprocess.run(text_cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", check=True)
        self.assertIn("fallback: docs/context/ROUTES.md", text_run.stdout)
        self.assertIn("hint:", text_run.stdout)

        with tempfile.TemporaryDirectory() as tmpdir:
            custom_codemap = Path(tmpdir) / "CODEMAP.md"
            custom_codemap.write_text(
                "# CODEMAP\n| タスク種別 | 主実装 | 関連テスト | 仕様書 | 境界 |\n| --- | --- | --- | --- | --- |\n"
                "| カスタム機構 | `custom_mod.py` | `test_custom.py` | `docs/custom.md` | テスト用境界 |\n",
                encoding="utf-8",
            )
            custom_run = subprocess.run(
                [sys.executable, str(ROUTER_SCRIPT), "custom_mod", "--codemap", str(custom_codemap), "--json"],
                cwd=ROOT,
                capture_output=True,
                text=True,
                encoding="utf-8",
                check=True,
            )
            custom_payload = json.loads(custom_run.stdout)
            self.assertEqual("カスタム機構", custom_payload["candidates"][0]["task_type"])

        invalid_run = subprocess.run(
            [sys.executable, str(ROUTER_SCRIPT), "battle", "--limit", "0"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=False,
        )
        self.assertEqual(2, invalid_run.returncode)


if __name__ == "__main__":
    unittest.main()
