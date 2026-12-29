# {
#   責務: [test_branch_triage: triage_remote_branches.pyの純粋ロジックと出力整形をGit通信なしで検証するユニットテスト群を提供します]
#   フィールド: [
#     SCRIPT_PATH: 検証対象のtriage_remote_branches.pyの絶対パス
#     triage: 動的ロードしたtriage_remote_branchesモジュール
#   ]
# }
from __future__ import annotations

import importlib.util
import json
from pathlib import Path


SCRIPT_PATH = (
    Path(__file__).resolve().parents[1]
    / "tools"
    / "branch-triage"
    / "script"
    / "triage_remote_branches.py"
)


# {
#   責務: [load_triage_module: tools配下のtriage_remote_branches.pyをモジュールとして読み込みます]
#   処理: [1: importlib.utilでスクリプトからModuleSpecを生成し、実行してモジュールオブジェクトを返します]
#   引数: []
#   戻り値: [result: 読み込み済みのtriage_remote_branchesモジュール（object）]
# }
def load_triage_module():
    spec = importlib.util.spec_from_file_location("triage_remote_branches", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


triage = load_triage_module()


# {
#   責務: [test_split_remote_name: 基準参照名からリモート名が正しく抽出されることを検証します]
#   処理: [1: スラッシュあり・なしの代表的な基準参照名を比較します]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_split_remote_name() -> None:
    assert triage.split_remote_name("origin/main") == "origin"
    assert triage.split_remote_name("upstream/develop") == "upstream"
    assert triage.split_remote_name("main") == "origin"


# {
#   責務: [test_should_include_branch_filters_reserved_and_prefix: 除外対象ブランチとprefix絞り込みを検証します]
#   処理: [
#     1: origin/HEAD・origin/main・origin単体・空文字が除外されることを確認します
#     2: prefix指定時にリモート名の後ろで前方一致判定されることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_should_include_branch_filters_reserved_and_prefix() -> None:
    assert not triage.should_include_branch("origin/HEAD", "origin/main", "origin")
    assert not triage.should_include_branch("origin/main", "origin/main", "origin")
    assert not triage.should_include_branch("origin", "origin/main", "origin")
    assert not triage.should_include_branch("", "origin/main", "origin")
    assert triage.should_include_branch("origin/claude/task-a", "origin/main", "origin")
    assert triage.should_include_branch("origin/claude/task-a", "origin/main", "origin", "claude/")
    assert not triage.should_include_branch("origin/codex/task-b", "origin/main", "origin", "claude/")


# {
#   責務: [test_parse_branch_listing_deduplicates_and_filters: 参照一覧出力からの重複排除とフィルタを検証します]
#   処理: [1: 除外対象と重複行を含む参照一覧を解析し、期待順のリストを確認します]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_parse_branch_listing_deduplicates_and_filters() -> None:
    raw = "\n".join(
        [
            "origin/HEAD",
            "origin/main",
            "origin/claude/feat-1",
            "origin/codex/feat-2",
            "origin/claude/feat-1",
            "origin/claude/feat-3",
        ]
    )
    assert triage.parse_branch_listing(raw, "origin/main", "origin") == [
        "origin/claude/feat-1",
        "origin/codex/feat-2",
        "origin/claude/feat-3",
    ]
    assert triage.parse_branch_listing(raw, "origin/main", "origin", "claude/") == [
        "origin/claude/feat-1",
        "origin/claude/feat-3",
    ]


# {
#   責務: [test_parse_ahead_behind: left-rightカウント出力の解析を検証します]
#   処理: [1: タブ区切り・空白区切り・異常値入力の結果を確認します]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_parse_ahead_behind() -> None:
    # leftがbehind、rightがaheadの順であることを検証します。
    assert triage.parse_ahead_behind("4\t2") == (2, 4)
    assert triage.parse_ahead_behind("0 7") == (7, 0)
    assert triage.parse_ahead_behind("") == (0, 0)
    assert triage.parse_ahead_behind("invalid") == (0, 0)


# {
#   責務: [test_parse_commit_meta: ISO日時と件名の解析および件名内タブ保持を検証します]
#   処理: [1: 通常出力・件名にタブを含む出力・空出力を比較します]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_parse_commit_meta() -> None:
    date, subject = triage.parse_commit_meta("2026-12-28T10:20:30+09:00\tfeat: 戦闘UIを改善")
    assert date == "2026-12-28T10:20:30+09:00"
    assert subject == "feat: 戦闘UIを改善"

    date2, subject2 = triage.parse_commit_meta("2026-12-28T10:20:30+09:00\tA\tB")
    assert date2 == "2026-12-28T10:20:30+09:00"
    assert subject2 == "A\tB"

    assert triage.parse_commit_meta("") == ("", "")


# {
#   責務: [test_parse_changed_files_limits_samples: 変更ファイル総数と見本上限を検証します]
#   処理: [1: 7件のファイル一覧から総数7と先頭5件が返ることを確認します]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_parse_changed_files_limits_samples() -> None:
    raw = "\n".join([f"src/file_{i}.py" for i in range(7)] + [""])
    count, samples = triage.parse_changed_files(raw)
    assert count == 7
    assert samples == [f"src/file_{i}.py" for i in range(5)]
    assert triage.parse_changed_files("") == (0, [])


# {
#   責務: [test_classify_branches_separates_merged_and_unmerged: マージ済み・未マージ分類と詳細コールバック連携を検証します]
#   処理: [
#     1: ダミーの詳細ローダーを注入してclassify_branchesを実行します
#     2: mergedとunmergedの振り分け結果とprefix適用を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_classify_branches_separates_merged_and_unmerged() -> None:
    all_branches = [
        "origin/HEAD",
        "origin/main",
        "origin/claude/merged-one",
        "origin/claude/open-one",
        "origin/codex/open-two",
    ]
    merged_set = {"origin/claude/merged-one"}

    # {
    #   責務: [fake_detail: テスト用の未マージブランチ詳細辞書を返します]
    #   処理: [1: ブランチ名を反映した固定形式の詳細辞書を構築します]
    #   引数: [branch: 詳細を作成するブランチ名（str）]
    #   戻り値: [result: テスト用詳細辞書（dict[str, object]）]
    # }
    def fake_detail(branch: str) -> dict[str, object]:
        return {
            "branch": branch,
            "ahead": 3,
            "behind": 1,
            "commit_date": "2026-12-28T09:00:00+09:00",
            "subject": f"work on {branch}",
            "files_count": 2,
            "sample_files": ["a.py", "b.py"],
        }

    report = triage.classify_branches(
        all_branches=all_branches,
        merged_set=merged_set,
        base="origin/main",
        remote="origin",
        prefix="claude/",
        detail_loader=fake_detail,
    )
    assert report["merged"] == ["origin/claude/merged-one"]
    assert len(report["unmerged"]) == 1
    assert report["unmerged"][0]["branch"] == "origin/claude/open-one"
    assert report["unmerged"][0]["ahead"] == 3


# {
#   責務: [test_format_markdown_and_unmerged_only: Markdown出力とunmerged_only切り替えを検証します]
#   処理: [
#     1: 通常出力にMergedとUnmergedの両セクションが含まれることを確認します
#     2: unmerged_only=TrueでMergedセクションが省略されることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_format_markdown_and_unmerged_only() -> None:
    report = {
        "base": "origin/main",
        "remote": "origin",
        "prefix": "claude/",
        "merged": ["origin/claude/old-branch"],
        "unmerged": [
            {
                "branch": "origin/claude/new-branch",
                "ahead": 2,
                "behind": 5,
                "commit_date": "2026-12-28T12:00:00+09:00",
                "subject": "新機能を追加",
                "files_count": 6,
                "sample_files": ["a.py", "b.py", "c.py", "d.py", "e.py"],
            }
        ],
    }

    full_md = triage.format_markdown(report, unmerged_only=False)
    assert "## Merged (1)" in full_md
    assert "`origin/claude/old-branch`" in full_md
    assert "## Unmerged (1)" in full_md
    assert "`origin/claude/new-branch` | +2/-5" in full_md
    assert "新機能を追加" in full_md
    assert " ..." in full_md

    only_md = triage.format_markdown(report, unmerged_only=True)
    assert "## Merged" not in only_md
    assert "## Unmerged (1)" in only_md


# {
#   責務: [test_format_json_and_unmerged_only: JSON出力とunmerged_only切り替えを検証します]
#   処理: [
#     1: 通常出力のJSONにmergedとunmergedが含まれることを確認します
#     2: unmerged_only=Trueでmergedキーが除去され日本語が保持されることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_format_json_and_unmerged_only() -> None:
    report = {
        "base": "origin/main",
        "remote": "origin",
        "prefix": "",
        "merged": ["origin/gemini/done"],
        "unmerged": [
            {
                "branch": "origin/gemini/wip",
                "ahead": 1,
                "behind": 0,
                "commit_date": "2026-12-29T00:00:00+09:00",
                "subject": "作業中の変更",
                "files_count": 1,
                "sample_files": ["tools/branch-triage/script/triage_remote_branches.py"],
            }
        ],
    }

    full_raw = triage.format_json(report, unmerged_only=False)
    assert "作業中の変更" in full_raw
    full_data = json.loads(full_raw)
    assert full_data["merged"] == ["origin/gemini/done"]
    assert len(full_data["unmerged"]) == 1

    only_raw = triage.format_json(report, unmerged_only=True)
    only_data = json.loads(only_raw)
    assert "merged" not in only_data
    assert len(only_data["unmerged"]) == 1
