# {
#   責務: [diagnostics: canonical dataの読込失敗における欠損と破損を区別して記録する診断ログを提供する]
#   フィールド: []
# }
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path


# {
#   責務: [DataDiagnostic: 1件のデータ読込診断情報（欠損・破損・参照不正・IOエラー）を保持する]
#   フィールド: [
#     kind: 診断種別（"missing" | "invalid" | "io_error" | "unknown_reference"）
#     source: 発生元コンポーネント名（str）
#     path: 対象ファイルパス（str）
#     reason: 人間可読な原因説明（str）
#   ]
# }
@dataclass(frozen=True)
class DataDiagnostic:
    kind: str
    source: str
    path: str
    reason: str

    # {
    #   責務: [compact: 診断情報を1行の短い文字列へ整形する]
    #   処理: [1: kind・source・path・reason を連結した文字列を返す]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: 整形済みの診断文字列（str）]
    # }
    def compact(self) -> str:
        return f"[{self.kind}] {self.source} ({self.path}): {self.reason}"


# {
#   責務: [DataDiagnosticLog: データ読込時の診断情報を蓄積・参照するログコンテナ]
#   フィールド: [_entries: 蓄積された診断一覧（list[DataDiagnostic]）]
# }
class DataDiagnosticLog:
    # {
    #   責務: [__init__: 空の診断ログを初期化する]
    #   処理: [1: 内部リスト _entries を作成する]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def __init__(self) -> None:
        self._entries: list[DataDiagnostic] = []

    # {
    #   責務: [record: 新しい診断エントリを追加する]
    #   処理: [
    #     1: path を文字列化した DataDiagnostic を生成する
    #     2: 内部リストへ追記して生成したエントリを返す
    #   ]
    #   引数: [
    #     self: 処理対象インスタンス
    #     kind: 診断種別（str）
    #     source: 発生元コンポーネント名（str）
    #     path: 対象パス（Path | str）
    #     reason: 原因説明（str）
    #   ]
    #   戻り値: [result: 追加した診断エントリ（DataDiagnostic）]
    # }
    def record(self, kind: str, source: str, path: Path | str, reason: str) -> DataDiagnostic:
        entry = DataDiagnostic(kind=kind, source=source, path=str(path), reason=reason)
        self._entries.append(entry)
        return entry

    # {
    #   責務: [entries: 蓄積済みの全診断エントリを不変タプルで返す]
    #   処理: [1: _entries を tuple へ変換して返す]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: 診断エントリ列（tuple[DataDiagnostic, ...]）]
    # }
    @property
    def entries(self) -> tuple[DataDiagnostic, ...]:
        return tuple(self._entries)

    # {
    #   責務: [by_kind: 指定種別の診断エントリだけを抽出する]
    #   処理: [1: kind が一致するエントリをタプルで返す]
    #   引数: [
    #     self: 処理対象インスタンス
    #     kind: 抽出する診断種別（str）
    #   ]
    #   戻り値: [result: 一致した診断エントリ列（tuple[DataDiagnostic, ...]）]
    # }
    def by_kind(self, kind: str) -> tuple[DataDiagnostic, ...]:
        return tuple(entry for entry in self._entries if entry.kind == kind)

    # {
    #   責務: [has_invalid: 欠損以外の破損・IOエラー・参照不正が含まれるか判定する]
    #   処理: [1: kind が missing 以外のエントリの有無を返す]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: 異常診断の有無（bool）]
    # }
    def has_invalid(self) -> bool:
        return any(entry.kind in {"invalid", "io_error", "unknown_reference"} for entry in self._entries)

    # {
    #   責務: [clear: 蓄積済みの診断エントリを消去する]
    #   処理: [1: _entries を空にする]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def clear(self) -> None:
        self._entries.clear()


# {
#   責務: [classify_read_error: ファイル読込例外を診断種別へ分類する]
#   処理: [
#     1: FileNotFoundError を missing と判定する
#     2: ValueError・KeyError・TypeError を invalid と判定する
#     3: その他の OSError を io_error と判定する
#   ]
#   引数: [exc: 発生した例外（BaseException）]
#   戻り値: [result: 診断種別（str）]
# }
def classify_read_error(exc: BaseException) -> str:
    if isinstance(exc, FileNotFoundError):
        return "missing"
    if isinstance(exc, (ValueError, KeyError, TypeError)):
        return "invalid"
    return "io_error"
