# {
#   責務: [test_forest_monsters: 森の新しいモンスター3種（こけだま・はねネズミ・ひだねこ）のデータが docs/森の新しいモンスター設計.md の表と一致するかを検査します]
#   フィールド: [
#     ROOT: リポジトリのルートフォルダ（Path）
#     DESIGN_PATH: 設計書のパス（Path）
#     SPECIES_IDS: 検査対象の種族ID（tuple[str, ...]）
#     STAT_KEYS: 能力の並び（攻撃、守り、素早さ、魔法、HP、MP）（tuple[str, ...]）
#     ELEMENT_IDS_BY_NAME: 設計書の属性名から属性IDへの対応（dict[str, str]）
#   ]
# }
from __future__ import annotations

import importlib.util
import json
import re
from fractions import Fraction
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
DESIGN_PATH = ROOT / "docs" / "森の新しいモンスター設計.md"
SPECIES_IDS = ("kokedama", "hane_nezumi", "hidaneko", "kusakaburi", "tsunomame")
STAT_KEYS = ("attack", "defense", "speed", "magic", "hp", "mp")
ELEMENT_IDS_BY_NAME = {"火": "fire", "水": "water", "土": "earth", "雷": "thunder", "風": "wind", "氷": "ice"}
PLUS_STATS = {
    "kokedama": {"hp", "defense"},
    "hane_nezumi": {"speed", "attack"},
    "hidaneko": {"attack", "magic"},
    "kusakaburi": {"hp", "magic"},
    "tsunomame": {"attack", "speed"},
}
AI_PROFILES = ("normal", "support", "trickster", "dice", "maru", "kadoka")


# {
#   責務: [read_json: JSONファイルを読む]
#   処理: [1: UTF-8のJSONを読み、Python の値にする]
#   引数: [path: 読み込むファイル（Path）]
#   戻り値: [result: JSONの値（object）]
# }
def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


# {
#   責務: [design_tables: 設計書の見出しごとに表の行を集める]
#   処理: [1: 見出しの行で区切り、表の行をセルに分ける  2: ヘッダーと区切り行を除く]
#   引数: []
#   戻り値: [result: 見出し名から表（list[list[list[str]]]）への対応（dict）]
# }
def design_tables():
    tables = {}
    current = None
    table = None
    for line in DESIGN_PATH.read_text(encoding="utf-8").splitlines():
        if line.startswith("#"):
            current = line.lstrip("#").strip()
            table = None
            continue
        if not line.startswith("|"):
            table = None
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if all(re.fullmatch(r"-+", cell) for cell in cells):
            continue
        if table is None:
            table = []
            tables.setdefault(current, []).append(table)
        table.append(cells)
    return tables


# {
#   責務: [design_rows: 見出しの表のうち、最初の表の本体の行を返す]
#   処理: [1: 見出しに対応する表を取り出す  2: 先頭のヘッダー行を除く]
#   引数: [heading: 見出し名（str）]
#   戻り値: [result: 行の一覧（list[list[str]]）]
# }
def design_rows(heading):
    # 追加の2種のように、同じ見出しに表が複数ある場合は、すべての表の本体を順に返します。
    return [row for table in design_tables()[heading] for row in table[1:]]


# {
#   責務: [backticked: バッククォートで囲まれたIDを取り出す]
#   処理: [1: 最初のバッククォートの中身を返す]
#   引数: [cell: セルの文字列（str）]
#   戻り値: [result: IDの文字列（str）]
# }
def backticked(cell):
    return re.search(r"`([^`]+)`", cell).group(1)


# {
#   責務: [design_stats: 設計書の能力表を、種族ごとの（レベル1、レベル100）の値にする]
#   処理: [1: 能力表の各行を読む  2: 全角の読点で数を分ける]
#   引数: []
#   戻り値: [result: 種族IDから（レベル1の値、レベル100の値）への対応（dict）]
# }
def design_stats():
    result = {}
    for row in design_rows("能力"):
        sid = backticked(row[0])
        lv1 = [int(value) for value in row[1].split("、")]
        lv100 = [int(value) for value in row[2].split("、")]
        result[sid] = (lv1, lv100)
    return result


