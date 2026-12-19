"""Godot版の戦闘の「どうぐ」が、回復と所持品の消費を行うことを実Godotで確認します。"""

# {
#   責務: [test_gdscript_party_item: どうぐの回復・手番・保存・失敗時の扱いをprobeとセーブファイルで検査します]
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
#   責務: [PartyItemGodotTests: Python版のプロファイルを使い、実Godotでどうぐを検査します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real party-item probes")
class PartyItemGodotTests(unittest.TestCase):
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
    #   責務: [test_party_item_heals_and_consumes_one_orange: 回復と消費、失敗時にファイルが変わらないことを検査します]
    #   処理: [
    #     1: 場面ごとのプロファイルを作り、0個・欠落・不正な所持品を準備します
    #     2: probeを実行して失敗一覧が空であることを確認します
    #     3: 使用した場面は1個減り、失敗した場面はファイルが変わらないことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_party_item_heals_and_consumes_one_orange(self):
        manager = SaveDataManager(self.saves)
        for name in ("default", "keyboard", "empty", "missing", "invalid", "failure", "field"):
            manager.create(name)
        # 使用する場面は、まとめたみかん3個と持ち物のみかん3個を持たせます。
        for name in ("default", "keyboard", "failure", "field"):
            self.items(name).write_text(
                '{"schema_version": 1, "items": {"orange": 3, "orange_bundle": 3}}', encoding="utf-8"
            )
        # 持ち物のみかんだけがあり、まとめたみかんが0個の場面は、全体回復を拒否してみかんを減らしません。
        self.items("empty").write_text(
            '{"schema_version": 1, "items": {"orange": 3, "orange_bundle": 0}}', encoding="utf-8"
        )
        self.items("missing").unlink()
        self.items("invalid").write_text("{broken", encoding="utf-8")
        unchanged = {name: self.items(name).read_bytes() for name in ("empty", "invalid")}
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
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_SAVE_DIR=str(self.legacy),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="field",
        )
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_party_item_probe.gd",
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
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_PARTY_ITEM_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        self.assertEqual(payload, {"ok": True, "failures": []})
        self.assertEqual(result.returncode, 0, result.stdout[-1200:] + result.stderr)
        # まとめたみかんの残数は、初期3個から使った回数を引いた値です。defaultは_check_buttonsと
        # _check_bundle_rateの2回、keyboardは決定キーとゲームパッドの2回、失敗は1回、fieldは1回使います。
        # ただし、失敗の場面は回復に失敗しても消費は保存されるため、1回として数えます。
        remaining = {"default": 1, "keyboard": 1, "failure": 2, "field": 2}
        for name, count in remaining.items():
            items = json.loads(self.items(name).read_text(encoding="utf-8"))["items"]
            self.assertEqual(items["orange_bundle"], count, name)
            # 持ち物のみかんは全体回復では減らないので、初期の3個のままです。
            self.assertEqual(items["orange"], 3, name)
        for name, content in unchanged.items():
            self.assertEqual(self.items(name).read_bytes(), content, name)
        self.assertFalse(self.items("missing").exists())


if __name__ == "__main__":
    unittest.main()
