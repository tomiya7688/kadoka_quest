"""Check local Markdown links in explicitly selected instruction documents."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

LINK = re.compile(r"(?<!!)\[[^\]\n]+\]\((<[^>\n]+>|[^)\s]+)(?:\s+['\"][^\n]*?['\"])?\)")
FENCE = re.compile(r"^\s{0,3}(`{3,}|~{3,})")
INLINE_CODE = re.compile(r"(`+)(.*?)(\1)")
WINDOWS_PATH = re.compile(r"^[a-zA-Z]:[/\\]")


# {
#   責務: [
#     check_links: 明示指定された指示文書のローカルMarkdownリンクの存在を検査するCLI
#   ]
#   フィールド: [
#   ]
# }


# {
#   責務: [
#     check_document: 1つの文書のローカルリンク先の存在を検査する（リンク先は開かない）
#   ]
#   処理: [
#     1: 文書を読む
#     2: コードブロックとインラインコードを除く
#     3: リンク先を外部・ネットワーク・ドライブ相対などに分類する
#     4: ローカルパスの存在だけを確認する
#   ]
#   引数: [
#     path: Markdownファイル（Path）
#   ]
#   戻り値: [
#     result: 検査結果の辞書（missing・skipped・checked）
#   ]
# }
def check_document(path: Path) -> dict:
    """Check link target existence only; never open the linked files."""
    result = {"document": str(path), "missing": [], "skipped": [], "checked": 0}
    try:
        lines = path.read_text(encoding="utf-8-sig").splitlines()
    except (OSError, UnicodeError) as exc:
        result["error"] = str(exc)
        return result
    fence = None
    for number, line in enumerate(lines, 1):
        match = FENCE.match(line)
        if match:
            token = match.group(1)
            if fence is None:
                fence = token
            elif token[0] == fence[0] and len(token) >= len(fence):
                fence = None
            continue
        if fence:
            continue
        line = INLINE_CODE.sub("", line)
        for match in LINK.finditer(line):
            raw = match.group(1).strip("<>")
            if raw.startswith("#"):
                continue
            decoded = unquote(raw)
            if decoded[:2].replace("/", "\\") == "\\\\":
                result["skipped"].append({"line": number, "target": raw, "reason": "network path"})
                continue
            if re.match(r"^[a-zA-Z]:(?![/\\])", decoded):
                result["skipped"].append({"line": number, "target": raw, "reason": "drive-relative path"})
                continue
            if WINDOWS_PATH.match(raw):
                raw_path = raw.split("#", 1)[0].split("?", 1)[0]
            else:
                try:
                    parsed = urlsplit(raw)
                except ValueError as exc:
                    result["skipped"].append({"line": number, "target": raw, "reason": str(exc)})
                    continue
                if parsed.scheme.lower() == "file":
                    result["skipped"].append(
                        {
                            "line": number,
                            "target": raw,
                            "reason": "unsupported file URI",
                        }
                    )
                    continue
                if parsed.scheme or parsed.netloc:
                    continue
                raw_path = parsed.path
            if not raw_path or any(ch in raw_path for ch in "*{}$"):
                result["skipped"].append({"line": number, "target": raw, "reason": "dynamic or empty path"})
                continue
            target = Path(unquote(raw_path))
            if not target.is_absolute():
                target = path.parent / target
            try:
                target.stat()
                result["checked"] += 1
            except FileNotFoundError:
                result["checked"] += 1
                result["missing"].append({"line": number, "target": raw})
            except (OSError, ValueError) as exc:
                result["skipped"].append({"line": number, "target": raw, "reason": str(exc)})
    return result


# {
#   責務: [
#     main: 指定された文書を検査し、結果をJSONで出力する
#   ]
#   処理: [
#     1: 引数を解析する
#     2: 各文書を検査する
#     3: 結果をJSONで表示する
#     4: 問題があれば終了コード1を返す
#   ]
#   引数: [
#   ]
#   戻り値: [
#     result: 終了コード（0/1）
#   ]
# }
def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("documents", nargs="+", type=Path, help="Explicit Markdown files to inspect")
    args = parser.parse_args()
    results = [check_document(path) for path in args.documents]
    print(json.dumps(results, ensure_ascii=False, indent=2))
    return int(any(item.get("error") or item["missing"] or item["skipped"] for item in results))


if __name__ == "__main__":
    sys.exit(main())