# {
#   責務: [expected_stat: 直線補間で四捨五入した能力値を求める]
#   処理: [1: 分数で直線の値を計算する  2: 0.5を切り上げて整数にする]
#   引数: [
#     start: レベル1の値（int）
#     end: レベル100の値（int）
#     level: レベル（int）
#   ]
#   戻り値: [result: 能力値（int）]
# }
def expected_stat(start, end, level):
    value = Fraction(start) + Fraction(end - start) * Fraction(level - 1, 99)
    return int((value + Fraction(1, 2)).__floor__())


# {
#   責務: [skill_ids: data/skills のすべての特技IDを集める]
#   処理: [1: skills.json の一覧からIDを取り出す]
#   引数: []
#   戻り値: [result: 特技IDの集合（set[str]）]
# }
def skill_ids():
    return {skill["id"] for skill in read_json(DATA / "skills" / "skills.json")["skills"]}


# {
#   責務: [test_design_names_and_families_match_data: 種族の名前・系統・弱点と強みが設計書の表と一致することを検査します]
#   処理: [1: 採用案の表を読む  2: 各種族の species.json と比べる]
#   引数: [sid: 種族ID（str）]
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
@pytest.mark.parametrize("sid", SPECIES_IDS)
def test_design_names_and_families_match_data(sid):
    rows = {backticked(row[1]): row for row in design_rows("採用案")}
    row = rows[sid]
    species = read_json(DATA / "species" / sid / "species.json")
    assert species["id"] == sid
    assert species["family"] == backticked(row[2])
    weak = [ELEMENT_IDS_BY_NAME[name] for name in row[4].split("、")]
    strong = [ELEMENT_IDS_BY_NAME[name] for name in row[5].split("、")]
    assert {key for key, value in species["resistances"].items() if value == "weak"} == set(weak)
    assert {key for key, value in species["resistances"].items() if value == "strong"} == set(strong)
    assert row[0] == species["display_name"]
    assert species["description"]
    assert species["ai_profile"] in AI_PROFILES


# {
#   責務: [test_stats_match_design_and_are_monotonic: 能力がレベル1と100の設計値に一致し、レベル1〜100で下がらないことを検査します]
#   処理: [1: 設計値から直線補間の四捨五入値を作る  2: stats.json の全レベルと比べる  3: 各能力が下がらないことを確かめる]
#   引数: [sid: 種族ID（str）]
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
@pytest.mark.parametrize("sid", SPECIES_IDS)
def test_stats_match_design_and_are_monotonic(sid):
    lv1, lv100 = design_stats()[sid]
    levels = read_json(DATA / "species" / sid / "stats.json")["levels"]
    assert sorted(int(level) for level in levels) == list(range(1, 101))
    for key, start, end in zip(STAT_KEYS, lv1, lv100):
        values = [levels[str(level)][key] for level in range(1, 101)]
        assert values == [expected_stat(start, end, level) for level in range(1, 101)], key
        assert all(later >= earlier for earlier, later in zip(values, values[1:])), key


# {
#   責務: [test_skills_match_design_and_exist: 覚える特技が設計書の表どおりで、data/skills に存在することを検査します]
#   処理: [1: 設計書の特技の表を読む  2: learnset と比べる  3: 全特技IDが存在するか確かめる]
#   引数: [sid: 種族ID（str）]
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
@pytest.mark.parametrize("sid", SPECIES_IDS)
def test_skills_match_design_and_exist(sid):
    expected = []
    for row in design_rows("覚える特技"):
        if backticked(row[0]) != sid:
            continue
        expected = [(int(level), skill) for level, skill in re.findall(r"(\d+) `([a-z_]+)`", row[1])]
    learnset = read_json(DATA / "species" / sid / "skills.json")["learnset"]
    assert [(entry["level"], entry["skill_id"]) for entry in learnset] == expected
    assert {entry["skill_id"] for entry in learnset} <= skill_ids()


