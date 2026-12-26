# {
#   責務: [generate_sample_data: サンプル生成の実装を読み込み、出力先をリポジトリのdataへ設定します]
#   フィールド: []
# }
from __future__ import annotations

import importlib.util
import sys
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[3]
IMPL_PATH = Path(__file__).with_name("_generate_sample_data_impl.py")


# {
#   責務: [main: 同梱サンプルJSONの生成器へ、正規dataディレクトリとコマンドライン引数を渡して実行します]
#   処理: [1: 実装を読み込み、出力先をリポジトリのdataに設定し、引数を渡して実行します]
#   引数: [
#     argv: コマンドライン引数（list[str] | None）。Noneの時はsys.argv[1:]を使います
#   ]
#   戻り値: [result: 終了コード（int）。0は成功、1は--checkで違いあり、2は引数や指定パスの誤り]
# }
def main(argv: list[str] | None = None) -> int:
    spec = importlib.util.spec_from_file_location("kadoka_sample_data_impl", IMPL_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Cannot load sample-data implementation: {IMPL_PATH}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.DATA = REPO_ROOT / "data"
    return module.main(sys.argv[1:] if argv is None else argv)


if __name__ == "__main__":
    raise SystemExit(main())
