# {
#   責務: [triage_remote_branches: リモートブランチを基準参照に対してマージ済み・未マージに自動分類し、要約を表示するCLIツールを提供します]
#   フィールド: [
#     REPO_ROOT: Gitコマンドを実行するリポジトリ直下のパス
#     DEFAULT_BASE: 比較基準となる既定のリモート追跡参照名
#     MAX_SAMPLE_FILES: 未マージブランチごとに保持する変更ファイル見本の最大件数
#   ]
# }
from __future__ import annotations

import argparse
from collections.abc import Callable
import json
from pathlib import Path
from shutil import which
import subprocess
import sys
import os


REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_BASE = "origin/main"
MAX_SAMPLE_FILES = 5


# {
#   責務: [git_executable: Gitコマンド実行に使う実行ファイルパスを環境変数またはPATHから決定します]
#   処理: [1: KADOKA_GIT_EXECUTABLEを優先し、未設定ならPATHからgitを探し、見つからなければ例外を送出します]
#   引数: []
#   戻り値: [result: Git実行ファイルのパスまたはコマンド名（str）]
# }
def git_executable() -> str:
    # 開発環境で明示指定されたGitを優先し、なければPATH上のGitを使用します。
    configured = os.environ.get("KADOKA_GIT_EXECUTABLE", "")
    if configured:
        return configured
    discovered = which("git")
    if discovered:
        return discovered
    raise RuntimeError("Git was not found. Set KADOKA_GIT_EXECUTABLE to git.exe.")


