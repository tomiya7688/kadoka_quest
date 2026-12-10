"""出血付き八体のラウンド終端適用を実Godotで測り、固定結果と一バッチ3000us上限で検査します。"""

# {
#   責務: [check_gdscript_end_turn_status: 終了時状態ダメージの八体適用を測定し、固定の適用結果と時間上限を照合します]
#   フィールド: []
# }
from __future__ import annotations
import argparse
import base64
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]
PREFIX = "KADOKA_END_TURN_PERF_RESULT="
LIMIT_MICROSECONDS = 3000


# {
#   責務: [valid_result: 実Godotの検証結果と時間を、固定の出血適用結果・正常数・時間上限へ照合します]
#   処理: [
#     1: 八体それぞれが2ダメージ（最大HP100の2%）を受け、HPが98になることを固定値で確認します
#     2: 同じラウンドの二回目が重複適用として拒否されることを確認します
#     3: 正常適用数と中央値の時間（一バッチ、有限かつ3000us以内）を確認します
#   ]
#   引数: [
#     result: 実Godotの観測辞書（dict）
#     request: 呼出側が指定したiterations/samples/warmup（dict）
#   ]
#   戻り値: [passed: 全項目が一致するときだけTrueです（bool）]
# }
def valid_result(result: dict, request: dict) -> bool:
    validation = result.get("validation")
    if not isinstance(validation, dict):
        return False
    expected_entry = {"id": "bleeding", "requested": 2, "dealt": 2}
    first = validation.get("first_results")
    if not isinstance(first, list) or len(first) != 8:
        return False
    for value in first:
        # 真偽値と数値の偽一致を避け、型も含めて照合します。
        if not (
            value.get("ok") is True
            and value.get("applied") is True
            and value.get("alive") is True
            and value.get("hp") == 98
            and value.get("total") == 2
            and value.get("entries") == [expected_entry]
        ):
            return False
    if validation.get("hp_after") != [98] * 8:
        return False
    repeat = validation.get("repeat")
    if not (
        isinstance(repeat, dict) and repeat.get("ok") is False and repeat.get("reason") == "end_turn_status_already_applied"
    ):
        return False
    completed = result.get("completed")
    duration = result.get("microseconds")
    return (
        result.get("input_preserved") is True
        and all(type(result.get(key)) is int and result[key] == request[key] for key in ("iterations", "samples", "warmup"))
        and type(completed) is int
        and completed == 8 * (request["warmup"] + request["iterations"] * request["samples"])
        and type(duration) in (int, float)
        and math.isfinite(duration)
        and 0 <= duration <= LIMIT_MICROSECONDS
    )


# {
#   責務: [main: 反復条件を解析し、実Godotで終了時状態ダメージの八体適用を測定して結果を照合します]
#   処理: [
#     1: Godot実行先の指定と反復条件を確認します
#     2: 専用要求JSONで実Godotを実行し、診断の出た場合は失敗にします
#     3: 観測結果を固定値と時間上限へ照合し、成否を返します
#   ]
#   引数: []
#   戻り値: [status: 成功0、失敗1、Godot未指定2（int）]
# }
def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--iterations", type=int, default=2_000, help="測定するバッチ数（八体を一バッチとする）")
    parser.add_argument("--samples", type=int, default=7)
    parser.add_argument("--warmup", type=int, default=200)
    args = parser.parse_args()
    if args.iterations < 1 or args.samples < 1 or args.warmup < 0:
        parser.error("iterations and samples must be positive; warmup must be non-negative")
    godot = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
    if not godot:
        print("UNVERIFIED: set KADOKA_GODOT_EXECUTABLE")
        return 2
    request = {"performance": True, "iterations": args.iterations, "samples": args.samples, "warmup": args.warmup}
    with tempfile.TemporaryDirectory(prefix="kadoka-end-turn-performance-") as directory:
        path = Path(directory) / "request.json"
        path.write_text(json.dumps(request), encoding="utf-8")
        process = subprocess.run(
            [
                godot,
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_end_turn_status_performance.gd",
                "--",
                str(path),
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=900,
        )
    # 拒否や解析失敗の速さを性能成功にせず、診断と結果の欠落も失敗へ分けます。
    if process.returncode or "SCRIPT ERROR" in process.stderr or "ERROR:" in process.stderr:
        print(process.stderr + process.stdout)
        return 1
    for line in process.stdout.splitlines():
        if line.startswith(PREFIX):
            result = json.loads(base64.b64decode(line[len(PREFIX) :]))
            passed = valid_result(result, request)
            print(
                f"{'OK' if passed else 'FAIL'} Godot end-turn status apply "
                f"{result.get('microseconds', -1):.2f}us <= {LIMIT_MICROSECONDS}us per eight-actor batch "
                f"[{args.iterations} batches, {args.samples} samples, {args.warmup} warmup; real Session and bleeding]"
            )
            return 0 if passed else 1
    print("FAIL: missing Godot end-turn status result")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
