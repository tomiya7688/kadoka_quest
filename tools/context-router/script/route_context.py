#!/usr/bin/env python3
"""docs/CODEMAP.md の該当行だけを抽出して返すタスクコンテキストルーター。"""

# {
#   責務: [route_context: docs/CODEMAP.md を直接解析し、クエリに一致する最小限のコンテキスト候補行を返すCLIツールを提供する]
#   フィールド: [
#     REPO_ROOT: リポジトリルートの絶対パス（Path）
#     DEFAULT_CODEMAP_PATH: 既定の CODEMAP.md パス（Path）
#     FALLBACK_ROUTE: 低信頼または候補なし時に案内するフォールバック先（str）
#     FIELD_WEIGHTS: 列ごとの一致重みテーブル（dict[str, int]）
#     CANDIDATE_KEYS: 出力候補辞書へ含める許可キー一覧（tuple[str, ...]）
#   ]
# }
from __future__ import annotations

import argparse
from dataclasses import dataclass
import json
from pathlib import Path
import re
import sys
from typing import Any


REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_CODEMAP_PATH = REPO_ROOT / "docs" / "CODEMAP.md"
FALLBACK_ROUTE = "docs/context/ROUTES.md"
CANDIDATE_KEYS = (
    "section",
    "task_type",
    "implementation",
    "tests",
    "spec",
    "boundary",
    "score",
)
FIELD_WEIGHTS = {
    "task_type": 5,
    "implementation": 4,
    "tests": 3,
    "spec": 2,
    "section": 2,
    "boundary": 1,
}

# 日本語と英数字が混在する行を分割するため、文字種ごとにトークンを抽出する。
ASCII_TOKEN_RE = re.compile(r"[A-Za-z0-9]+")
KANJI_TOKEN_RE = re.compile(r"[\u4e00-\u9fff々]+")
KATAKANA_TOKEN_RE = re.compile(r"[\u30a0-\u30ffー]+")
HIRAGANA_TOKEN_RE = re.compile(r"[\u3040-\u309fー]{2,}")
HEADING_RE = re.compile(r"^#{1,6}\s+(.+)$")
SEPARATOR_CELL_RE = re.compile(r"^:?-{3,}:?$")
PIPE_SPLIT_RE = re.compile(r"(?<!\\)\|")
SEGMENT_SPLIT_RE = re.compile(r"[\s,/、{}()\[\]「」・:]+")
HIRAGANA_STOPWORDS = frozenset(
    {
        "から",
        "まで",
        "だけ",
        "ため",
        "こと",
        "もの",
        "する",
        "した",
        "して",
        "される",
        "できる",
        "ない",
        "ある",
        "いる",
        "なる",
        "です",
        "ます",
        "より",
        "など",
        "また",
        "および",
        "または",
        "のみ",
    }
)


# {
#   責務: [CodemapEntry: CODEMAP.md の1データ行を表す不変レコードを保持する]
#   フィールド: [
#     row_index: 決定的な同点順位付けに使う元文書内の行番号（int）
#     section: 行が属する直近の見出し名（str）
#     task_type: タスク種別列の文字列（str）
#     implementation: 主実装列の文字列（str）
#     tests: 関連テスト列の文字列（str）
#     spec: 仕様書・データ列の文字列（str）
#     boundary: 境界列の文字列（str）
#   ]
# }
@dataclass(frozen=True)
class CodemapEntry:
    row_index: int
    section: str
    task_type: str
    implementation: str
    tests: str
    spec: str
    boundary: str

    # {
    #   責務: [to_candidate_dict: 許可された7キーだけを含む出力用辞書へ変換する]
    #   処理: [1: スコアを受け取り、既定キー順で候補辞書を組み立てて返す]
    #   引数: [
    #     self: 変換対象の CodemapEntry
    #     score: クエリ一致スコア（int）
    #   ]
    #   戻り値: [result: 出力専用キーに限定した辞書（dict[str, Any]）]
    # }
    def to_candidate_dict(self, score: int) -> dict[str, Any]:
        return {
            "section": self.section,
            "task_type": self.task_type,
            "implementation": self.implementation,
            "tests": self.tests,
            "spec": self.spec,
            "boundary": self.boundary,
            "score": score,
        }


