"""経験値の計算・付与・保存・再試行を、実Godotと一時セーブで確認します。"""

# {
#   責務: [test_gdscript_experience: 経験値とレベルアップ（Issue 404・312・402の保存の再試行）を検査します]
#   フィールド: []
# }
from __future__ import annotations

import base64
import json
import os
import subprocess
import unittest

import test_gdscript_roster as fixture

ROOT = fixture.ROOT
VICTORY = "戦闘に勝利しました。"


# {
#   責務: [ExperienceTests: 経験値の計算と保存を実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real experience check")
class ExperienceTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp
    seed_state = fixture.GDScriptRosterTests.seed_state
    seed_record = fixture.GDScriptRosterTests.seed_record
    write = fixture.GDScriptRosterTests.write
    saved_files = fixture.GDScriptRosterTests.saved_files

    # {
    #   責務: [individual_files: 個体フォルダのファイルだけのbyte列を返します]
    #   処理: [1: 保存領域のうちmonsters配下を取り出します（図鑑の記録などは戦闘で増えるため除きます）]
    #   引数: [self: テストケース]
    #   戻り値: [result: 相対パスからbyte列への辞書（dict）]
    # }
    def individual_files(self):
        return {name: data for name, data in self.saved_files().items() if name.startswith("monsters")}

    # {
    #   責務: [run_probe: 資源をimportしてからprobeの指定場面を実行し、結果の辞書を返します]
    #   処理: [1: import後に専用セーブ領域でprobeを実行し、終了コードと出力の結果行を検査して復号します]
    #   引数: [
    #     self: テストケース
    #     scenario: 場面の名前（str）
    #   ]
    #   戻り値: [result: probeの結果（dict）]
    # }
    def run_probe(self, scenario):
        godot = str(fixture.GODOT)
        environment = dict(
            os.environ,
            KADOKA_CONTENT_ROOT=str(self.content),
            KADOKA_SAVE_DIR=str(self.legacy),
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.saves),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
        )
        for arguments in (
            ["--editor", "--import", "--quit"],
            ["--script", "res://tests/run_experience_probe.gd", "--", scenario],
        ):
            result = subprocess.run(
                [godot, "--headless", "--path", str(ROOT / "gdscript"), *arguments],
                cwd=self.content,
                env=environment,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=120,
                check=False,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        lines = [line for line in result.stdout.splitlines() if line.startswith("KADOKA_EXPERIENCE_RESULT=")]
        self.assertTrue(lines, result.stdout[-1200:] + result.stderr)
        return json.loads(base64.b64decode(lines[0].split("=", 1)[1]).decode("utf-8"))

    # {
    #   責務: [seed_party: 経験値の検査用の4体のパーティとセーブを作ります]
    #   処理: [1: レベルの上がる個体・戦闘不能になる個体・Lv100の個体・経験値の欠損した個体と、控えの個体を作ります]
    #   引数: [
    #     self: テストケース
    #     second: 2体目の経験値（任意の値）
    #   ]
    #   戻り値: [result: なし（None）]
    # }
    def seed_party(self, second=0):
        self.seed_record("m1", level=2, experience=47, custom={"count": 3, "ratio": 0.5, "list": [1, 2]})
        self.seed_record("m2", level=40, experience=second)
        self.seed_record("m3", level=100, experience=5)
        monster = self.seed_record("m4", level=30)
        del monster["experience"]
        self.write("monsters/m4/monster.json", monster)
        self.seed_record("bench", level=3, experience=1)
        self.seed_state(current_party=["m1", "m2", "m3", "m4"])

    # {
    #   責務: [monster: 保存されている個体を読みます]
    #   処理: [1: monster.jsonを読んで返します]
    #   引数: [
    #     self: テストケース
    #     folder_id: 個体ID（str）
    #   ]
    #   戻り値: [result: 個体の内容（dict）]
    # }
    def monster(self, folder_id):
        return json.loads((self.profile / "monsters" / folder_id / "monster.json").read_text(encoding="utf-8"))

    # {
    #   責務: [gained_from: 勝利の文言から、手に入れた経験値を取り出します]
    #   処理: [1: 「経験値を」と「手に入れた」の間の数を整数にします]
    #   引数: [
    #     self: テストケース
    #     status: フィールドの文（str）
    #   ]
    #   戻り値: [result: 経験値（int）]
    # }
    def gained_from(self, status):
        self.assertIn("経験値を", status)
        return int(status.split("経験値を", 1)[1].split("手に入れた", 1)[0])

    # {
    #   責務: [test_calculation_contract: 曲線の順序・単調性・混成・逃走・複数レベル・上限・不正値を確認します]
    #   処理: [1: probeの計算結果を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_calculation_contract(self):
        payload = self.run_probe("contract")
        curves = [payload["required"][name] for name in ("very_easy", "easy", "normal", "hard")]
        for values in curves:
            self.assertEqual(len(values), 99)
            self.assertEqual(values, sorted(values))
        for easier, harder in zip(curves, curves[1:]):
            self.assertTrue(all(a < b for a, b in zip(easier, harder)))
        # 敵aは通常(Lv10)、敵bはメタル(300+10*35+100//10)。逃げた敵と生きている敵は数えない。
        self.assertEqual(payload["defeated"], 2)
        self.assertEqual(payload["custom_only"], 660)
        self.assertEqual(payload["mixed"], 30 + 660 + 8)
        self.assertEqual(payload["none"], 0)
        self.assertEqual(payload["multi"], {"level": 4, "experience": 56})
        self.assertEqual(payload["cap"], {"level": 100, "experience": 3000 - 99 * 24})
        self.assertEqual(payload["at_cap"], {"level": 100, "experience": 7})
        self.assertEqual(payload["unknown"], [120, 120])
        self.assertEqual(payload["invalid"], [-1] * 6)
        self.assertEqual(payload["missing"], 0)
        self.assertEqual(payload["rejected"], [False] * 3)

    # {
    #   責務: [test_victory_grants_and_saves: 戦闘の終わりに立っていた保存個体だけが経験値を得て保存され、他の項目とAIが変わらないことを確認します]
    #   処理: [1: 勝利させ、個体の値・整数の型・未知の項目・AIと控えのファイル・文言を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_victory_grants_and_saves(self):
        self.seed_party()
        before = self.saved_files()
        payload = self.run_probe("victory")
        gained = self.gained_from(payload["status"])
        self.assertTrue(payload["status"].startswith(VICTORY + "経験値を"), payload["status"])
        self.assertIn("個体m1はLv3になった。", payload["status"])
        self.assertNotIn("失敗", payload["status"])
        first = self.monster("m1")
        self.assertEqual((first["level"], first["experience"]), (3, 47 + gained - 48))
        self.assertEqual(first["custom"], {"count": 3, "ratio": 0.5, "list": [1, 2]})
        for value in (first["schema_version"], first["level"], first["experience"], first["custom"]["count"]):
            self.assertIs(type(value), int)
        self.assertIs(type(first["custom"]["list"][0]), int)
        self.assertEqual(self.monster("m2")["experience"], 0, "戦闘不能の味方は受け取らない")
        self.assertEqual(self.monster("m4")["experience"], gained, "経験値の欠損は0")
        after = self.saved_files()
        for name, content in before.items():
            if name.endswith("ai.json") or "m2" in name or "m3" in name or "bench" in name:
                self.assertEqual(after[name], content, name)
        self.assertEqual(payload["snapshot_levels"]["m1"], 3, "次の戦闘は新しいレベルで始まる")
        self.assertEqual(payload["calls"], ["resources", "m1", "m4"])
        resources = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))["party_resources"]
        self.assertEqual(resources["m2"]["hp"], 0)

    # {
    #   責務: [test_invalid_experience_is_not_rewritten: 不正な経験値の個体は書き換えず理由を出すことを確認します]
    #   処理: [1: 負・小数・文字列の経験値で勝利させ、ファイルと文言を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_invalid_experience_is_not_rewritten(self):
        for value in (-1, 1.5, "7"):
            with self.subTest(value=value):
                self.setUp()
                self.seed_party(second=value)
                before = self.saved_files()
                payload = self.run_probe("victory_standing")
                self.assertIn("経験値の保存失敗: 個体m2: 保存されている経験値が不正です", payload["status"])
                name = os.path.join("monsters", "m2", "monster.json")
                self.assertEqual(self.saved_files()[name], before[name])
                self.assertEqual(self.monster("m4")["experience"], self.gained_from(payload["status"]))

    # {
    #   責務: [test_retry_writes_only_failed_parts: 失敗した分だけを戻る時に書き直し、成功した分は書き直さないことを確認します]
    #   処理: [1: HP・MPと1体の保存を1回失敗させ、呼出しの順と結果を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_retry_writes_only_failed_parts(self):
        self.seed_party()
        payload = self.run_probe("retry")
        self.assertEqual(payload["calls_after_finish"], ["resources", "m1", "m2", "m4"])
        self.assertEqual(payload["calls"], ["resources", "m1", "m2", "m4", "resources", "m2"])
        self.assertEqual(json.loads(payload["files_after_finish"]["m2"])["experience"], 0)
        gained = self.gained_from(payload["status"])
        self.assertEqual(self.monster("m2")["experience"], gained, "加算は一度だけ")
        self.assertNotIn("失敗", payload["status"])
        before = json.loads(payload["state_after_finish"])
        after = json.loads((self.profile / "state.json").read_text(encoding="utf-8"))
        self.assertEqual(after.get("gold"), before.get("gold"))
        self.assertIn("party_resources", after)
        self.assertTrue(payload["closed"])

    # {
    #   責務: [test_retry_failure_is_reported: 再試行も失敗した時は、保存できなかった内容を文で伝えることを確認します]
    #   処理: [1: 2回とも失敗させて文言とファイルを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_retry_failure_is_reported(self):
        self.seed_party()
        payload = self.run_probe("fail_twice")
        self.assertIn("（HP・MPの保存失敗: 検査用のHP保存失敗）", payload["status"])
        self.assertIn("（経験値の保存失敗: 個体m2: 検査用の個体保存失敗）", payload["status"])
        self.assertEqual(self.monster("m2")["experience"], 0)
        self.assertEqual(payload["calls"].count("m2"), 2)

    # {
    #   責務: [test_external_change_is_not_overwritten: 読んだ後に外部で変わった個体は上書きしないことを確認します]
    #   処理: [1: 書く直前に個体を書き換え、内容の保持と文言を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_external_change_is_not_overwritten(self):
        self.seed_party()
        payload = self.run_probe("external")
        first = self.monster("m1")
        self.assertEqual((first["name"], first["level"], first["experience"]), ("外部変更", 2, 47))
        self.assertIn("個体m1: 個体が外部で変更されたため書き込みません", payload["status"])
        self.assertEqual(payload["calls"].count("m1"), 2)

    # {
    #   責務: [test_no_monster_writes_without_victory_or_save: 敗北・逃走・未保存・画面を開くだけでは個体を書かないことを確認します]
    #   処理: [1: 各場面の後に個体とAIのファイルが変わらないことを照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_no_monster_writes_without_victory_or_save(self):
        for scenario in ("boot", "defeat", "escape", "no_save"):
            with self.subTest(scenario=scenario):
                self.setUp()
                self.seed_party()
                before = self.individual_files()
                payload = self.run_probe(scenario)
                self.assertEqual(self.individual_files(), before)
                if scenario == "boot":
                    self.assertIn("次のLvまで: あと1\n", payload["texts"]["m1"])
                    self.assertIn("最大レベルです", payload["texts"]["m3"])
                    self.assertIn("次のLvまで: あと720", payload["texts"]["m4"])
                else:
                    self.assertNotIn("経験値", payload["status"])
                    self.assertNotIn("失敗", payload["status"])