# {
#   責務: [test_plus_is_ten_stages_with_role_stats_and_valid_links: 成長データの10段階、役割の能力、特技、前段のつながりを検査します]
#   処理: [1: 各段階が3択で、能力2つと専用枠1つか確かめる  2: 専用特技が学習済みで存在するか確かめる  3: requires_any が前段のIDを指すか確かめる]
#   引数: [sid: 種族ID（str）]
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
@pytest.mark.parametrize("sid", SPECIES_IDS)
def test_plus_is_ten_stages_with_role_stats_and_valid_links(sid):
    plus = read_json(DATA / "species" / sid / "plus.json")
    learned = {entry["skill_id"] for entry in read_json(DATA / "species" / sid / "skills.json")["learnset"]}
    assert plus["max_stage"] == 10
    assert [stage["stage"] for stage in plus["stages"]] == list(range(1, 11))
    previous_ids = set()
    stat_ids = set()
    for stage in plus["stages"]:
        options = stage["options"]
        assert len(options) == 3
        ids = {option["id"] for option in options}
        assert len(ids) == 3
        special = [option for option in options if option["kind"] in ("skill", "stat_multiplier")]
        adds = [option for option in options if option["kind"] == "stat_add"]
        assert len(special) == 1 and len(adds) == 2
        assert special[0]["skill_id"] in learned and special[0]["skill_id"] in skill_ids()
        for option in options:
            assert set(option.get("requires_any", [])) <= previous_ids
            if option["kind"] == "stat_add":
                stat_ids.add(option["stat"])
        previous_ids = ids
    assert stat_ids == PLUS_STATS[sid]


# {
#   責務: [test_spawns_match_design_table: 2つの地図の出現表が設計書の表どおりで、既存の敵が変わっていないことを検査します]
#   処理: [1: 設計書の出現表から地図ごとの期待値を作る  2: 地図の spawns と比べる]
#   引数: []
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
def test_spawns_match_design_table():
    expected = {}
    for row in design_rows("出る場所"):
        map_id = backticked(row[0])
        sid = backticked(row[1])
        low, high = row[3].split("〜")
        expected.setdefault(map_id, []).append((sid, int(row[2]), int(low), int(high)))
    assert expected["greenwood"][:2] == [("kokedama", 30, 2, 5), ("hane_nezumi", 25, 3, 6)]
    for map_id in ("greenwood", "fresh_forest"):
        spawns = read_json(DATA / "maps" / map_id / "map.json")["spawns"]
        actual = [
            (entry["species_id"], entry["weight"], entry["min_level"], entry["max_level"])
            for entry in spawns
            if entry["species_id"] in SPECIES_IDS
        ]
        assert actual == [item for item in expected[map_id]], map_id
        base = [entry["species_id"] for entry in spawns if entry["species_id"] not in SPECIES_IDS]
        assert base == ["slime", "ghost"]


# {
#   責務: [test_field_behaviour_and_rewards_match_design: 地図での動き、お金、落とす物が設計書の表どおりであることを検査します]
#   処理: [1: 設計書の動きと報酬の表を読む  2: field_ai_weights、gold、drops と比べる]
#   引数: []
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
def test_field_behaviour_and_rewards_match_design():
    gold = read_json(DATA / "items" / "drops.json")["gold"]
    tables = read_json(DATA / "items" / "drops.json")["tables"]
    for row in design_rows("地図での動きと報酬"):
        sid = backticked(row[0])
        species = read_json(DATA / "species" / sid / "species.json")
        assert species["field_ai_weights"] == {"random": int(row[1]), "chase": int(row[2]), "idle": int(row[3])}
        assert gold[sid] == int(row[4])
        # 落とす物は1種以上で、設計書の既存ドロップがすべて保持されていること（生態素材の追加を許容）。
        expected_drops = [
            {"item_id": item, "chance": int(chance) / 100} for item, chance in re.findall(r"`([a-z_]+)`（(\d+)%）", row[5])
        ]
        actual_pairs = [{"item_id": entry["item_id"], "chance": entry["chance"]} for entry in tables[sid]]
        assert expected_drops and all(drop in actual_pairs for drop in expected_drops)


# {
#   責務: [test_monster_book_labels_cover_new_families_and_elements: 図鑑の系統と属性の表示名に新しい種類があることを検査します]
#   処理: [1: monster_book_view.gd の FAMILY_LABELS と ELEMENT_LABELS を文字列で探す  2: 3種の系統と水・土の表示名を確かめる]
#   引数: []
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
def test_monster_book_labels_cover_new_families_and_elements():
    text = (ROOT / "gdscript" / "ui" / "monster_book_view.gd").read_text(encoding="utf-8")
    for key, label in (("plant", "植物"), ("beast", "動物"), ("fire", "炎")):
        assert f'"{key}": "{label}"' in text
    for key, label in (("water", "水"), ("earth", "土"), ("thunder", "雷"), ("wind", "風"), ("ice", "氷")):
        assert f'"{key}": "{label}"' in text