# {
#   責務: [split_table_cells: Markdown テーブル行から各セルの文字列を抽出する]
#   処理: [
#     1: 行頭と行末の外枠パイプを取り除く
#     2: エスケープされていないパイプで分割し、セル前後を整形して返す
#   ]
#   引数: [line: パイプ区切りの1行文字列（str）]
#   戻り値: [result: セル文字列の一覧（list[str]）]
# }
def split_table_cells(line: str) -> list[str]:
    stripped = line.strip()
    if stripped.startswith("|"):
        stripped = stripped[1:]
    if stripped.endswith("|") and not stripped.endswith("\\|"):
        stripped = stripped[:-1]
    return [cell.replace("\\|", "|").strip() for cell in PIPE_SPLIT_RE.split(stripped)]


# {
#   責務: [is_separator_row: 分割済みセルが Markdown テーブルの区切り行かどうか判定する]
#   処理: [1: 列数が5以上かつ全セルがハイフン区切り形式に一致するか調べる]
#   引数: [cells: split_table_cells の結果（list[str]）]
#   戻り値: [result: 区切り行なら True、それ以外は False（bool）]
# }
def is_separator_row(cells: list[str]) -> bool:
    return len(cells) >= 5 and all(SEPARATOR_CELL_RE.match(cell) for cell in cells)


# {
#   責務: [parse_codemap: CODEMAP.md 本文から全テーブル行を純粋にパースする]
#   処理: [
#     1: 見出し行で現在の section を更新し、テーブル状態を初期化する
#     2: タスク種別ヘッダと区切り行を検出した後に続く5列以上のデータ行を収集する
#     3: 同じ節内の空行は許容しつつ、非テーブル行でテーブル状態を終了する
#   ]
#   引数: [markdown_text: CODEMAP.md の全文文字列（str）]
#   戻り値: [result: パース済み CodemapEntry の一覧（list[CodemapEntry]）]
# }
def parse_codemap(markdown_text: str) -> list[CodemapEntry]:
    entries: list[CodemapEntry] = []
    current_section = ""
    pending_header = False
    table_active = False

    for line_index, raw_line in enumerate(markdown_text.splitlines()):
        stripped = raw_line.strip()
        heading_match = HEADING_RE.match(stripped)
        if heading_match:
            current_section = heading_match.group(1).strip()
            pending_header = False
            table_active = False
            continue

        if stripped.startswith("|"):
            cells = split_table_cells(stripped)
            if is_separator_row(cells):
                if pending_header:
                    table_active = True
                    pending_header = False
                continue
            if len(cells) >= 5 and cells[0] == "タスク種別":
                pending_header = True
                table_active = False
                continue
            if table_active and len(cells) >= 5:
                entries.append(
                    CodemapEntry(
                        row_index=line_index,
                        section=current_section,
                        task_type=cells[0],
                        implementation=cells[1],
                        tests=cells[2],
                        spec=cells[3],
                        boundary=cells[4],
                    )
                )
            continue

        # CODEMAP.md は一部の表で行間に空行を含むため、空行以外でのみ表状態を閉じる。
        if stripped:
            pending_header = False
            table_active = False

    return entries


# {
#   責務: [tokenize_query: 検索クエリや Issue タイトルから重複なしの正規化トークン列を作る]
#   処理: [
#     1: 英数字・漢字・カタカナのトークンを抽出する
#     2: 上記が空の場合のみ、ストップワードを除いたひらがな語を補助抽出する
#     3: 出現順を保って重複除去した (種別, トークン) の一覧を返す
#   ]
#   引数: [query: 検索クエリ文字列（str）]
#   戻り値: [result: ("ascii" または "jp", 正規化トークン) の一覧（list[tuple[str, str]]）]
# }
def tokenize_query(query: str) -> list[tuple[str, str]]:
    ascii_tokens = [("ascii", token.lower()) for token in ASCII_TOKEN_RE.findall(query)]
    jp_tokens = [("jp", token) for token in KANJI_TOKEN_RE.findall(query) + KATAKANA_TOKEN_RE.findall(query)]
    combined = ascii_tokens + jp_tokens

    # 「にげる」「ぼうぎょ」のようなひらがな単独クエリだけ拾い、Issue文中の助詞ノイズを防ぐ。
    if not combined:
        combined = [("jp", token) for token in HIRAGANA_TOKEN_RE.findall(query) if token not in HIRAGANA_STOPWORDS]

    seen: set[tuple[str, str]] = set()
    unique_tokens: list[tuple[str, str]] = []
    for item in combined:
        if item not in seen:
            seen.add(item)
            unique_tokens.append(item)
    return unique_tokens