# {
#   責務: [GrowthAnalysisTests: 成長曲線の表の入口（run_growth_analysis.gd）の出力先と報酬0の拒否を実Godotで検査するテストです]
#   フィールド: []
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for the real growth analysis check")
class GrowthAnalysisTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [run_growth: 成長曲線の表の入口を、一時的な内容資料に対して実行します]
    #   処理: [1: KADOKA_CONTENT_ROOTを一時的な内容資料へ向け、gdscript/を現在ディレクトリにして実行し、終了コードと出力を返します]
    #   引数: [
    #     self: テストケース
    #     arguments: 入口へ渡す引数（list）
    #   ]
    #   戻り値: [result: 終了コードと標準出力・標準エラーを持つ実行結果（CompletedProcess）]
    # }
    def run_growth(self, arguments):
        environment = dict(os.environ, KADOKA_CONTENT_ROOT=str(self.content))
        return subprocess.run(
            [
                str(fixture.GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_growth_analysis.gd",
                "--",
                *arguments,
            ],
            cwd=ROOT / "gdscript",
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )

    # {
    #   責務: [relative_to_project: 一時資料の絶対パスを、入口が相対パスを解決する基準（gdscript/）からの相対パスにします]
    #   処理: [
    #     1: 基準のgdscript/からの相対パスを作ります（同じドライブでないと作れないため、ドライブが違えば例外になります）
    #     2: 区切りを/にそろえます
    #   ]
    #   引数: [
    #     self: テストケース
    #     path: 一時資料内の絶対パス（Path）
    #   ]
    #   戻り値: [result: 基準からの相対パス（str）]
    # }
    def relative_to_project(self, path):
        return os.path.relpath(path, ROOT / "gdscript").replace("\\", "/")

    # {
    #   責務: [test_output_under_data_is_refused_for_relative_paths: 相対パスや..で正規dataを指しても拒否し、設定を書き換えないことを確認します]
    #   処理: [
    #     1: 基準からdata配下を指す相対パス・..を含む相対パス・大文字の相対パス・絶対パスを試します
    #     2: 終了コード2と文言、設定のbyte列の不変を照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_output_under_data_is_refused_for_relative_paths(self):
        target = self.content / "data" / "balance" / "experience.json"
        before = target.read_bytes()
        try:
            relative = self.relative_to_project(target)
        except ValueError:
            self.skipTest("一時資料をプロジェクトと同じドライブ（TMP/TEMP）に置くと、相対パスの検査もできます")
        outputs = (
            relative,
            "sub/../" + relative,
            relative.replace("/data/balance/", "/DATA/Balance/"),
            str(target),
        )
        for output in outputs:
            with self.subTest(output=output):
                result = self.run_growth([f"--output={output}"])
                self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
                self.assertIn("output must not be under canonical data", result.stdout + result.stderr)
                self.assertEqual(target.read_bytes(), before)

    # {
    #   責務: [test_relative_output_outside_data_is_written: data以外への相対パスは従来どおり書けることを確認します]
    #   処理: [1: 基準からの相対パスで一時資料の外（out/）へ出力し、終了コードと行数（曲線×レベル32、区間16）を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_relative_output_outside_data_is_written(self):
        output = self.content / "out" / "growth.json"
        try:
            relative = self.relative_to_project(output)
        except ValueError:
            self.skipTest("一時資料をプロジェクトと同じドライブ（TMP/TEMP）に置くと、相対パスの検査もできます")
        result = self.run_growth([f"--output={relative}"])
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        report = json.loads(output.read_text(encoding="utf-8"))
        self.assertEqual(len(report["levels"]), 32)
        self.assertEqual(len(report["spans"]), 16)

    # {
    #   責務: [test_zero_normal_experience_is_refused: 通常の敵の経験値が0以下になる設定を理由つきで拒否し、正の設定は通すことを確認します]
    #   処理: [
    #     1: 一時資料のexperience.jsonを報酬0にして終了コード2と文言・出力なしを照合します
    #     2: 通常の経験値が1になる設定（victory_bonus=1）は終了コード0で通ることを照合します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_zero_normal_experience_is_refused(self):
        target = self.content / "data" / "balance" / "experience.json"
        settings = json.loads(target.read_text(encoding="utf-8"))
        settings["normal_enemy"] = {"victory_bonus": 0, "per_level": 0}
        target.write_text(json.dumps(settings, ensure_ascii=False), encoding="utf-8")
        result = self.run_growth([f"--output={self.content / 'out' / 'growth.json'}"])
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("通常の敵の経験値が0以下です（Lv1）", result.stdout + result.stderr)
        self.assertFalse((self.content / "out" / "growth.json").exists())
        settings["normal_enemy"] = {"victory_bonus": 1, "per_level": 0}
        target.write_text(json.dumps(settings, ensure_ascii=False), encoding="utf-8")
        result = self.run_growth([f"--output={self.content / 'out' / 'growth.json'}"])
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
