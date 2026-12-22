"""戦闘画面の果物の使用（味方1体の回復・消費・拒否）を実Godotで確認します。"""

# {
#   責務: [test_gdscript_battle_reward: 戦闘画面の果物の使用をprobeとセーブファイルで検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest

from kadoka_quest.data.savedata import SaveDataManager

import test_gdscript_roster as fixture

ROOT = fixture.ROOT


# {
#   責務: [BattleRewardGodotTests: Python版のプロファイルを使い、実Godotで果物の使用を検査します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real battle reward probes")
class BattleRewardGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [items: プロファイルの所持品ファイルのパスを返します]
    #   処理: [1: 保存先とプロファイル名からitems.jsonのパスを組み立てます]
    #   引数: [
    #     self: テストケース
    #     name: プロファイル名（str）
    #   ]
    #   戻り値: [result: 所持品ファイルのパス（Path）]
    # }
    def items(self, name):
        return self.saves / name / "items" / "items.json"

    # {
    #   責務: [test_reward_only_on_victory_once: 勝利時のドロップと報酬、敗北時の無入手をprobeで検査します]
    #   処理: [
    #     1: 空の所持品のプロファイルを準備します
    #     2: probeを実行して失敗一覧が空であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_reward_only_on_victory_once(self):
        manager = SaveDataManager(self.saves)
        for name in ("hit", "miss", "missing", "defeat", "fixed", "gold", "gold_defeat", "write_fail"):
            manager.create(name)
            self.items(name).write_text('{"schema_version": 1, "items": {}}', encoding="utf-8")
        # write_fail: 書込みが失敗する勝利の前後で、items.jsonのバイト列が変わらないことを確かめるため、先に記録します。
        write_fail_before = self.items("write_fail").read_bytes()
        imported = subprocess.run(
            [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            cwd=self.content,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        environment = dict(os.environ, KADOKA_CONTENT_ROOT=str(self.content), KADOKA_SAVE_DIR=str(self.legacy))
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_battle_reward_probe.gd",
                "--",
                str(self.saves),
            ],
            cwd=self.content,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_BATTLE_REWARD_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)
        self.assertEqual(json.loads(self.items("hit").read_text(encoding="utf-8"))["items"]["apple"], 1)
        # miss: 抽選が外れるのでりんごは入らない（キー無し、または0）
        self.assertEqual(json.loads(self.items("miss").read_text(encoding="utf-8"))["items"].get("apple", 0), 0)
        # missing: ドロップ表が読めず空でも勝利の戦闘が続き、りんごは入らない
        self.assertEqual(json.loads(self.items("missing").read_text(encoding="utf-8"))["items"].get("apple", 0), 0)
        # defeat: 敗北ではりんごは入らない（キー無し、または0）
        self.assertEqual(json.loads(self.items("defeat").read_text(encoding="utf-8"))["items"].get("apple", 0), 0)
        # fixed: 勝利時の固定の報酬として梨が2個保存されている
        self.assertEqual(json.loads(self.items("fixed").read_text(encoding="utf-8"))["items"]["pear"], 2)
        # write_fail: 書込みが失敗した勝利では、items.jsonのバイト列が変わりません（道具と所持金の不増加はprobeで検査）
        self.assertEqual(self.items("write_fail").read_bytes(), write_fail_before)
        # gold: 勝利で敵の種族の所持金が1回だけ入り、敗北（gold_defeat）では増えない
        self.assertEqual(json.loads(self.items("gold").read_text(encoding="utf-8"))["gold"], 4)
        self.assertEqual(json.loads(self.items("gold_defeat").read_text(encoding="utf-8")).get("gold", 0), 0)


if __name__ == "__main__":
    unittest.main()