# {
#   責務: [test_readme_lists_new_species: README の種族一覧に3種が載っていることを検査します]
#   処理: [1: README を読む  2: 3種のIDと名前が含まれるか確かめる]
#   引数: []
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
def test_readme_lists_new_species():
    text = (ROOT / "README.md").read_text(encoding="utf-8")
    for sid in SPECIES_IDS:
        assert f"`{sid}`" in text


# {
#   責務: [test_generator_output_matches_new_species_and_spawns: サンプル生成器の出力が3種の4ファイルと2つの地図のspawnsを正規データと完全に一致させることを検査します]
#   処理: [1: 生成器を一時フォルダへ向けて実行する  2: 3種のspecies・stats・skills・plusを正規データと比べる  3: greenwood・fresh_forestのspawnsを比べる]
#   引数: [
#     tmp_path: 生成器の出力先にする一時フォルダ（Path）
#   ]
#   戻り値: [result: なし（None）。差分があれば失敗します]
# }
def test_generator_output_matches_new_species_and_spawns(tmp_path: Path) -> None:
    spec = importlib.util.spec_from_file_location(
        "kadoka_forest_generator", ROOT / "tools" / "sample-data" / "script" / "_generate_sample_data_impl.py"
    )
    generator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(generator)
    generator.DATA = tmp_path / "generated"
    # 正規data/は変更せず、一時フォルダへ出力された内容だけを比べます。
    generator.main()
    for sid in SPECIES_IDS:
        for name in ("species.json", "stats.json", "skills.json", "plus.json"):
            expected = json.loads((DATA / "species" / sid / name).read_text(encoding="utf-8"))
            generated = json.loads((generator.DATA / "species" / sid / name).read_text(encoding="utf-8"))
            assert generated == expected, (sid, name)
    for map_id in ("greenwood", "fresh_forest"):
        expected = json.loads((DATA / "maps" / map_id / "map.json").read_text(encoding="utf-8"))["spawns"]
        generated = json.loads((generator.DATA / "maps" / map_id / "map.json").read_text(encoding="utf-8"))["spawns"]
        assert generated == expected, map_id


# {
#   責務: [test_generator_status_powders_match_official_skills: 生成器の毒・まひ・ねむりの特技定義が正規のskills.jsonと同じか検査します]
#   処理: [1: 生成器のSKILLSから3件を取り出す  2: 正規data/skills/skills.jsonの同じIDの定義と完全一致するか確かめる]
#   引数: []
#   戻り値: [result: なし（None）。不一致はassertで報告します]
# }
def test_generator_status_powders_match_official_skills():
    generator = load_generator()
    official = {skill["id"]: skill for skill in read_json(DATA / "skills" / "skills.json")["skills"]}
    generated = {skill["id"]: skill for skill in generator.SKILLS}
    for sid in ("paralysis_needle", "sleep_powder", "poison_powder"):
        assert sid in generated, sid
        assert generated[sid] == official[sid], sid


# {
#   責務: [test_generator_learnsets_reference_defined_skills: 生成器の種族データが覚える特技とPlus専用特技が、すべて生成器のSKILLSにあるか検査します]
#   処理: [1: SPECIESの各種族の学習特技とplus_skillを集める  2: 生成器のSKILLSのIDに含まれるか確かめる]
#   引数: []
#   戻り値: [result: なし（None）。欠落はassertで報告します]
# }
def test_generator_learnsets_reference_defined_skills():
    generator = load_generator()
    defined = {skill["id"] for skill in generator.SKILLS}
    for sid, config in generator.SPECIES.items():
        used = {skill for _level, skill in config["skills"]} | {config["plus_skill"]}
        assert used <= defined, (sid, sorted(used - defined))


# {
#   責務: [load_generator: 生成器のスクリプトを一時的なモジュールとして読み込みます（正規data/は書き換えません）]
#   処理: [1: 生成器のパスからモジュール仕様を作る  2: モジュールを実行して返す]
#   引数: []
#   戻り値: [result: 生成器モジュール（module）]
# }
def load_generator():
    spec = importlib.util.spec_from_file_location(
        "kadoka_forest_generator_skills", ROOT / "tools" / "sample-data" / "script" / "_generate_sample_data_impl.py"
    )
    generator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(generator)
    return generator