# {
#   責務: [tokenize_field: CODEMAP セル文字列から照合用のトークンとファイル語幹集合を抽出する]
#   処理: [
#     1: 英数字トークン列・集合と漢字/カタカナ集合を抽出する
#     2: パスや列挙記号で区切ったセグメントと拡張子抜き語幹を収集する
#   ]
#   引数: [value: セルの文字列（str）]
#   戻り値: [result: (英数字リスト, 英数字集合, 日本語集合, 語幹集合) のタプル（tuple[list[str], set[str], set[str], set[str]]）]
# }
def tokenize_field(value: str) -> tuple[list[str], set[str], set[str], set[str]]:
    ascii_list = [token.lower() for token in ASCII_TOKEN_RE.findall(value)]
    ascii_set = set(ascii_list)
    jp_set = set(KANJI_TOKEN_RE.findall(value) + KATAKANA_TOKEN_RE.findall(value))
    stems: set[str] = set()
    for segment in SEGMENT_SPLIT_RE.split(value.lower()):
        if not segment:
            continue
        stems.add(segment)
        if "." in segment:
            stems.add(segment.rsplit(".", 1)[0])
    return ascii_list, ascii_set, jp_set, stems


# {
#   責務: [score_entry: 1件の CodemapEntry とクエリトークン群の一致スコアを計算する]
#   処理: [
#     1: 各クエリトークンを重み付き6列と照合し、完全一致・語幹一致・接頭一致を加点する
#     2: クエリの複数語を網羅する行を優先するため、一致トークン数に応じた網羅ボーナスを加える
#   ]
#   引数: [
#     entry: 評価対象の CodemapEntry
#     query_tokens: tokenize_query が返したトークン一覧（list[tuple[str, str]]）
#   ]
#   戻り値: [result: (総合スコア, 一致トークン数, 最大単列スコア) のタプル（tuple[int, int, int]）]
# }
def score_entry(entry: CodemapEntry, query_tokens: list[tuple[str, str]]) -> tuple[int, int, int]:
    fields = {
        "task_type": entry.task_type,
        "implementation": entry.implementation,
        "tests": entry.tests,
        "spec": entry.spec,
        "section": entry.section,
        "boundary": entry.boundary,
    }
    raw_score = 0
    matched_tokens = 0
    best_field_score = 0

    for kind, token in query_tokens:
        token_matched = False
        for field_name, field_value in fields.items():
            weight = FIELD_WEIGHTS[field_name]
            ascii_list, ascii_set, jp_set, stems = tokenize_field(field_value)
            field_points = 0

            if kind == "ascii":
                if token in ascii_set:
                    field_points += weight * 2
                    if token in stems and field_name in ("implementation", "tests", "task_type"):
                        field_points += 3
                    if field_name in ("implementation", "tests"):
                        # 同一列内の複数ファイル名一致を上限付きで優遇し、代表行を先頭へ押し上げる。
                        extra_hits = min(ascii_list.count(token) - 1, 3)
                        if extra_hits > 0:
                            field_points += extra_hits
                elif len(token) >= 4 and any(candidate.startswith(token) for candidate in ascii_set):
                    # 2〜3文字の短い英字（ui など）は他単語の部分文字列誤爆を防ぐため接頭一致させない。
                    field_points += weight
            else:
                if token in jp_set:
                    field_points += weight * 2
                elif len(token) >= 2 and token in field_value:
                    field_points += weight

            if field_points > 0:
                token_matched = True
                raw_score += field_points
                if field_points > best_field_score:
                    best_field_score = field_points

        if token_matched:
            matched_tokens += 1

    if raw_score == 0:
        return 0, 0, 0
    total_score = raw_score + matched_tokens * 20
    return total_score, matched_tokens, best_field_score


