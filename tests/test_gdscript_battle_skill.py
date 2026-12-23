"""戦闘画面の「とくぎ」の一覧・実行・拒否を実Godotで確認します。"""

# {
#   責務: [test_gdscript_battle_skill: 戦闘画面の特技をprobeで検査します]
#   フィールド: []
# }
from __future__ import annotations

import json
import subprocess
import unittest

from kadoka_quest.data.savedata import SaveDataManager

import test_gdscript_roster as fixture
from test_gdscript_bootstrap import run_godot

ROOT = fixture.ROOT


# {
#   責務: [BattleSkillGodotTests: 専用の内容フォルダで実Godotの戦闘の特技を検査します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real battle skill probes")
class BattleSkillGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [add_probe_skills: 一時の内容フォルダに、状態を付ける合成特技と全特技を覚える種族を用意します]
    #   処理: [
    #     1: 毒を付ける物理特技を定義の末尾へ足します
    #     2: dice_slimeの習得表を、全特技と合成特技をレベル1で覚える表へ置き換えます
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def add_probe_skills(self):
        path = self.content / "data" / "skills" / "skills.json"
        document = json.loads(path.read_text(encoding="utf-8"))
        document["skills"].append(
            {
                "id": "probe_venom",
                "display_name": "どくづき",
                "kind": "physical",
                "power": 1,
                "mp_cost": 1,
                "status_effect": {"id": "poison", "display_name": "どく", "chance": 1.0},
            }
        )
        path.write_text(json.dumps(document, ensure_ascii=False), encoding="utf-8")
        # 未対応の補正の装備と、対応済みの威力倍率だけの装備を、試験用に一時の内容へ足します。
        equipment_path = self.content / "data" / "equipment" / "equipment.json"
        equipment = json.loads(equipment_path.read_text(encoding="utf-8"))
        species = ["slime", "metal_slime", "ghost", "hero", "dice_slime"]
        unknown = {
            skill_id: {"unknown": 1}
            for skill_id in [
                "body_bash",
                "fireball",
                "small_heal",
                "probe_venom",
                "spirit_recover",
                "piora",
                "metal_burst",
                "possess",
            ]
        }
        power = {skill["id"]: {"power_multiplier": 1.2} for skill in document["skills"]}
        for gear_id, name, modifiers in [("probe_unknown", "試験の未対応", unknown), ("probe_power", "試験の威力", power)]:
            equipment["equipment"].append(
                {
                    "id": gear_id,
                    "display_name": name,
                    "category": "sword",
                    "allowed_species_ids": species,
                    "description": "試験用の装備です。",
                    "stat_multipliers": {},
                    "skill_modifiers": modifiers,
                }
            )
        equipment_path.write_text(json.dumps(equipment, ensure_ascii=False), encoding="utf-8")
        learnset = self.content / "data" / "species" / "dice_slime" / "skills.json"
        document_ids = [skill["id"] for skill in document["skills"] if skill["id"] != "probe_venom"]
        entries = [{"level": 1, "skill_id": skill_id} for skill_id in document_ids]
        # 付与付き物理の検査で選べるよう、合成特技はレベル2で覚えます。
        entries.append({"level": 2, "skill_id": "probe_venom"})
        learnset.write_text(json.dumps({"schema_version": 1, "learnset": entries}), encoding="utf-8")

    # {
    #   責務: [test_real_godot_battle_skill: 特技の一覧・効果・拒否・操作・画面内への収まりを実Godotで検証します]
    #   処理: [
    #     1: 合成特技と空の所持品のプロファイルを用意して資源importを実行します
    #     2: probeを実行し、失敗一覧が空であることを確認します
    #   ]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_real_godot_battle_skill(self):
        self.add_probe_skills()
        SaveDataManager(self.saves).create("skill")
        (self.saves / "skill" / "items" / "items.json").write_text('{"schema_version": 1, "items": {}}', encoding="utf-8")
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
        result = run_godot("res://tests/run_battle_skill_probe.gd", self.content, self.saves)
        self.assertEqual(result, {"ok": True, "failures": []})
