"""実行中のPythonにある固定pip・certifiと、二つの実CAファイルを読取専用で照合します。"""

# {
#   責務: [check_toolchain: 開発・CIの固定版と公式CA内容を照合し、チェーン検証とは区別したJSONを標準出力へ返します]
#   フィールド: [
#     PINNED_VERSIONS: 再現可能な導入に使用するpipとcertifiの固定版
#     PINNED_BUNDLES: 単独certifiとpip同梱certifiの公式wheel内の版とcacert.pemのSHA256
#     CA_ENVIRONMENT_NAMES: 値を出力せず、上書きの有無だけを記録する環境変数名
#   ]
# }
import hashlib
import importlib
import importlib.metadata
import json
import os
from pathlib import Path
import platform
import sys

PINNED_VERSIONS = {"pip": "26.3.1", "certifi": "2026.11.20"}
PINNED_BUNDLES = {
    "certifi": ("2026.11.20", "bb92c6ac31c92f4f553bffd6bf093db02c858c23e111b0b4df9bafa3fdbe00d1"),
    "pip._vendor.certifi": ("2026.10.23", "2ef52ad56b4803e264045c915e55c236cbfa045b84b81efefc218a19eb44bd2b"),
}
CA_ENVIRONMENT_NAMES = (
    "PIP_CERT",
    "REQUESTS_CA_BUNDLE",
    "CURL_CA_BUNDLE",
    "SSL_CERT_FILE",
    "SSL_CERT_DIR",
    "PIP_TRUSTED_HOST",
)


# {
#   責務: [inspect_bundle: 指定certifiモジュールの実CAファイルを読み、版・場所・内容ハッシュを返します]
#   処理: [1: モジュールが返すCAファイルの実体パスを解決し、読み取った内容のSHA256を計算します]
#   引数: [module_name: 単独certifiまたはpip同梱certifiの完全モジュール名]
#   戻り値: [result: モジュール版・実CAパス・SHA256の辞書]
# }
def inspect_bundle(module_name: str) -> dict[str, str]:
    # metadataだけの更新で古いCAファイルが残る状態を見逃さないよう、実ファイルを読みます。
    module = importlib.import_module(module_name)
    bundle_path = Path(module.where()).resolve(strict=True)
    return {
        "version": module.__version__,
        "path": str(bundle_path),
        "sha256": hashlib.sha256(bundle_path.read_bytes()).hexdigest(),
    }


# {
#   責務: [inspect_toolchain: 実行中のPythonの固定版と公式CA内容を検査し、未検証の信頼境界も明示します]
#   処理: [
#     1: 実行環境とCA上書き変数名を、秘密になり得る環境変数の値を出さず記録します
#     2: インストール済みpip・certifiの版と、単独・pip同梱CAの実内容を照合します
#     3: 不足・不一致を蓄積し、OS信頼と対象チェーンを未検証のまま報告します
#   ]
#   引数: []
#   戻り値: [result: 検査範囲・実行環境・パッケージ・CA・失敗理由を含む辞書]
# }
def inspect_toolchain() -> dict:
    # 上書き変数には認証値が混ざる場合もあるため、存在する名前だけを記録します。
    report = {
        "scope": "pinned_toolchain_and_bundle_inventory_only",
        "python": platform.python_version(),
        "executable": sys.executable,
        "isolated_mode": bool(sys.flags.isolated),
        "ca_environment_overrides_set": [name for name in CA_ENVIRONMENT_NAMES if name in os.environ],
        "packages": {},
        "bundles": {},
        "problems": [],
        "system_trust_verification": "not_performed",
        "certificate_chain_verification": "not_performed",
        "pip_configuration_audit": "not_performed",
        "module_code_integrity_verification": "not_performed",
    }
    # 版の固定は導入の再現性だけを保証し、ネットワーク接続の安全性の判定には使いません。
    for name, expected_version in PINNED_VERSIONS.items():
        try:
            actual_version = importlib.metadata.version(name)
        except importlib.metadata.PackageNotFoundError:
            actual_version = None
        report["packages"][name] = actual_version
        if actual_version != expected_version:
            report["problems"].append(f"{name}: required {expected_version}; found {actual_version}")
    # 単独certifiとpip同梱certifiは別ファイルなので、それぞれの版と内容を確認します。
    for module_name, (expected_version, expected_hash) in PINNED_BUNDLES.items():
        try:
            bundle = inspect_bundle(module_name)
        except (ImportError, OSError, AttributeError, TypeError, ValueError, RuntimeError) as error:
            # 例外の本文にはパス等が含まれ得るため、原因の種類だけを開示します。
            report["problems"].append(f"{module_name}: cannot inspect CA bundle ({type(error).__name__})")
            continue
        report["bundles"][module_name] = bundle
        if bundle["version"] != expected_version or bundle["sha256"] != expected_hash:
            report["problems"].append(f"{module_name}: version or CA content differs from pinned official wheel")
    report["toolchain_check_passed"] = not report["problems"]
    return report


# {
#   責務: [main: 固定ツールとCAの照合結果をJSON表示し、不足や不一致を終了値1で通知します]
#   処理: [1: 読取専用の検査を実行し、OS・チェーン未検証を含む報告と終了値を返します]
#   引数: []
#   戻り値: [status: 固定版・CA内容の一致なら0、不足または不一致なら1]
# }
def main() -> int:
    # ファイル保存や外部接続をせず、呼出側が必要な場合だけ標準出力を保存します。
    report = inspect_toolchain()
    print(json.dumps(report, ensure_ascii=True, indent=2))
    return 0 if report["toolchain_check_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