# {
#   責務: [evaluate_confidence: スコア付き候補一覧から信頼度とフォールバック案内を決定する]
#   処理: [
#     1: 候補なし・境界列のみなどの低信頼一致なら fallback と案内ヒントを返す
#     2: 上位同点多数または打ち切り境界での同点溢れなら曖昧と判定して fallback を返す
#     3: 十分な分離と一致強度があれば high または medium を返す
#   ]
#   引数: [
#     ranked: (CodemapEntry, 総合スコア, 一致トークン数, 最大単列スコア) の降順リスト（list[tuple[CodemapEntry, int, int, int]]）
#     limit: 返却上限件数（int）
#   ]
#   戻り値: [result: (信頼度, fallback パスまたは None, ヒントまたは None)（tuple[str, str | None, str | None]）]
# }
def evaluate_confidence(
    ranked: list[tuple[CodemapEntry, int, int, int]],
    limit: int,
) -> tuple[str, str | None, str | None]:
    if not ranked:
        return (
            "low",
            FALLBACK_ROUTE,
            "該当する CODEMAP 行が見つかりませんでした。検索語を変えるか docs/context/ROUTES.md を確認してください。",
        )

    top_score = ranked[0][1]
    top_field_score = ranked[0][3]
    if top_field_score <= 4:
        return (
            "low",
            FALLBACK_ROUTE,
            "一致の信頼度が低いため、検索語を具体化するか docs/context/ROUTES.md を確認してください。",
        )

    top_ties = sum(1 for item in ranked if item[1] == top_score)
    if top_ties > limit:
        return (
            "low",
            FALLBACK_ROUTE,
            (
                f"最上位スコア（{top_score}）の同点候補が {top_ties} 件あり曖昧です。"
                "キーワードを追加して絞り込むか docs/context/ROUTES.md を確認してください。"
            ),
        )

    if len(ranked) > limit:
        cutoff_score = ranked[limit - 1][1]
        spilled_ties = sum(1 for item in ranked[limit:] if item[1] == cutoff_score)
        if spilled_ties >= limit and (top_score - cutoff_score) <= 2:
            return (
                "low",
                FALLBACK_ROUTE,
                (
                    f"同点または近接スコアの候補が多数（全 {len(ranked)} 件）あり曖昧です。"
                    "キーワードを追加して絞り込むか docs/context/ROUTES.md を確認してください。"
                ),
            )

    confidence = "high" if top_score >= 30 else "medium"
    return confidence, None, None


# {
#   責務: [route_codemap: CODEMAP 本文とクエリから決定的でコンパクトなルーティング結果を生成する]
#   処理: [
#     1: limit の正値チェックとクエリのトークン化を行う
#     2: 全行をスコアリングし、スコア降順・一致語数降順・元行番号昇順で決定的に並べる
#     3: 信頼度評価と上位 limit 件の候補辞書化を行って結果辞書を返す
#   ]
#   引数: [
#     markdown_text: CODEMAP.md の全文文字列（str）
#     query: 検索クエリ文字列（str）
#     limit: 最大返却件数。既定は5（int）
#   ]
#   戻り値: [result: ルーティング結果辞書（dict[str, Any]）]
# }
def route_codemap(markdown_text: str, query: str, limit: int = 5) -> dict[str, Any]:
    if limit < 1:
        raise ValueError("limit must be >= 1")

    query_tokens = tokenize_query(query)
    if not query_tokens:
        return {
            "query": query,
            "limit": limit,
            "confidence": "low",
            "fallback": FALLBACK_ROUTE,
            "hint": "有効な検索語がありません。キーワードを指定するか docs/context/ROUTES.md を確認してください。",
            "candidates": [],
        }

    entries = parse_codemap(markdown_text)
    scored: list[tuple[CodemapEntry, int, int, int]] = []
    for entry in entries:
        total_score, matched_tokens, best_field_score = score_entry(entry, query_tokens)
        if total_score > 0:
            scored.append((entry, total_score, matched_tokens, best_field_score))

    # 同点時は元の CODEMAP 出現順で固定し、実行ごとの揺れをなくす。
    scored.sort(key=lambda item: (-item[1], -item[2], item[0].row_index))
    confidence, fallback, hint = evaluate_confidence(scored, limit)
    candidates = [entry.to_candidate_dict(score) for entry, score, _, _ in scored[:limit]]

    return {
        "query": query,
        "limit": limit,
        "confidence": confidence,
        "fallback": fallback,
        "hint": hint,
        "candidates": candidates,
    }


