"""実際のフィールド画面で、りんごの頼みごとをキー入力だけで進め、所持品と画面の状態を確かめます。"""

# {
#   責務: [test_gdscript_event_request_field: 頼みごとの会話・選択肢・保存・キー操作の止めを、実Godotのフィールド画面で検査します]
#   フィールド: [
#     ROOT: リポジトリ直下（Path）
#     GODOT: Godotの実行ファイル（str | None）
#     LOCATION_GREENWOOD: 頼みごとの名前の識別（str）
#   ]
# }
from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from kadoka_quest.data.savedata import SaveDataManager

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("KADOKA_GODOT_EXECUTABLE") or shutil.which("godot") or shutil.which("godot4")
CLAIM = "greenwood/apple_request_greenwood"
DONE_TEXT = "ありがとう。このカゴを使っておくれ。"
CLAIMED_TEXT = "この前はありがとう。"


# {
#   責務: [GDScriptEventRequestFieldTests: 実フィールド画面で、りんごの頼みごとを足りない・やめる・渡す・2回目の順に確かめます]
#   フィールド: [
#     root: テスト専用の作業フォルダ（Path）
#     profile: Python版で作ったプロファイル（Path）
#     items: 所持品ファイル（Path）
#     state: 探索位置などのセーブ（Path）
#   ]
# }
@unittest.skipUnless(GODOT, "Set KADOKA_GODOT_EXECUTABLE to run real field probes")
class GDScriptEventRequestFieldTests(unittest.TestCase):
    # {
    #   責務: [setUp: 専用の保存先にPython版のプロファイルを作り、りんごを2個だけ持たせます]
    #   処理: [1: 一時フォルダにプロファイルを作り、所持品をりんご2個にして書きます]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def setUp(self) -> None:
        # 実際のセーブを触らないよう、テストごとに一時フォルダを作り、終了時に削除します。
        temporary = tempfile.TemporaryDirectory(prefix="kadoka-gdscript-request-field-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.profile = SaveDataManager(self.root / "saves").create("default")
        self.items = self.profile / "items" / "items.json"
        self.state = self.profile / "state.json"
        self.items.write_text(json.dumps({"schema_version": 1, "items": {"apple": 2}}, ensure_ascii=False), encoding="utf-8")

    # {
    #   責務: [run_field: 実フィールド画面のprobeを起動し、場面ごとの状態を受け取ります]
    #   処理: [1: 保存先を環境変数で指定し、probeを起動して、終了コードと結果行を確かめます]
    #   引数: [self: テストケース]
    #   戻り値: [result: 場面名をキーにした状態（dict）]
    # }
    def run_field(self) -> dict:
        request = self.root / "field-request.json"
        request.write_text(
            json.dumps({"items_path": str(self.items), "state_path": str(self.state)}, ensure_ascii=False), encoding="utf-8"
        )
        environment = dict(
            os.environ,
            KADOKA_GDSCRIPT_SAVE_ROOT=str(self.root / "saves"),
            KADOKA_GDSCRIPT_SAVE_NAME="default",
            KADOKA_SAVE_DIR=str(self.root / "python-never"),
        )
        result = subprocess.run(
            [
                str(GODOT),
                "--headless",
                "--path",
                str(ROOT / "gdscript"),
                "--script",
                "res://tests/run_event_request_field_probe.gd",
                "--",
                str(request),
            ],
            cwd=self.root,
            env=environment,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-1000:])
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        for line in result.stdout.splitlines():
            if line.startswith("KADOKA_EVENT_REQUEST_FIELD_RESULT="):
                snapshots = json.loads(base64.b64decode(line.split("=", 1)[1]).decode("utf-8"))
                return {snapshot["label"]: snapshot for snapshot in snapshots}
        self.fail(result.stdout[-1000:] + result.stderr)

    # {
    #   責務: [test_request_flow_on_real_field_screen: 足りない→やめる→渡す→2回目を、キー入力と所持品の内容で確かめます]
    #   処理: [1: 一連の操作を実行し、場面ごとに選択肢・文・所持品・移動・保存の結果を照合します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_request_flow_on_real_field_screen(self) -> None:
        scenes = self.run_field()
        short = scenes["short"]
        # 1. りんごが足りない時は、文と「持っている数/必要な数」だけを出し、選択肢はありません。
        self.assertFalse(short["choices_open"])
        self.assertEqual(short["choices"], [])
        self.assertIn("りんご 2/3", short["dialogue_text"])
        self.assertIn("りんごを3個", short["dialogue_text"])
        self.assertFalse(short["pending"])

        # 2. 足りる時は「渡す」「やめる」を出し、画面の内側に収まります。
        enough = scenes["enough"]
        self.assertEqual(enough["choices"], ["渡す", "やめる"])
        self.assertTrue(enough["choices_open"])
        self.assertTrue(enough["buttons_inside_screen"])
        self.assertTrue(enough["dialogue_inside_screen"])
        self.assertTrue(enough["pending"])
        self.assertTrue(enough["menu_disabled"])

        # 3. 選択肢の表示中は、移動・保存・読込・台帳が動きません。
        blocked = scenes["blocked_while_choices"]
        self.assertEqual((blocked["x"], blocked["y"]), (enough["x"], enough["y"]))
        self.assertEqual(blocked["state"], enough["state"], "F5で保存されていないこと")
        self.assertEqual(blocked["items"], enough["items"])
        self.assertFalse(blocked["roster_visible"])
        self.assertTrue(blocked["choices_open"])

        # 3b. Escで選択肢を閉じると、待っている頼みごとが消え、所持品は変わりません。
        esc_closed = scenes["esc_closed"]
        self.assertFalse(esc_closed["dialogue_visible"])
        self.assertFalse(esc_closed["choices_open"])
        self.assertFalse(esc_closed["pending"])
        self.assertEqual(esc_closed["items"], enough["items"], "Escで所持品が変わらないこと")

        # 4. 「やめる」は、所持品のバイト列を変えず、会話を閉じます。
        decline = scenes["decline"]
        self.assertEqual(decline["items"], enough["items"], "やめるで所持品が変わらないこと")
        self.assertFalse(decline["choices_open"])
        self.assertFalse(decline["pending"])

        # 4b. 待ちの頼みごとが無い時の choice_selected(0) は、何も実行しません。
        stray = scenes["stray_other_dialogue"]
        self.assertEqual(stray["items"], decline["items"], "待ちが無い選択で所持品が変わらないこと")
        self.assertNotIn("claimed_events", json.loads(stray["items"]))
        self.assertFalse(stray["pending"])

        # 5. 選択肢の表示中に所持品が減ったら、「渡す」は何も書かずに理由を出します。
        shrunk = scenes["shrunk_refused"]
        self.assertEqual(json.loads(shrunk["items"])["items"]["apple"], 2)
        self.assertEqual(shrunk["items"], scenes["reopened_before_shrink"]["items"], "渡せない時に書かないこと")
        self.assertIn("渡せません", shrunk["dialogue_text"] + shrunk["status"])
        self.assertIn("足りません", shrunk["dialogue_text"] + shrunk["status"])
        self.assertFalse(shrunk["pending"])
        self.assertFalse(shrunk["choices_open"])
        self.assertNotIn("claimed_events", json.loads(shrunk["items"]))

        # 6. 「渡す」で、りんご3個を減らし、カゴ1個と20ゴールドを入れ、取得済みを記録します。
        delivered = scenes["delivered"]
        document = json.loads(delivered["items"])
        self.assertEqual(document["items"]["apple"], 0)
        self.assertEqual(document["items"]["kago"], 1)
        self.assertEqual(document["gold"], 20)
        self.assertEqual(document["claimed_events"], {CLAIM: True})
        self.assertIn(DONE_TEXT, delivered["dialogue_text"])
        self.assertIn("カゴ 1個", delivered["dialogue_text"])
        self.assertIn("20ゴールド", delivered["dialogue_text"])
        self.assertFalse(delivered["pending"])
        self.assertFalse(delivered["choices_open"])

        # 7. 2回目は、お礼の文だけを出し、所持品は変わりません。
        again = scenes["claimed_again"]
        self.assertEqual(again["dialogue_text"], CLAIMED_TEXT)
        self.assertEqual(again["choices"], [])
        self.assertEqual(again["items"], delivered["items"])

        # 8. 会話を閉じた後は移動でき、F5は保存します。上の止めが、操作が届いていないことによる偽の合格でないことを示します。
        self.assertEqual(scenes["moved_after_close"]["x"], 26)
        self.assertNotEqual(scenes["saved_after_close"]["state"], blocked["state"])


if __name__ == "__main__":
    unittest.main()
