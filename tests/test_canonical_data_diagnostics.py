# {
#   責務: [test_canonical_data_diagnostics: canonical dataの欠損と破損を区別する診断経路を検証する]
#   フィールド: []
# }
from __future__ import annotations

import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT / "src"))

from kadoka_quest.data.diagnostics import DataDiagnosticLog
from kadoka_quest.data.field_data import FieldDataLoader
from kadoka_quest.data.monsters import MonsterStore
from kadoka_quest.data.repository import GameRepository
from kadoka_quest.data.savedata import SaveDataManager
from kadoka_quest.developer.project_validator import ProjectValidator


# {
#   責務: [CanonicalDataDiagnosticsTests: 欠損・破損診断およびProjectValidator連携を検証する]
#   フィールド: []
# }
class CanonicalDataDiagnosticsTests(unittest.TestCase):
    # {
    #   責務: [test_monster_store_get_distinguishes_missing_and_corrupt: 欠損個体と破損個体JSONの診断差を検証する]
    #   処理: [
    #     1: 未存在IDの取得で kind=missing が記録されることを確認する
    #     2: 破損 monster.json の取得で kind=invalid と具体パスが記録されることを確認する
    #     3: 破損 ai.json の取得で kind=invalid と ai.json パスが記録されることを確認する
    #     4: ai.json だけ欠損している場合に kind=missing と ai.json パスが記録されることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_monster_store_get_distinguishes_missing_and_corrupt(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "monsters"
            repository = GameRepository(PROJECT_ROOT / "data")
            log = DataDiagnosticLog()
            store = MonsterStore(root, repository, diagnostics=log)

            self.assertIsNone(store.get("no_such_monster"))
            self.assertEqual(log.entries[-1].kind, "missing")
            self.assertIn("no_such_monster", log.entries[-1].path)
            self.assertFalse(log.has_invalid())

            # 破損 monster.json
            broken_monster_dir = root / "broken_monster"
            broken_monster_dir.mkdir(parents=True)
            (broken_monster_dir / "monster.json").write_text("{broken", encoding="utf-8")
            (broken_monster_dir / "ai.json").write_text("{}", encoding="utf-8")
            self.assertIsNone(store.get("broken_monster"))
            self.assertEqual(log.entries[-1].kind, "invalid")
            self.assertTrue(log.entries[-1].path.endswith("monster.json"))
            self.assertTrue(log.has_invalid())

            # 破損 ai.json
            broken_ai_dir = root / "broken_ai"
            broken_ai_dir.mkdir(parents=True)
            (broken_ai_dir / "monster.json").write_text(
                json.dumps({"id": "broken_ai", "species_id": "slime", "name": "test"}),
                encoding="utf-8",
            )
            (broken_ai_dir / "ai.json").write_text("{invalid", encoding="utf-8")
            self.assertIsNone(store.get("broken_ai"))
            self.assertEqual(log.entries[-1].kind, "invalid")
            self.assertTrue(log.entries[-1].path.endswith("ai.json"))

            # monster.json はあるが ai.json が欠損
            missing_ai_dir = root / "missing_ai"
            missing_ai_dir.mkdir(parents=True)
            (missing_ai_dir / "monster.json").write_text(
                json.dumps({"id": "missing_ai", "species_id": "slime", "name": "test"}),
                encoding="utf-8",
            )
            self.assertIsNone(store.get("missing_ai"))
            self.assertEqual(log.entries[-1].kind, "missing")
            self.assertTrue(log.entries[-1].path.endswith("ai.json"))

    # {
    #   責務: [test_monster_store_list_records_records_broken_and_unknown_species: 一覧読込で破損・未定義種族を黙殺しないことを検証する]
    #   処理: [
    #     1: 正常個体1体・破損個体1体・未定義種族個体1体を用意する
    #     2: list_records が正常個体だけを返し、破損と未定義種族が診断へ残ることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_monster_store_list_records_records_broken_and_unknown_species(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "monsters"
            repository = GameRepository(PROJECT_ROOT / "data")
            log = DataDiagnosticLog()
            store = MonsterStore(root, repository, diagnostics=log)

            valid = store.create("slime", name="ValidSlime", monster_id="valid_1")

            broken_dir = root / "bad_1"
            broken_dir.mkdir(parents=True)
            (broken_dir / "monster.json").write_text("{broken", encoding="utf-8")
            (broken_dir / "ai.json").write_text("{}", encoding="utf-8")

            unknown_dir = root / "unknown_1"
            unknown_dir.mkdir(parents=True)
            (unknown_dir / "monster.json").write_text(
                json.dumps({"id": "unknown_1", "species_id": "no_such_species", "name": "Ghost"}),
                encoding="utf-8",
            )
            (unknown_dir / "ai.json").write_text("{}", encoding="utf-8")

            records = store.list_records()
            self.assertEqual([record.monster_id for record in records], [valid.monster_id])
            kinds = {entry.kind for entry in log.entries}
            self.assertIn("invalid", kinds)
            self.assertIn("unknown_reference", kinds)
            self.assertTrue(any("bad_1" in entry.path for entry in log.entries))
            self.assertTrue(any("no_such_species" in entry.reason for entry in log.entries))

    # {
    #   責務: [test_field_loader_additional_events_records_invalid_json_and_schema: 追加イベントJSONの破損と構造不正の診断を検証する]
    #   処理: [
    #     1: events ディレクトリが無い場合は診断が増えないことを確認する
    #     2: 破損 JSON と id 欠落イベント・正常イベントを混在させて読み込む
    #     3: 正常イベントだけ返り、破損と構造不正が invalid として記録されることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_field_loader_additional_events_records_invalid_json_and_schema(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            data_root = Path(temporary) / "data"
            shutil.copytree(PROJECT_ROOT / "data", data_root)
            repository = GameRepository(data_root)
            log = DataDiagnosticLog()
            loader = FieldDataLoader(repository, diagnostics=log)

            events_dir = data_root / "maps" / "fresh_forest" / "events"
            if events_dir.exists():
                shutil.rmtree(events_dir)
            self.assertEqual(loader._additional_events("fresh_forest"), [])
            self.assertEqual(log.entries, ())

            events_dir.mkdir(parents=True)
            (events_dir / "01_broken.json").write_text("{broken", encoding="utf-8")
            (events_dir / "02_bad_schema.json").write_text(json.dumps({"events": "not-a-list"}), encoding="utf-8")
            (events_dir / "03_missing_id.json").write_text(json.dumps({"type": "message"}), encoding="utf-8")
            (events_dir / "04_valid.json").write_text(json.dumps({"id": "ok_event", "type": "message"}), encoding="utf-8")

            events = loader._additional_events("fresh_forest")
            self.assertEqual([event["id"] for event in events], ["ok_event"])
            self.assertEqual(len(log.by_kind("invalid")), 3)
            paths = [Path(entry.path).name for entry in log.entries]
            self.assertEqual(paths, ["01_broken.json", "02_bad_schema.json", "03_missing_id.json"])

    # {
    #   責務: [test_savedata_active_name_distinguishes_missing_and_invalid: active.jsonの欠損と破損の区別を検証する]
    #   処理: [
    #     1: active.json 未作成時は kind=missing で fallback が返ることを確認する
    #     2: active.json 破損時は kind=invalid で fallback が返ることを確認する
    #     3: active 項目欠落時は kind=invalid で fallback が返ることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_savedata_active_name_distinguishes_missing_and_invalid(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "savedata"
            log = DataDiagnosticLog()
            manager = SaveDataManager(root, diagnostics=log)

            self.assertEqual(manager.active_name(), "default")
            self.assertEqual(log.entries[-1].kind, "missing")
            self.assertTrue(log.entries[-1].path.endswith("active.json"))
            self.assertFalse(log.has_invalid())

            profile_dir = root / "alpha"
            profile_dir.mkdir(parents=True)
            (profile_dir / "state.json").write_text("{}", encoding="utf-8")

            active_path = root / "active.json"
            active_path.write_text("{corrupt", encoding="utf-8")
            self.assertEqual(manager.active_name(), "alpha")
            self.assertEqual(log.entries[-1].kind, "invalid")
            self.assertTrue(log.has_invalid())

            active_path.write_text(json.dumps({"schema_version": 1}), encoding="utf-8")
            self.assertEqual(manager.active_name(), "alpha")
            self.assertEqual(log.entries[-1].kind, "invalid")
            self.assertIn("active", log.entries[-1].reason)

    # {
    #   責務: [test_project_validator_reports_invalid_event_schema_with_path: ProjectValidatorが追加イベントの構造不正をパス付きで報告することを検証する]
    #   処理: [
    #     1: 複製した data に id 欠落の追加イベントJSONを配置する
    #     2: ProjectValidator.validate が ok=False かつ対象パス・原因をエラーに含めることを確認する
    #   ]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）]
    # }
    def test_project_validator_reports_invalid_event_schema_with_path(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            data_root = Path(temporary) / "data"
            shutil.copytree(PROJECT_ROOT / "data", data_root)
            events_dir = data_root / "maps" / "fresh_forest" / "events"
            events_dir.mkdir(parents=True, exist_ok=True)
            bad_event = events_dir / "bad_event.json"
            bad_event.write_text(json.dumps({"type": "talk"}), encoding="utf-8")

            report = ProjectValidator(data_root, PROJECT_ROOT / "assets").validate()
            self.assertFalse(report.ok)
            self.assertTrue(any("bad_event.json" in msg.location and "id" in msg.message for msg in report.errors))


if __name__ == "__main__":
    unittest.main()
