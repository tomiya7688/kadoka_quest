"""バランス分析のproductionで、まひ・ねむりの番を戦闘画面と同じ規則で休ませることを、実Godotで確認します。"""

# {
#   責務: [test_gdscript_balance_rest: まひ・ねむりの番の休みを、一時的なdataの写しを使う実Godotのprobeへ接続します]
#   フィールド: []
# }
from __future__ import annotations

import shutil
import tempfile
import unittest
from pathlib import Path

import test_gdscript_roster as fixture
from test_gdscript_bootstrap import run_godot

ROOT = fixture.ROOT


# {
#   責務: [BalanceRestTests: 分析の休みの規則が、確率と乱数の使い方を戦闘画面と同じに保つことを確認します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real balance rest probe")
class BalanceRestTests(unittest.TestCase):
    # {
    #   責務: [setUp: data/の一時的な写しを作り、probeの内容フォルダにします]
    #   処理: [1: 一時フォルダへdataだけを複製し、後始末を登録します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-gdscript-balance-rest-")
        self.addCleanup(temporary.cleanup)
        self.content = Path(temporary.name)
        shutil.copytree(ROOT / "data", self.content / "data")

    # {
    #   責務: [test_real_godot_balance_rest: まひの休み・行動・ねむりの休み・状態なしの各場面を実Godotで確かめます]
    #   処理: [1: probeを実行し、失敗一覧が空で終了コード0であることを確認します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_balance_rest(self):
        result = run_godot("res://tests/run_balance_rest_probe.gd", self.content)
        self.assertEqual(result, {"ok": True, "failures": []})


if __name__ == "__main__":
    unittest.main()