# {
#   責務: [format_text: ルーティング結果を軽量で読みやすいテキスト形式へ整形する]
#   処理: [
#     1: クエリ・信頼度・必要に応じて fallback/hint・候補件数を出力行へ並べる
#     2: 各候補の許可7項目だけを簡潔な1ブロックとして追記する
#   ]
#   引数: [result: route_codemap が返した辞書（dict[str, Any]）]
#   戻り値: [text: 整形済みテキスト（str）]
# }
def format_text(result: dict[str, Any]) -> str:
    lines = [
        f"query: {result['query']}",
        f"confidence: {result['confidence']}",
    ]
    if result.get("fallback"):
        lines.append(f"fallback: {result['fallback']}")
    if result.get("hint"):
        lines.append(f"hint: {result['hint']}")

    candidates = result["candidates"]
    lines.append(f"candidates: {len(candidates)}")
    for index, candidate in enumerate(candidates, start=1):
        lines.append(
            f"[{index}] score={candidate['score']} | section={candidate['section']} | task_type={candidate['task_type']}"
        )
        lines.append(f"  implementation: {candidate['implementation']}")
        lines.append(f"  tests: {candidate['tests']}")
        lines.append(f"  spec: {candidate['spec']}")
        lines.append(f"  boundary: {candidate['boundary']}")
    return "\n".join(lines)


# {
#   責務: [format_json: ルーティング結果を決定的な UTF-8 JSON 文字列へ整形する]
#   処理: [1: 日本語をエスケープせずインデント付き JSON へ変換する]
#   引数: [result: route_codemap が返した辞書（dict[str, Any]）]
#   戻り値: [text: 整形済み JSON 文字列（str）]
# }
def format_json(result: dict[str, Any]) -> str:
    return json.dumps(result, ensure_ascii=False, indent=2)


# {
#   責務: [load_codemap_text: 指定パスの CODEMAP Markdown ファイルを UTF-8 で読み込む]
#   処理: [1: 指定ファイルが存在しない場合は明示的な例外を送り、存在する場合は全文を読む]
#   引数: [path: 読み込む CODEMAP.md のパス（Path）]
#   戻り値: [text: ファイル全文文字列（str）]
# }
def load_codemap_text(path: Path) -> str:
    if not path.is_file():
        raise FileNotFoundError(f"CODEMAP not found: {path}")
    return path.read_text(encoding="utf-8")


# {
#   責務: [build_parser: CLI 引数パーサーを構築する]
#   処理: [1: 検索クエリ・--limit・--codemap・--json オプションを定義する]
#   引数: []
#   戻り値: [parser: 構築済み ArgumentParser（argparse.ArgumentParser）]
# }
def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Route a task query to matching rows in docs/CODEMAP.md.")
    parser.add_argument("query", nargs="*", help="Task keyword(s) or short Issue title.")
    parser.add_argument("--limit", type=int, default=5, help="Maximum number of candidate rows to return (default: 5).")
    parser.add_argument(
        "--codemap",
        type=Path,
        default=DEFAULT_CODEMAP_PATH,
        help="Path to CODEMAP markdown file (default: docs/CODEMAP.md).",
    )
    parser.add_argument("--json", action="store_true", help="Output result as JSON.")
    return parser


# {
#   責務: [main: CLI 引数を解釈して CODEMAP ルーティングを実行し、標準出力へ表示する]
#   処理: [
#     1: Windows コンソールでの文字化けを防ぐため標準出力/エラーの UTF-8 設定を試みる
#     2: 引数解析後に CODEMAP を読み込み、route_codemap の結果を整形して出力する
#   ]
#   引数: [argv: CLI 引数一覧。省略時は sys.argv を使う（list[str] | None）]
#   戻り値: [code: 正常終了時は 0、引数不正や読込失敗時は 2（int）]
# }
def main(argv: list[str] | None = None) -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    if hasattr(sys.stderr, "reconfigure"):
        sys.stderr.reconfigure(encoding="utf-8")

    parser = build_parser()
    args = parser.parse_args(argv)
    query_text = " ".join(args.query).strip()

    try:
        markdown_text = load_codemap_text(args.codemap.resolve())
        result = route_codemap(markdown_text, query_text, limit=args.limit)
    except Exception as exc:
        print(f"context-router: {exc}", file=sys.stderr)
        return 2

    output = format_json(result) if args.json else format_text(result)
    print(output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
