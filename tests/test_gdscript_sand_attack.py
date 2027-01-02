"""すなかけ（sand_attack）の実Godotプローブを検証します。"""

# {
#   責務: [test_gdscript_sand_attack: 実Godotでsand_attackの付与・耐性・無ダメージ・命中低下・外れた時の資源・期限切れを確認します]
#   フィールド: []
# }
from __future__ import annotations

import json
import shutil
import unittest

import test_gdscript_roster as fixture
from test_gdscript_bootstrap import run_godot


# {
#   責務: [SandAttackGodotTests: 専用一時内容でrun_sand_attack_probe.gdを実行します]
#   フィールド: [setUp: 共用Rosterの一時領域準備処理]
# }
@unittest.skipUnless(fixture.GODOT, "Set KADOKA_GODOT_EXECUTABLE for real sand_attack probes")
class SandAttackGodotTests(unittest.TestCase):
    setUp = fixture.GDScriptRosterTests.setUp

    # {
    #   責務: [add_probe_species: sand_attackを覚える検証用種族とblind無効種族を一時領域へ追加します]
    #   処理: [1: slime定義を元にprobe_sand_caster・probe_blind_immune・probe_blind_strikerとlearnsetを作成します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def add_probe_species(self) -> None:
        src = self.content / "data/species/slime"
        base = json.loads((src / "species.json").read_text(encoding="utf-8"))
        caster = {
            **base,
            "id": "probe_sand_caster",
            "display_name": "砂かけ試験体",
        }
        immune = {
            **base,
            "id": "probe_blind_immune",
            "display_name": "暗闇無効試験体",
            "status_resistances": {**base.get("status_resistances", {}), "blind": "immune"},
        }
        striker = {**base, "id": "probe_blind_striker", "display_name": "命中試験体"}
        for species, learnset in (
            (caster, [{"level": 1, "skill_id": "sand_attack"}]),
            (immune, []),
            (
                striker,
                [
                    {"level": 1, "skill_id": skill_id}
                    for skill_id in ("heavy_strike", "fire_breath", "paralysis_needle", "metal_burst", "possess")
                ],
            ),
        ):
            folder = self.content / "data/species" / species["id"]
            if folder.exists():
                shutil.rmtree(folder)
            shutil.copytree(src, folder)
            (folder / "species.json").write_text(json.dumps(species, ensure_ascii=False), encoding="utf-8")
            (folder / "skills.json").write_text(
                json.dumps({"schema_version": 1, "learnset": learnset}, ensure_ascii=False),
                encoding="utf-8",
            )

    # {
    #   責務: [test_sand_attack_probe: 実Godotプローブを実行し全チェック通過を確認します]
    #   処理: [1: run_sand_attack_probe.gdを起動して結果JSONを検証します]
    #   引数: [self: テストケース]
    #   戻り値: [result: なし（None）]
    # }
    def test_sand_attack_probe(self) -> None:
        self.add_probe_species()
        result = run_godot("res://tests/run_sand_attack_probe.gd", self.content, self.saves)
        self.assertEqual(result, {"ok": True, "failures": []})


if __name__ == "__main__":
    unittest.main()
