"""薬11種（回復薬6種と治す道具5種）の定義・回復量・読込の拒否・店での購入と保存を実Godotで確認します。"""

# {
#   責務: [test_gdscript_medicines: 実データの薬の検査と、薬の文書の不正な読込の拒否をprobeで確認します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from kadoka_quest.data.savedata import SaveDataManager

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
FRUITS = ROOT / "data" / "items" / "fruits.json"
MEDICINES = ROOT / "data" / "items" / "medicines.json"


# {
#   責務: [MedicineGodotTests: 実Godotで薬のprobeを実行し、結果のJSONを確認します]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real medicine probes")
class MedicineGodotTests(unittest.TestCase):
    # {
    #   責務: [setUp: 一時的な保存先と、薬の文書の変形用コンテンツを用意します]
    #   処理: [1: 保存先を作ります 2: 果物と薬の正しい文書をコピーした一時コンテンツを作ります]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="kadoka-medicines-")
        self.base = Path(self.temporary.name)
        self.saves = self.base / "saves"
        self.saves.mkdir()
        self.content = self.base / "content"
        (self.content / "data" / "items").mkdir(parents=True)
        shutil.copy(FRUITS, self.content / "data" / "items" / "fruits.json")
        shutil.copy(MEDICINES, self.content / "data" / "items" / "medicines.json")
        self.environment = {"KADOKA_GODOT_EXECUTABLE": str(fixture.GODOT)}

    # {
    #   責務: [tearDown: 一時ファイルを消します]
    #   処理: [1: 一時ディレクトリを削除します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def tearDown(self) -> None:
        self.temporary.cleanup()

    # {
    #   責務: [_run_probe: 薬のprobeを指定の引数で実行し、結果のJSONを返します]
    #   処理: [
    #     1: Godotのimportを済ませてからprobeを実行します
    #     2: 結果行をBase64から復号し、終了コードと一緒に返します
    #   ]
    #   引数: [
    #     self: 処理対象インスタンス
    #     root: コンテンツのroot（Path）
    #     mode: load または full（String）
    #   ]
    #   戻り値: [result: 結果のJSON（dict）と終了コード（int）を持つタプル]
    # }
    def _run_probe(self, root: Path, mode: str) -> tuple[dict, int]:
        imported = subprocess.run(
            [str(fixture.GODOT), "--headless", "--path", str(ROOT / "gdscript"), "--editor", "--import", "--quit"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
            check=False,
        )
        self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
        result = subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_medicine_probe.gd",
                "--",
                str(root),
                mode,
                str(self.saves),
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
            check=False,
        )
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_MEDICINE_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        payload = json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))
        return payload, result.returncode

    # {
    #   責務: [test_real_medicines_values_amounts_and_purchase: 実データの6種・回復量・検証の拒否・店での購入と保存をprobeで確認します]
    #   処理: [
    #     1: 保存先に購入用のプロファイルを作り、所持品の空の文書を置きます
    #     2: probeを実行し、失敗一覧が空で終了コードが0であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_medicines_values_amounts_and_purchase(self) -> None:
        manager = SaveDataManager(self.saves)
        manager.create("medicine")
        (self.saves / "medicine" / "items").mkdir(parents=True, exist_ok=True)
        (self.saves / "medicine" / "items" / "items.json").write_text('{"schema_version": 1, "items": {}}', encoding="utf-8")
        payload, code = self._run_probe(ROOT, "full")
        self.assertEqual(payload["failures"], [], payload)
        self.assertEqual(payload["load"], {"ok": True, "error": "", "count": 16}, payload)
        self.assertEqual(code, 0)

    # {
    #   責務: [test_bad_medicine_documents_are_refused_with_reason: 欠損・重複・範囲外・両方0の薬の文書が、理由付きで読込を拒否されることを確認します]
    #   処理: [
    #     1: 薬の文書を不正な内容へ差し替え、それぞれのprobeの読込結果を確認します
    #     2: 薬の文書が無い時は果物5種だけを成功として読むことを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_bad_medicine_documents_are_refused_with_reason(self) -> None:
        cases = {
            "invalid_medicines_json": "{ broken",
            "invalid_medicine_rate": json.dumps(
                {"schema_version": 1, "items": {"x": {"name": "x", "hp_rate": 1.5, "mp_rate": 0}}}
            ),
            "empty_medicine_rate": json.dumps(
                {"schema_version": 1, "items": {"x": {"name": "x", "hp_rate": 0, "mp_rate": 0}}}
            ),
            "invalid_medicine_name": json.dumps({"schema_version": 1, "items": {"x": {"hp_rate": 0.5, "mp_rate": 0}}}),
            "duplicate_item": json.dumps(
                {"schema_version": 1, "items": {"apple": {"name": "りんご", "hp_rate": 0.5, "mp_rate": 0}}}
            ),
        }
        for reason, text in cases.items():
            with self.subTest(reason=reason):
                (self.content / "data" / "items" / "medicines.json").write_text(text, encoding="utf-8")
                payload, _code = self._run_probe(self.content, "load")
                self.assertFalse(payload["load"]["ok"], payload)
                self.assertEqual(payload["load"]["error"], reason, payload)
        # 薬の文書が無い時は、果物5種だけを成功として読みます。
        (self.content / "data" / "items" / "medicines.json").unlink()
        payload, _code = self._run_probe(self.content, "load")
        self.assertEqual(payload["load"], {"ok": True, "error": "", "count": 5}, payload)


if __name__ == "__main__":
    unittest.main()