# {
#   責務: [run_git: リポジトリ直下でGitコマンドを実行し、UTF-8デコードされた標準出力を返します]
#   処理: [1: subprocess.runでGitを実行し、checkが真かつ失敗終了した場合はRuntimeErrorを送出します]
#   引数: [
#     args: Gitへ渡すサブコマンドおよび引数の可変長タプル（str）
#     check: 終了コードが0以外のときに例外を送出するか（bool）
#   ]
#   戻り値: [result: 前後の空白を除いた標準出力文字列（str）]
# }
def run_git(*args: str, check: bool = True) -> str:
    # 日本語ブランチ名やコミット件名をWindows環境でも文字化けせず取得するためUTF-8を固定します。
    result = subprocess.run(
        [git_executable(), *args],
        cwd=REPO_ROOT,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if check and result.returncode != 0:
        raise RuntimeError(result.stderr.strip() or f"git command failed: {' '.join(args)}")
    return result.stdout.strip()


# {
#   責務: [split_remote_name: 基準参照名からリモート名部分を抽出します]
#   処理: [1: スラッシュ区切りの先頭要素を返し、含まれなければoriginを既定値として返します]
#   引数: [base: 基準参照名。例はorigin/mainです（str）]
#   戻り値: [result: 抽出されたリモート名（str）]
# }
def split_remote_name(base: str) -> str:
    # origin/main以外の基準参照でも同一リモート配下を正しく判定できるようにします。
    if "/" in base:
        return base.split("/", 1)[0]
    return "origin"


# {
#   責務: [should_include_branch: 指定ブランチが分類対象に含まれるかを判定します]
#   処理: [
#     1: 空文字・基準参照自身・HEAD別名・リモート名単体を除外します
#     2: prefixが指定されている場合はリモート接頭辞を除いたブランチ名の前方一致を検査します
#   ]
#   引数: [
#     branch: 判定対象のリモート追跡ブランチ名（str）
#     base: 比較基準のリモート追跡参照名（str）
#     remote: 対象リモート名（str）
#     prefix: リモート名の後ろで絞り込む接頭辞。省略時は全件対象（str | None）
#   ]
#   戻り値: [result: 対象に含めるならTrue、除外するならFalse（bool）]
# }
def should_include_branch(
    branch: str,
    base: str,
    remote: str,
    prefix: str | None = None,
) -> bool:
    name = branch.strip()
    # HEAD別名や基準ブランチ自身は棚卸し対象ではないため除外します。
    if not name or name in (base, f"{remote}/HEAD", remote):
        return False
    if prefix:
        remote_prefix = f"{remote}/"
        short_name = name[len(remote_prefix):] if name.startswith(remote_prefix) else name
        return short_name.startswith(prefix)
    return True


# {
#   責務: [parse_branch_listing: Gitの参照一覧出力から重複を除いた対象ブランチ名を抽出します]
#   処理: [1: 行ごとに前後空白を除き、対象判定を通過した未登録ブランチだけを順序維持で収集します]
#   引数: [
#     output: for-each-ref等の改行区切り参照一覧出力（str）
#     base: 比較基準のリモート追跡参照名（str）
#     remote: 対象リモート名（str）
#     prefix: リモート名の後ろで絞り込む接頭辞。省略時は全件対象（str | None）
#   ]
#   戻り値: [result: フィルタ済みのブランチ名リスト（list[str]）]
# }
def parse_branch_listing(
    output: str,
    base: str,
    remote: str,
    prefix: str | None = None,
) -> list[str]:
    branches: list[str] = []
    seen: set[str] = set()
    for line in output.splitlines():
        name = line.strip()
        if not should_include_branch(name, base, remote, prefix) or name in seen:
            continue
        seen.add(name)
        branches.append(name)
    return branches


# {
#   責務: [parse_ahead_behind: rev-listのleft-rightカウント出力からaheadとbehindの件数を解析します]
#   処理: [1: 空白区切りで左側をbehind、右側をaheadとして整数へ変換します]
#   引数: [output: git rev-list --left-right --count base...branchの標準出力（str）]
#   戻り値: [result: (ahead, behind)の整数タプル（tuple[int, int]）]
# }
def parse_ahead_behind(output: str) -> tuple[int, int]:
    parts = output.strip().split()
    # 出力が空または不正な形式のときは0件として安全に扱います。
    if len(parts) != 2:
        return (0, 0)
    try:
        behind = int(parts[0])
        ahead = int(parts[1])
    except ValueError:
        return (0, 0)
    return (ahead, behind)


# {
#   責務: [parse_commit_meta: 単一コミットのISO日時と件名をタブ区切り文字列から解析します]
#   処理: [1: 最初のタブで日時と件名へ分割し、空白を整えた組を返します]
#   引数: [output: git log -1 --format=%cI%x09%s の出力（str）]
#   戻り値: [result: (commit_date, subject)の文字列タプル（tuple[str, str]）]
# }
def parse_commit_meta(output: str) -> tuple[str, str]:
    line = output.strip().splitlines()[0] if output.strip() else ""
    if not line:
        return ("", "")
    # 件名内にタブが含まれても欠落しないよう最大1回だけ分割します。
    if "\t" not in line:
        return (line.strip(), "")
    commit_date, subject = line.split("\t", 1)
    return (commit_date.strip(), subject.strip())


# {
#   責務: [parse_changed_files: 変更ファイル一覧出力から総数と先頭の見本ファイル一覧を生成します]
#   処理: [1: 空行を除いたファイル一覧を数え、先頭max_samples件を見本として切り出します]
#   引数: [
#     output: git diff --name-only base...branchの標準出力（str）
#     max_samples: 返す見本ファイル名の最大件数（int）
#   ]
#   戻り値: [result: (files_count, sample_files)のタプル（tuple[int, list[str]]）]
# }
def parse_changed_files(
    output: str,
    max_samples: int = MAX_SAMPLE_FILES,
) -> tuple[int, list[str]]:
    files = [line.strip() for line in output.splitlines() if line.strip()]
    return (len(files), files[: max(0, max_samples)])


# {
#   責務: [classify_branches: ブランチ一覧をマージ済みと未マージへ分類し、必要な詳細情報を付与した要約辞書を構築します]
#   処理: [
#     1: 全ブランチ一覧を基準参照・接頭辞でフィルタします
#     2: マージ済み集合に含まれるものをmerged、含まれないものをunmergedへ振り分けます
#     3: unmergedの各ブランチに対してdetail_loaderで詳細情報を付与します
#   ]
#   引数: [
#     all_branches: リモート追跡ブランチの候補一覧（list[str]）
#     merged_set: 基準参照にマージ済みのブランチ名集合（set[str]）
#     base: 比較基準のリモート追跡参照名（str）
#     remote: 対象リモート名（str）
#     prefix: リモート名の後ろで絞り込む接頭辞（str | None）
#     detail_loader: 未マージブランチ名から詳細辞書を返すコールバック（Callable[[str], dict[str, object]] | None）
#   ]
#   戻り値: [result: base・remote・prefix・merged・unmergedを含む要約辞書（dict[str, object]）]
# }
def classify_branches(
    all_branches: list[str],
    merged_set: set[str],
    base: str,
    remote: str,
    prefix: str | None = None,
    detail_loader: Callable[[str], dict[str, object]] | None = None,
) -> dict[str, object]:
    merged: list[str] = []
    unmerged: list[dict[str, object]] = []
    for branch in all_branches:
        if not should_include_branch(branch, base, remote, prefix):
            continue
        if branch in merged_set:
            merged.append(branch)
            continue
        # テスト時はdetail_loaderを省略・差し替えできるようにし、Git依存を排除します。
        if detail_loader is not None:
            detail = detail_loader(branch)
        else:
            detail = {
                "branch": branch,
                "ahead": 0,
                "behind": 0,
                "commit_date": "",
                "subject": "",
                "files_count": 0,
                "sample_files": [],
            }
        unmerged.append(detail)
    return {
        "base": base,
        "remote": remote,
        "prefix": prefix or "",
        "merged": merged,
        "unmerged": unmerged,
    }


# {
#   責務: [load_branch_detail: Gitコマンドを用いて未マージブランチ1件の差分統計と最新コミット情報を収集します]
#   処理: [
#     1: rev-listでahead/behindを取得します
#     2: logで最新コミットのISO日時と件名を取得します
#     3: diff --name-onlyで変更ファイル総数と見本を取得します
#   ]
#   引数: [
#     base: 比較基準のリモート追跡参照名（str）
#     branch: 詳細収集対象のリモート追跡ブランチ名（str）
#   ]
#   戻り値: [result: branch・ahead・behind・commit_date・subject・files_count・sample_filesを含む辞書（dict[str, object]）]
# }
def load_branch_detail(base: str, branch: str) -> dict[str, object]:
    counts_raw = run_git("rev-list", "--left-right", "--count", f"{base}...{branch}", check=False)
    ahead, behind = parse_ahead_behind(counts_raw)

    meta_raw = run_git("log", "-1", "--format=%cI%x09%s", branch, check=False)
    commit_date, subject = parse_commit_meta(meta_raw)

    files_raw = run_git("diff", "--name-only", f"{base}...{branch}", check=False)
    files_count, sample_files = parse_changed_files(files_raw, MAX_SAMPLE_FILES)

    return {
        "branch": branch,
        "ahead": ahead,
        "behind": behind,
        "commit_date": commit_date,
        "subject": subject,
        "files_count": files_count,
        "sample_files": sample_files,
    }


# {
#   責務: [collect_branch_report: リモート追跡ブランチ一覧をGitから取得し、分類・詳細収集済みのレポート辞書を返します]
#   処理: [
#     1: 基準参照からリモート名を特定し、全リモート追跡ブランチとマージ済みブランチを取得します
#     2: classify_branchesで分類し、未マージブランチのみ詳細情報を収集します
#   ]
#   引数: [
#     base: 比較基準のリモート追跡参照名（str）
#     prefix: リモート名の後ろで絞り込む接頭辞（str | None）
#   ]
#   戻り値: [result: 分類・要約済みのレポート辞書（dict[str, object]）]
# }
def collect_branch_report(
    base: str = DEFAULT_BASE,
    prefix: str | None = None,
) -> dict[str, object]:
    remote = split_remote_name(base)
    all_raw = run_git(
        "for-each-ref",
        "--sort=-committerdate",
        "--format=%(refname:short)",
        f"refs/remotes/{remote}",
    )
    merged_raw = run_git(
        "for-each-ref",
        "--sort=-committerdate",
        f"--merged={base}",
        "--format=%(refname:short)",
        f"refs/remotes/{remote}",
    )
    all_branches = parse_branch_listing(all_raw, base, remote, prefix)
    merged_set = set(parse_branch_listing(merged_raw, base, remote, prefix))
    return classify_branches(
        all_branches=all_branches,
        merged_set=merged_set,
        base=base,
        remote=remote,
        prefix=prefix,
        detail_loader=lambda branch: load_branch_detail(base, branch),
    )


# {
#   責務: [format_json: レポート辞書を人間が読みやすいUTF-8 JSON文字列へ整形します]
#   処理: [1: unmerged_onlyが真ならmergedを除いた辞書を作り、インデント付きJSON文字列へ変換します]
#   引数: [
#     report: classify_branchesが返したレポート辞書（dict[str, object]）
#     unmerged_only: 未マージ情報のみ出力するか（bool）
#   ]
#   戻り値: [result: 整形済みJSON文字列（str）]
# }
def format_json(report: dict[str, object], unmerged_only: bool = False) -> str:
    payload = dict(report)
    if unmerged_only:
        payload.pop("merged", None)
    return json.dumps(payload, ensure_ascii=False, indent=2)


# {
#   責務: [format_markdown: レポート辞書をコンパクトなMarkdown要約テキストへ整形します]
#   処理: [
#     1: 基準参照と対象件数の見出しを出力します
#     2: unmerged_onlyが偽のとき、マージ済み（削除候補）一覧を追加します
#     3: 未マージブランチの詳細（ahead/behind・日時・件名・ファイル数・見本）を箇条書きで追加します
#   ]
#   引数: [
#     report: classify_branchesが返したレポート辞書（dict[str, object]）
#     unmerged_only: 未マージセクションのみ出力するか（bool）
#   ]
#   戻り値: [result: 整形済みMarkdown文字列（str）]
# }
def format_markdown(report: dict[str, object], unmerged_only: bool = False) -> str:
    base = str(report.get("base", DEFAULT_BASE))
    prefix = str(report.get("prefix", ""))
    merged = list(report.get("merged", []))  # type: ignore[arg-type]
    unmerged = list(report.get("unmerged", []))  # type: ignore[arg-type]

    lines: list[str] = [f"# Remote branch triage (base: `{base}`)"]
    if prefix:
        lines.append(f"filter prefix: `{prefix}`")

    if not unmerged_only:
        lines.append("")
        lines.append(f"## Merged ({len(merged)})")
        if merged:
            for branch in merged:
                lines.append(f"- `{branch}`")
        else:
            lines.append("- (none)")

    lines.append("")
    lines.append(f"## Unmerged ({len(unmerged)})")
    if unmerged:
        for item in unmerged:
            branch = item.get("branch", "")
            ahead = item.get("ahead", 0)
            behind = item.get("behind", 0)
            commit_date = item.get("commit_date", "")
            subject = item.get("subject", "")
            files_count = item.get("files_count", 0)
            sample_files = list(item.get("sample_files", []))  # type: ignore[arg-type]
            lines.append(
                f"- `{branch}` | +{ahead}/-{behind} | {commit_date} | {subject} ({files_count} files)"
            )
            if sample_files:
                joined = ", ".join(f"`{path}`" for path in sample_files)
                suffix = " ..." if int(files_count) > len(sample_files) else ""
                lines.append(f"  - files: {joined}{suffix}")
    else:
        lines.append("- (none)")

    return "\n".join(lines)


# {
#   責務: [build_parser: コマンドライン引数を解析するArgumentParserを構築します]
#   処理: [1: --base・--prefix・--unmerged-only・--jsonオプションを定義して返します]
#   引数: []
#   戻り値: [result: 設定済みのArgumentParser（argparse.ArgumentParser）]
# }
def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Classify remote branches into merged and unmerged against a base ref."
    )
    parser.add_argument("--base", default=DEFAULT_BASE, help="Base ref to compare against (default: origin/main).")
    parser.add_argument(
        "--prefix",
        default=None,
        help="Optional branch prefix after '<remote>/' (e.g. 'claude/').",
    )
    parser.add_argument(
        "--unmerged-only",
        action="store_true",
        help="Output only unmerged branches.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Output report in JSON format.",
    )
    return parser


# {
#   責務: [main: CLI引数を解釈してリモートブランチ分類レポートを標準出力へ表示します]
#   処理: [
#     1: Windows環境でも日本語が崩れないよう標準出力をUTF-8に設定します
#     2: 引数を解析し、collect_branch_reportでレポートを生成します
#     3: --json指定時はJSON、未指定時はMarkdownで出力します
#   ]
#   引数: [argv: 解析する引数リスト。Noneの場合はsys.argvを使用します（list[str] | None）]
#   戻り値: [result: 正常終了時は0（int）]
# }
def main(argv: list[str] | None = None) -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    args = build_parser().parse_args(argv)
    report = collect_branch_report(base=args.base, prefix=args.prefix)
    if args.json:
        print(format_json(report, unmerged_only=args.unmerged_only))
    else:
        print(format_markdown(report, unmerged_only=args.unmerged_only))
    return 0


if __name__ == "__main__":
    # Git実行失敗時は標準エラーへ理由を出力して非0終了します。
    try:
        raise SystemExit(main())
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        raise SystemExit(1)
