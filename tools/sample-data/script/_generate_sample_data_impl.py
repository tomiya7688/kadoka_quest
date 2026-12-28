"""同梱サンプルJSONを生成します。既定では無いファイルだけを作り、既存ファイルは変えません。"""
# {
#   責務: [_generate_sample_data_impl: 種族・能力値・習得・地形・マップのサンプルJSONを、DATA以下へ作成または確認します]
#   フィールド: []
# }

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
STATS = ("attack", "defense", "speed", "magic", "hp", "mp")


# {
#   責務: [write: 指定JSONをUTF-8・インデント付きで保存し、親ディレクトリを作成します]
#   処理: [1: 指定JSONをUTF-8・インデント付きで保存し、親ディレクトリを作成します]
#   引数: [
#     path: パス（Path）
#     value: JSONオブジェクトとして保存するサンプル定義（dict）
#   ]
#   戻り値: [result: なし（None）。状態更新や検証は処理内で行う]
# }
def write(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        json.dump(value, handle, ensure_ascii=False, indent=2)
        handle.write("\n")


# {
#   責務: [level_table: Lv1とLv100の能力値を線形補間し、Lv1〜100の明示的な能力表を生成します]
#   処理: [1: Lv1とLv100の能力値を線形補間し、Lv1〜100の明示的な能力表を生成します]
#   引数: [
#     base: STATS順に並べたLv1の初期能力値（list[int]）
#     final: STATS順に並べたLv100の到達能力値（list[int]）
#   ]
#   戻り値: [result: 処理結果（dict[str, dict[str, int]]）]
# }
def level_table(base: list[int], final: list[int]) -> dict[str, dict[str, int]]:
    result: dict[str, dict[str, int]] = {}
    for level in range(1, 101):
        ratio = (level - 1) / 99
        result[str(level)] = {key: round(start + (end - start) * ratio) for key, start, end in zip(STATS, base, final)}
    return result


# {
#   責務: [plus_stages: 種族の強化対象から＋1〜＋10の選択肢と前提選択の連鎖を生成します]
#   処理: [1: 種族の強化対象から＋1〜＋10の選択肢と前提選択の連鎖を生成します]
#   引数: [
#     species_id: 種族・識別子（str）
#     focus: ＋選択で加算対象にする二つの能力名（tuple[str, str]）
#     skill_id: 専用強化の段階で習得するスキルID（str）
#   ]
#   戻り値: [result: stages（list[dict]）]
# }
def plus_stages(species_id: str, focus: tuple[str, str], skill_id: str) -> list[dict]:
    first, second = focus
    stages = []
    previous_paths = {"a": None, "b": None, "c": None}
    for stage in range(1, 11):
        options = [
            {
                "id": f"{species_id}_plus_{stage}_{first}",
                "label": f"{first} +{12 + stage * 3}",
                "kind": "stat_add",
                "stat": first,
                "value": 12 + stage * 3,
            },
            {
                "id": f"{species_id}_plus_{stage}_{second}",
                "label": f"{second} +{10 + stage * 3}",
                "kind": "stat_add",
                "stat": second,
                "value": 10 + stage * 3,
            },
            {
                "id": f"{species_id}_plus_{stage}_special",
                "label": f"専用強化 {stage}",
                "kind": "skill" if stage in {4, 7, 10} else "stat_multiplier",
                "skill_id": skill_id,
                "stat": "speed",
                "value": 1.04,
            },
        ]
        for index, key in enumerate(("a", "b", "c")):
            if stage > 1:
                options[index]["requires_any"] = [previous_paths[key]]
            previous_paths[key] = options[index]["id"]
        stages.append({"stage": stage, "options": options})
    return stages


SPECIES = {
    "hero": {
        "name": "主人公",
        "description": "平均的に高い能力とメンタル系無効を持つ人間。全体攻撃は持たない。",
        "family": "human",
        "color": "#F4D35E",
        "symbol": "H",
        "base": [18, 17, 16, 14, 52, 24],
        "final": [390, 370, 345, 310, 820, 430],
        "ai": "normal",
        "skills": [
            (1, "attack"),
            (3, "defend"),
            (8, "focus"),
            (14, "healy"),
            (22, "counter"),
            (30, "protect"),
            (42, "cheer"),
            (60, "spirit_recover"),
        ],
        "resistances": {"mental": "immune"},
        "focus": ("attack", "hp"),
        "plus_skill": "attack",
        "scoutable": False,
        "xp_curve": "normal",
    },
    "slime": {
        "name": "スライム",
        "description": "癖が少なく安定した標準的なスライム。",
        "family": "slime",
        "color": "#42A5F5",
        "symbol": "S",
        "base": [11, 10, 12, 9, 36, 19],
        "final": [285, 275, 300, 250, 650, 390],
        "ai": "normal",
        "skills": [
            (1, "attack"),
            (3, "defend"),
            (7, "body_bash"),
            (12, "heavy_strike"),
            (18, "small_heal"),
            (25, "ice_shard"),
            (32, "baishiru"),
        ],
        "resistances": {"ice": "strong", "fire": "weak"},
        "field_ai_weights": {"random": 70, "chase": 25, "idle": 5},
        "focus": ("hp", "defense"),
        "plus_skill": "body_bash",
        "scoutable": True,
        "xp_curve": "normal",
    },
    "ball_slime": {
        "name": "ボールスライム",
        "description": "能力値は低めだが素早く器用。最初の相棒で、所有ゼロなら再獲得できる。",
        "family": "slime",
        "color": "#F28C28",
        "symbol": "B",
        "base": [9, 8, 17, 10, 31, 24],
        "final": [245, 225, 390, 275, 570, 455],
        "ai": "support",
        "skills": [(1, "attack"), (2, "roll"), (4, "defend"), (8, "piora"), (14, "small_heal"), (24, "weaken")],
        "resistances": {"wind": "strong"},
        "focus": ("speed", "magic"),
        "plus_skill": "small_heal",
        "scoutable": False,
        "reacquire": "home_from_start",
        "xp_curve": "easy",
    },
    "metal_slime": {
        "name": "メタルスライム",
        "description": "高防御・低HP。雷以外の魔法に強いが、毒以外の状態異常に弱い。",
        "family": "slime",
        "color": "#AAB4BE",
        "symbol": "M",
        "base": [10, 30, 18, 13, 13, 22],
        "final": [285, 690, 430, 350, 230, 430],
        "ai": "normal",
        "skills": [(1, "attack"), (1, "defend"), (5, "fluid_defense"), (9, "poke"), (16, "piora"), (35, "metal_burst")],
        "resistances": {
            "fire": "strong",
            "ice": "strong",
            "wind": "strong",
            "light": "strong",
            "dark": "strong",
            "thunder": "normal",
            "poison": "normal",
            "mental": "weak",
            "paralysis": "weak",
        },
        "focus": ("defense", "speed"),
        "plus_skill": "metal_burst",
        "scoutable": True,
        "xp_curve": "hard",
        "field_ai_weights": {"random": 85, "chase": 5, "idle": 10},
        "experience_reward": {"base": 300, "per_level": 35, "squared_divisor": 10},
        "flee_rates": {"normal": 0.15, "metal_area": 0.60},
        "status_resistances": {"bleeding": "immune", "poison": "immune"},
    },
    "ghost": {
        "name": "ふつうのおばけ",
        "description": "防御と光に弱いが、回避とMP妨害に優れる通常のおばけ。",
        "family": "ghost",
        "color": "#B39DDB",
        "symbol": "G",
        "base": [8, 6, 14, 16, 33, 31],
        "final": [230, 180, 350, 390, 590, 560],
        "ai": "trickster",
        "skills": [(1, "attack"), (3, "vanish"), (7, "avoid_light"), (13, "possess"), (22, "defend")],
        "resistances": {"light": "weak", "dark": "strong", "mental": "strong"},
        "field_ai_weights": {"random": 40, "chase": 50, "idle": 10},
        "status_resistances": {"bleeding": "immune", "poison": "immune"},
        "focus": ("magic", "speed"),
        "plus_skill": "possess",
        "scoutable": True,
        "xp_curve": "normal",
    },
    "maru": {
        "name": "まる",
        "description": "戦闘ではかなり抜けている丸いおばけ。変な物を拾う探索要員。",
        "family": "round_ghost",
        "color": "#F6F2E8",
        "symbol": "○",
        "base": [5, 4, 11, 6, 48, 42],
        "final": [155, 125, 285, 175, 780, 680],
        "ai": "maru",
        "status_resistances": {"bleeding": "immune", "poison": "immune"},
        "skills": [(1, "attack"), (1, "pick_up_maru"), (5, "vanish"), (18, "possess")],
        "resistances": {"light": "weak", "mental": "strong"},
        "focus": ("hp", "mp"),
        "plus_skill": "pick_up_maru",
        "scoutable": False,
        "reacquire": "ghost_home_password",
        "xp_curve": "very_easy",
        "defeat": "まるはつかれて動けなくなった。",
        "portrait_path": "characters/maru/portrait.png",
        "field_sprite_path": "characters/maru/field.png",
        "field_sprites": {
            direction: f"characters/maru/field_{direction}.png" for direction in ("front", "right", "left", "back")
        },
    },
    "kadoka": {
        "name": "かどか",
        "description": "みかんをよく拾い、まれに柿を持ってくる丸いおばけ。",
        "family": "round_ghost",
        "color": "#D9F0FF",
        "symbol": "K",
        "base": [6, 4, 12, 7, 47, 43],
        "final": [170, 130, 300, 185, 760, 700],
        "ai": "kadoka",
        "status_resistances": {"bleeding": "immune", "poison": "immune"},
        "skills": [(1, "attack"), (1, "pick_up_kadoka"), (5, "vanish"), (18, "possess")],
        "resistances": {"light": "weak", "mental": "strong"},
        "focus": ("mp", "hp"),
        "plus_skill": "pick_up_kadoka",
        "scoutable": False,
        "reacquire": "ghost_home_password",
        "xp_curve": "very_easy",
        "defeat": "かどかは疲れてしまった。",
        "portrait_path": "characters/kadoka/portrait.png",
        "field_sprite_path": "characters/kadoka/field.png",
        "field_sprites": {
            direction: f"characters/kadoka/field_{direction}.png" for direction in ("front", "right", "left", "back")
        },
    },
    "dice_slime": {
        "name": "サイコロスライム",
        "description": "高水準だがサイコロ依存が強い、物語クリア後の特別なスライム。",
        "family": "slime",
        "color": "#F7F7F7",
        "symbol": "⚄",
        "base": [14, 14, 15, 13, 43, 24],
        "final": [365, 350, 375, 340, 735, 450],
        "ai": "dice",
        "skills": [(1, "attack"), (1, "defend"), (2, "roll"), (8, "piora"), (14, "dice_strike"), (34, "dice_magic")],
        "resistances": {"mental": "normal"},
        "focus": ("attack", "speed"),
        "plus_skill": "dice_strike",
        "scoutable": False,
        "reacquire": "home_after_story",
        "xp_curve": "normal",
        "defeat": "サイコロスライムは目を回してしまった。",
    },
    "kokedama": {
        "name": "こけだま",
        "description": "固いこけに包まれた植物の敵で、動きは遅いが守りを固めて粘る。",
        "family": "plant",
        "color": "#7CB342",
        "symbol": "K",
        "base": [9, 13, 6, 8, 40, 20],
        "final": [230, 330, 150, 210, 720, 380],
        "ai": "support",
        "skills": [
            (1, "attack"),
            (1, "defend"),
            (4, "poison_powder"),
            (6, "body_bash"),
            (7, "sleep_powder"),
            (12, "small_heal"),
            (20, "heavy_strike"),
            (30, "baishiru"),
        ],
        "resistances": {"fire": "weak", "water": "strong", "earth": "strong"},
        "field_ai_weights": {"random": 35, "chase": 10, "idle": 55},
        "focus": ("hp", "defense"),
        "plus_skill": "defend",
        "scoutable": True,
        "xp_curve": "normal",
    },
    "hane_nezumi": {
        "name": "はねネズミ",
        "description": "跳ねまわる小さなネズミの敵で、素早く攻めてくるがもろい。",
        "family": "beast",
        "color": "#8D6E63",
        "symbol": "N",
        "base": [10, 7, 19, 8, 27, 22],
        "final": [250, 190, 430, 210, 520, 400],
        "ai": "normal",
        "skills": [(1, "attack"), (1, "poke"), (4, "roll"), (8, "piora"), (16, "weaken"), (26, "heavy_strike")],
        "resistances": {"thunder": "weak", "wind": "strong"},
        "field_ai_weights": {"random": 85, "chase": 10, "idle": 5},
        "focus": ("speed", "attack"),
        "plus_skill": "roll",
        "scoutable": True,
        "xp_curve": "normal",
    },
    "hidaneko": {
        "name": "ひだねこ",
        "description": "火の気をまとった猫の敵で、攻めが強いが守りはもろい。",
        "family": "fire",
        "color": "#FF7043",
        "symbol": "H",
        "base": [11, 7, 16, 10, 31, 24],
        "final": [260, 200, 360, 200, 580, 400],
        "ai": "normal",
        "skills": [(1, "attack"), (5, "fireball"), (9, "focus"), (13, "body_bash"), (20, "piora"), (28, "baishiru")],
        "resistances": {"water": "weak", "fire": "strong"},
        "field_ai_weights": {"random": 45, "chase": 50, "idle": 5},
        "focus": ("attack", "magic"),
        "plus_skill": "fireball",
        "scoutable": True,
        "xp_curve": "normal",
    },
    "kusakaburi": {
        "name": "くさかぶり",
        "description": "頭に草を生やし、土から顔だけ出した植物の敵で、しびれ針で仲間の動きを鈍らせる。",
        "family": "plant",
        "color": "#558B2F",
        "symbol": "G",
        "base": [12, 10, 9, 10, 34, 24],
        "final": [240, 250, 220, 250, 620, 440],
        "ai": "trickster",
        "skills": [
            (1, "attack"),
            (5, "paralysis_needle"),
            (9, "defend"),
            (12, "sleep_powder"),
            (18, "small_heal"),
            (28, "heavy_strike"),
        ],
        "resistances": {"fire": "weak", "water": "strong"},
        "field_ai_weights": {"random": 15, "chase": 15, "idle": 70},
        "focus": ("hp", "magic"),
        "plus_skill": "paralysis_needle",
        "scoutable": True,
        "xp_curve": "normal",
    },
    "tsunomame": {
        "name": "つのまめ",
        "description": "豆の体に角が1本ある植物の敵で、力をためてから前のめりに突進してくる。",
        "family": "plant",
        "color": "#9CCC65",
        "symbol": "T",
        "base": [13, 7, 11, 6, 25, 16],
        "final": [300, 190, 270, 150, 480, 300],
        "ai": "normal",
        "skills": [
            (1, "attack"),
            (3, "focus"),
            (5, "body_bash"),
            (14, "roll"),
            (20, "heavy_strike"),
            (30, "baishiru"),
        ],
        "resistances": {"ice": "weak", "earth": "strong"},
        "field_ai_weights": {"random": 30, "chase": 65, "idle": 5},
        "focus": ("attack", "speed"),
        "plus_skill": "body_bash",
        "scoutable": True,
        "xp_curve": "normal",
    },
}


SKILLS = [
    {"id": "attack", "display_name": "こうげき", "kind": "physical", "power": 1.0, "mp_cost": 0},
    {"id": "defend", "display_name": "ぼうぎょ", "kind": "defend", "damage_multiplier": 0.5, "mp_cost": 0},
    {"id": "body_bash", "display_name": "たいあたり", "kind": "physical", "power": 1.2, "mp_cost": 3},
    {"id": "roll", "display_name": "ころがる", "kind": "physical", "power": 1.1, "mp_cost": 2},
    {"id": "small_heal", "display_name": "小回復", "kind": "heal", "heal_ratio": 0.22, "mp_cost": 6},
    {"id": "weaken", "display_name": "ちからぬき", "kind": "magic", "power": 0.55, "element": "mental", "mp_cost": 5},
    {"id": "piora", "display_name": "ピオラ", "kind": "buff", "speed_multiplier": 1.5, "duration": [3, 6], "mp_cost": 5},
    {
        "id": "fluid_defense",
        "display_name": "流体防御",
        "kind": "evade",
        "physical": True,
        "lock_physical_next_turn": True,
        "mp_cost": 4,
    },
    {"id": "poke", "display_name": "つつく", "kind": "physical", "power": 0.8, "critical_multiplier": 2.0, "mp_cost": 1},
    {
        "id": "metal_burst",
        "display_name": "メタルバースト",
        "kind": "magic",
        "power": 2.0,
        "element": "metal",
        "self_damage_ratio": 0.1,
        "mp_cost": 18,
    },
    {"id": "avoid_light", "display_name": "光を避ける", "kind": "evade", "element": "light", "mp_cost": 3},
    {"id": "vanish", "display_name": "見えなくなる", "kind": "evade", "physical": True, "mp_cost": 4},
    {
        "id": "possess",
        "display_name": "とりつく",
        "kind": "drain_mp",
        "power": 0.25,
        "mp_power": 0.14,
        "element": "mental",
        "mp_cost": 5,
    },
    {
        "id": "mana_drain",
        "display_name": "魔力を吸う",
        "kind": "drain_mp",
        "power": 0.05,
        "mp_power": 0.35,
        "element": "mental",
        "mp_cost": 8,
    },
    {
        "id": "pick_up_maru",
        "display_name": "変なものを拾う",
        "kind": "field",
        "field_only": True,
        "loot_table": "maru_junk",
        "mp_cost": 5,
    },
    {
        "id": "pick_up_kadoka",
        "display_name": "ものを拾う",
        "kind": "field",
        "field_only": True,
        "loot_table": "kadoka_fruit",
        "mp_cost": 5,
    },
    {
        "id": "dice_strike",
        "display_name": "サイコロパンチ",
        "kind": "random",
        "roll_kind": "physical",
        "power": 1.0,
        "mp_cost": 6,
    },
    {
        "id": "dice_magic",
        "display_name": "サイコロ魔法",
        "kind": "random",
        "roll_kind": "magic",
        "element": "arcane",
        "power": 1.0,
        "mp_cost": 12,
    },
    {"id": "focus", "display_name": "ためる", "kind": "buff", "target": "self", "attack_multiplier": 1.5, "mp_cost": 2},
    {"id": "healy", "display_name": "ヒアリー", "kind": "heal", "heal_ratio": 0.1, "mp_cost": 5},
    {
        "id": "counter",
        "display_name": "反撃のかまえ",
        "kind": "defend",
        "damage_multiplier": 0.75,
        "counter": True,
        "mp_cost": 3,
    },
    {
        "id": "protect",
        "display_name": "かばう",
        "kind": "defend",
        "damage_multiplier": 0.75,
        "protect_ally": True,
        "mp_cost": 3,
    },
    {"id": "cheer", "display_name": "おうえん", "kind": "buff", "attack_multiplier": 1.2, "mp_cost": 3},
    {
        "id": "spirit_recover",
        "display_name": "きあいでなおす",
        "kind": "heal",
        "heal_ratio": 0.03,
        "status_cure_chance": 0.03,
        "mp_cost": 4,
    },
    {"id": "baishiru", "display_name": "バイシル", "kind": "buff", "attack_multiplier": 1.3, "mp_cost": 5},
    {"id": "heavy_strike", "display_name": "強打", "kind": "physical", "power": 1.45, "mp_cost": 5},
    {"id": "fireball", "display_name": "小火球", "kind": "magic", "power": 0.75, "element": "fire", "mp_cost": 5},
    {"id": "ice_shard", "display_name": "小氷弾", "kind": "magic", "power": 0.75, "element": "ice", "mp_cost": 5},
    {"id": "thunder_bolt", "display_name": "小雷撃", "kind": "magic", "power": 0.75, "element": "thunder", "mp_cost": 5},
    {
        "id": "paralysis_needle",
        "display_name": "しびれ針",
        "kind": "physical",
        "power": 0.7,
        "mp_cost": 3,
        "status_effect": {"id": "paralysis", "display_name": "まひ", "chance": 0.25},
    },
    {
        "id": "sleep_powder",
        "display_name": "ねむりごな",
        "kind": "status",
        "mp_cost": 4,
        "status_effect": {"id": "sleep", "display_name": "眠り", "chance": 0.6},
    },
    {
        "id": "poison_powder",
        "display_name": "どくのこな",
        "kind": "status",
        "mp_cost": 3,
        "status_effect": {"id": "poison", "display_name": "毒", "chance": 0.7},
    },
]


EQUIPMENT = [
    {
        "id": "ken",
        "display_name": "けん",
        "category": "sword",
        "description": "通常攻撃を1.5倍で判定。",
        "stat_multipliers": {"speed": 0.8},
        "skill_modifiers": {"attack": {"power_multiplier": 1.5}},
    },
    {
        "id": "light_cloth",
        "display_name": "かるい服",
        "category": "clothes",
        "description": "軽い防具。",
        "stat_multipliers": {"defense": 1.15, "speed": 0.92},
    },
    {
        "id": "wood_staff",
        "display_name": "木の杖",
        "category": "staff",
        "description": "魔法を少し強める。",
        "stat_multipliers": {"magic": 1.2, "speed": 0.9},
    },
    {
        "id": "metal_claw",
        "display_name": "メタル爪",
        "category": "sword",
        "description": "メタル狩り用の固定追加ダメージ。",
        "stat_multipliers": {"attack": 1.05, "speed": 0.88},
        "fixed_bonus_damage": 3,
    },
    {
        "id": "heavy_weight",
        "display_name": "重り",
        "category": "sword",
        "description": "強力だがとても遅くなる。",
        "stat_multipliers": {"attack": 1.35, "speed": 0.55},
    },
    {
        "id": "light_ward",
        "display_name": "光よけの布",
        "category": "clothes",
        "description": "光への弱点を補う。",
        "stat_multipliers": {"speed": 0.88},
        "resistance_steps": {"light": 1},
    },
]


BLOCKS = [
    {
        "id": "grass",
        "display_name": "草地",
        "player_walkable": True,
        "enemy_spawnable": True,
        "enemy_walkable": True,
        "appearance": {"type": "color", "value": "#4A8A45"},
    },
    {
        "id": "path",
        "display_name": "道",
        "player_walkable": True,
        "enemy_spawnable": False,
        "enemy_walkable": True,
        "appearance": {"type": "color", "value": "#C8B27D"},
    },
    {
        "id": "forest",
        "display_name": "深い森",
        "player_walkable": False,
        "enemy_spawnable": True,
        "enemy_walkable": True,
        "appearance": {"type": "color", "value": "#1F5D32"},
    },
    {
        "id": "water",
        "display_name": "水",
        "player_walkable": False,
        "enemy_spawnable": False,
        "enemy_walkable": False,
        "appearance": {"type": "color", "value": "#2878B5"},
    },
    {
        "id": "wall",
        "display_name": "岩壁",
        "player_walkable": False,
        "enemy_spawnable": False,
        "enemy_walkable": False,
        "appearance": {"type": "color", "value": "#4A4A4A"},
    },
    {
        "id": "safe",
        "display_name": "安全地帯",
        "player_walkable": True,
        "enemy_spawnable": False,
        "enemy_walkable": False,
        "appearance": {"type": "color", "value": "#6FA876"},
    },
    {
        "id": "town",
        "display_name": "街の石畳",
        "player_walkable": True,
        "enemy_spawnable": False,
        "enemy_walkable": False,
        "appearance": {"type": "color", "value": "#C7BDA5"},
    },
    {
        "id": "ranch_floor",
        "display_name": "牧場の床",
        "player_walkable": True,
        "enemy_spawnable": False,
        "enemy_walkable": False,
        "appearance": {"type": "color", "value": "#D8C18E"},
    },
    {
        "id": "fence",
        "display_name": "柵",
        "player_walkable": False,
        "enemy_spawnable": False,
        "enemy_walkable": False,
        "appearance": {"type": "color", "value": "#795548"},
    },
]


# {
#   責務: [bordered_tiles: 指定した地形で内部を埋め、外周を壁にしたタイル配列を生成します]
#   処理: [1: 指定した地形で内部を埋め、外周を壁にしたタイル配列を生成します]
#   引数: [
#     width: 幅（int）
#     height: 高さ（int）
#     fill: 外周以外を埋めるブロックID（str）
#   ]
#   戻り値: [result: tiles（list[list[str]]）]
# }
def bordered_tiles(width: int, height: int, fill: str = "grass") -> list[list[str]]:
    tiles = [[fill for _ in range(width)] for _ in range(height)]
    for x in range(width):
        tiles[0][x] = tiles[height - 1][x] = "wall"
    for y in range(height):
        tiles[y][0] = tiles[y][width - 1] = "wall"
    return tiles


# {
#   責務: [make_starting_town: 教会・牧場・はじまりの森への入口を持つ、はじまりの街のサンプルマップを生成します]
#   処理: [1: 教会・牧場・はじまりの森への入口を持つ、はじまりの街のサンプルマップを生成します]
#   引数: []
#   戻り値: [result: starting・townを構築するための結果（dict）]
# }
def make_starting_town() -> dict:
    width, height = 36, 24
    tiles = bordered_tiles(width, height, "town")
    for y in range(13, 16):
        for x in range(width):
            tiles[y][x] = "path"
    for y in range(9, 16):
        for x in range(17, 20):
            tiles[y][x] = "path"
    for y in range(4, 9):
        for x in range(14, 23):
            tiles[y][x] = "wall"
    tiles[9][18] = "path"
    for y in range(4, 10):
        for x in range(4, 13):
            tiles[y][x] = "fence"
    tiles[10][8] = "path"
    return {
        "schema_version": 1,
        "id": "starting_town",
        "display_name": "はじまりの街",
        "width": width,
        "height": height,
        "tile_size": 32,
        "start": {"x": 18, "y": 14},
        "tiles": tiles,
        "spawns": [],
        "events": [
            {
                "id": "starting_town_sign",
                "x": 25,
                "y": 14,
                "type": "message",
                "blocking": True,
                "text": "東へ進むとはじまりの森。",
            },
            {
                "id": "starting_town_church",
                "x": 18,
                "y": 9,
                "type": "church",
                "text": "はじまりの街の教会。ここを復活地点にしました。",
                "revive": {"map_id": "starting_town", "x": 18, "y": 11, "name": "はじまりの街の教会"},
            },
            {
                "id": "ranch_sign",
                "x": 6,
                "y": 11,
                "type": "message",
                "blocking": True,
                "text": "モンスター牧場　個体管理とパーティ編成はこちら。",
            },
            {
                "id": "to_starting_ranch",
                "x": 8,
                "y": 10,
                "type": "transition",
                "activation": "interact",
                "text": "モンスター牧場へ入りました。",
                "target": {"map_id": "starting_ranch", "x": 14, "y": 17},
            },
            {
                "id": "to_starting_forest",
                "x": 35,
                "y": 14,
                "type": "transition",
                "target": {"map_id": "greenwood", "x": 1, "y": 6},
            },
        ],
    }


# {
#   責務: [make_starting_ranch: パーティ編集と個体管理の入口を持つ牧場のサンプルマップを生成します]
#   処理: [1: パーティ編集と個体管理の入口を持つ牧場のサンプルマップを生成します]
#   引数: []
#   戻り値: [result: starting・ranchを構築するための結果（dict）]
# }
def make_starting_ranch() -> dict:
    width, height = 28, 20
    tiles = bordered_tiles(width, height, "ranch_floor")
    tiles[19][14] = "path"
    for x in range(4, 24):
        tiles[8][x] = "fence"
    tiles[8][14] = "ranch_floor"
    for y in range(3, 8):
        for x in range(13, 16):
            tiles[y][x] = "path"
    tiles[5][14] = "fence"
    return {
        "schema_version": 1,
        "id": "starting_ranch",
        "display_name": "モンスター牧場",
        "width": width,
        "height": height,
        "tile_size": 32,
        "start": {"x": 14, "y": 17},
        "tiles": tiles,
        "spawns": [],
        "events": [
            {
                "id": "ranch_manager",
                "x": 14,
                "y": 5,
                "type": "open_manager",
                "blocking": True,
                "text": "牧場台帳を開きます。個体管理とパーティ編成ができます。",
            },
            {
                "id": "ranch_help",
                "x": 9,
                "y": 10,
                "type": "message",
                "text": "牧場台帳では所有モンスター、AI、現在パーティ、編成プリセットを管理できます。",
            },
            {
                "id": "leave_starting_ranch",
                "x": 14,
                "y": 19,
                "type": "transition",
                "target": {"map_id": "starting_town", "x": 8, "y": 11},
            },
        ],
    }


# {
#   責務: [make_starting_forest: スライムと通常おばけが出現する、はじまりの森のサンプルマップを生成します]
#   処理: [1: スライムと通常おばけが出現する、はじまりの森のサンプルマップを生成します]
#   引数: []
#   戻り値: [result: starting・forestを構築するための結果（dict）]
# }
def make_starting_forest() -> dict:
    width, height = 48, 32
    tiles = bordered_tiles(width, height)
    for y in range(5, 8):
        for x in range(width):
            tiles[y][x] = "path"
    tiles[6][width - 1] = "path"
    for y in range(6, 25):
        for x in range(25, 28):
            tiles[y][x] = "path"
    for y in range(13, 20):
        for x in range(34, 43):
            tiles[y][x] = "water"
    for y in range(20, 28):
        for x in range(4, 14):
            if (x + y) % 3:
                tiles[y][x] = "forest"
    for y in range(3, 6):
        for x in range(3, 9):
            tiles[y][x] = "safe"
    return {
        "schema_version": 1,
        "id": "greenwood",
        "display_name": "はじまりの森",
        "width": width,
        "height": height,
        "tile_size": 32,
        "start": {"x": 6, "y": 5},
        "tiles": tiles,
        "spawns": [
            {"species_id": "slime", "weight": 72, "min_level": 2, "max_level": 5},
            {"species_id": "ghost", "weight": 23, "min_level": 3, "max_level": 6},
            {"species_id": "kokedama", "weight": 30, "min_level": 2, "max_level": 5},
            {"species_id": "hane_nezumi", "weight": 25, "min_level": 3, "max_level": 6},
            {"species_id": "tsunomame", "weight": 20, "min_level": 3, "max_level": 6},
        ],
        "events": [
            {
                "id": "back_to_starting_town",
                "x": 0,
                "y": 6,
                "type": "transition",
                "target": {"map_id": "starting_town", "x": 34, "y": 14},
            },
            {"id": "forest_sign", "x": 8, "y": 6, "type": "message", "blocking": True, "text": "東へ進むと新緑の森。"},
            {
                "id": "orange_tree",
                "x": 30,
                "y": 7,
                "type": "message",
                "text": "みかんが実っている。",
                "then": {
                    "type": "give_item",
                    "item_id": "orange",
                    "quantity": 1,
                    "once": True,
                    "text": "みかんを1個手に入れた。",
                    "claimed_text": "もう実は残っていない。",
                },
            },
            {
                "id": "orange_grove",
                "x": 34,
                "y": 5,
                "type": "message",
                "text": "みかんがたくさん実っている。",
                "then": {
                    "type": "give_item",
                    "item_id": "orange",
                    "quantity": 3,
                    "once": True,
                    "text": "みかんを3個手に入れた。",
                    "claimed_text": "もう実は残っていない。",
                },
            },
            {
                "id": "treasure_chest_greenwood",
                "x": 20,
                "y": 6,
                "type": "message",
                "text": "宝箱がある。",
                "then": {
                    "type": "give_item",
                    "item_id": "orange",
                    "quantity": 1,
                    "once": True,
                    "text": "みかんを1個手に入れた。",
                    "claimed_text": "宝箱は空っぽだ。",
                },
            },
            {
                "id": "npc_gift_greenwood",
                "x": 24,
                "y": 7,
                "type": "message",
                "text": "そこの旅人さん、みかんをあげよう。",
                "then": {
                    "type": "give_item",
                    "item_id": "orange",
                    "quantity": 1,
                    "once": True,
                    "text": "みかんを1個手に入れた。",
                    "claimed_text": "もう渡せるものはないよ。",
                },
            },
            {
                "id": "to_fresh_forest",
                "x": 47,
                "y": 6,
                "type": "transition",
                "target": {"map_id": "fresh_forest", "x": 2, "y": 15},
            },
        ],
    }


# {
#   責務: [make_fresh_forest: 住処への岩・張り紙・村への出口を持つ新緑の森のサンプルマップを生成します]
#   処理: [1: 住処への岩・張り紙・村への出口を持つ新緑の森のサンプルマップを生成します]
#   引数: []
#   戻り値: [result: fresh・forestを構築するための結果（dict）]
# }
def make_fresh_forest() -> dict:
    width, height = 48, 32
    tiles = bordered_tiles(width, height)
    for y in range(14, 17):
        for x in range(width):
            tiles[y][x] = "path"
    for y in range(15, 27):
        for x in range(21, 24):
            tiles[y][x] = "path"
    for y in range(4, 12):
        for x in range(6, 15):
            if (x * 2 + y) % 4:
                tiles[y][x] = "forest"
    for y in range(20, 27):
        for x in range(31, 42):
            if (x + y) % 3:
                tiles[y][x] = "forest"
    for y in range(5, 10):
        for x in range(36, 43):
            tiles[y][x] = "water"
    tiles[27][22] = "wall"
    return {
        "schema_version": 1,
        "id": "fresh_forest",
        "display_name": "新緑の森",
        "width": width,
        "height": height,
        "tile_size": 32,
        "start": {"x": 2, "y": 15},
        "tiles": tiles,
        "spawns": [
            {"species_id": "slime", "weight": 48, "min_level": 5, "max_level": 9},
            {"species_id": "ghost", "weight": 42, "min_level": 6, "max_level": 10},
            {"species_id": "kokedama", "weight": 20, "min_level": 5, "max_level": 9},
            {"species_id": "hane_nezumi", "weight": 25, "min_level": 6, "max_level": 9},
            {"species_id": "hidaneko", "weight": 30, "min_level": 6, "max_level": 10},
            {"species_id": "tsunomame", "weight": 20, "min_level": 6, "max_level": 9},
            {"species_id": "kusakaburi", "weight": 25, "min_level": 7, "max_level": 10},
        ],
        "events": [
            {
                "id": "fresh_forest_sign",
                "x": 8,
                "y": 15,
                "type": "message",
                "blocking": True,
                "text": "東へ進むと第二の村、ロクター村。",
            },
            {
                "id": "ghost_home_note",
                "x": 20,
                "y": 26,
                "type": "message",
                "blocking": True,
                "text": "『まるへ　この岩から入るんだよ　かどか　へいわなすみか』",
            },
            {
                "id": "ghost_home_rock",
                "x": 22,
                "y": 27,
                "type": "transition",
                "activation": "interact",
                "blocking": True,
                "text": "岩を調べると、隠された入口からおばけの住処へ入った。",
                "target": {"map_id": "ghost_home", "x": 2, "y": 9},
            },
            {
                "id": "back_to_starting_forest",
                "x": 0,
                "y": 15,
                "type": "transition",
                "target": {"map_id": "greenwood", "x": 46, "y": 6},
            },
            {
                "id": "to_rokuta_village",
                "x": 47,
                "y": 15,
                "type": "transition",
                "target": {"map_id": "rokuta_village", "x": 2, "y": 12},
            },
        ],
    }


# {
#   責務: [make_rokuta_village: 教会と新緑の森への出口を持つロクター村のサンプルマップを生成します]
#   処理: [1: 教会と新緑の森への出口を持つロクター村のサンプルマップを生成します]
#   引数: []
#   戻り値: [result: rokuta・villageを構築するための結果（dict）]
# }
def make_rokuta_village() -> dict:
    width, height = 36, 24
    tiles = bordered_tiles(width, height, "safe")
    for y in range(11, 14):
        for x in range(width):
            tiles[y][x] = "path"
    for y in range(4, 20):
        for x in range(13, 16):
            tiles[y][x] = "path"
    for y in range(4, 8):
        for x in range(10, 19):
            tiles[y][x] = "wall"
    tiles[8][14] = "path"
    for y in range(5, 10):
        for x in range(25, 32):
            tiles[y][x] = "water"
    return {
        "schema_version": 1,
        "id": "rokuta_village",
        "display_name": "ロクター村",
        "width": width,
        "height": height,
        "tile_size": 32,
        "start": {"x": 2, "y": 12},
        "tiles": tiles,
        "spawns": [],
        "events": [
            {"id": "rokuta_sign", "x": 6, "y": 12, "type": "message", "blocking": True, "text": "第二の村　ロクター村"},
            {
                "id": "rokuta_church",
                "x": 14,
                "y": 8,
                "type": "church",
                "text": "ロクター教会。ここを復活地点にしました。",
                "revive": {"map_id": "rokuta_village", "x": 14, "y": 10, "name": "ロクター教会"},
            },
            {
                "id": "back_to_fresh_forest",
                "x": 0,
                "y": 12,
                "type": "transition",
                "target": {"map_id": "fresh_forest", "x": 46, "y": 15},
            },
        ],
    }


# {
#   責務: [make_ghost_home: 合言葉入力の泉と出入口を持つ、おばけの住処のサンプルマップを生成します]
#   処理: [1: 合言葉入力の泉と出入口を持つ、おばけの住処のサンプルマップを生成します]
#   引数: []
#   戻り値: [result: おばけ・homeを構築するための結果（dict）]
# }
def make_ghost_home() -> dict:
    width, height = 24, 18
    tiles = bordered_tiles(width, height, "safe")
    tiles[9][0] = "path"
    for y in range(3, 8):
        for x in range(15, 21):
            tiles[y][x] = "water"
    return {
        "schema_version": 1,
        "id": "ghost_home",
        "display_name": "おばけの住処",
        "width": width,
        "height": height,
        "tile_size": 32,
        "start": {"x": 2, "y": 9},
        "tiles": tiles,
        "spawns": [],
        "events": [
            {
                "id": "ghost_spring",
                "x": 17,
                "y": 7,
                "type": "password_spring",
                "text": "水の湧き場だ。7文字のあいことばを入力できる。",
            },
            {
                "id": "leave_ghost_home",
                "x": 0,
                "y": 9,
                "type": "transition",
                "target": {"map_id": "fresh_forest", "x": 22, "y": 26},
            },
        ],
    }


# {
#   責務: [build_documents: 同梱サンプルJSONの内容を、dataからの相対パスと保存値の順序つき辞書として組み立てます]
#   処理: [1: 共通カタログとマップを登録し、種族ごとに定義・Lv表・習得・＋選択を登録します。ファイルへは書きません]
#   引数: []
#   戻り値: [result: dataからの相対パス（/区切りのstr）から保存するJSON値（dict）への順序つき辞書（dict）]
# }
def build_documents() -> dict[str, dict]:
    documents: dict[str, dict] = {}
    documents["skills/skills.json"] = {"schema_version": 1, "skills": SKILLS}
    documents["equipment/equipment.json"] = {"schema_version": 1, "equipment": EQUIPMENT}
    for block in BLOCKS:
        documents[f"blocks/{block['id']}.json"] = {"schema_version": 1, **block}
    maps = (
        make_starting_town(),
        make_starting_ranch(),
        make_starting_forest(),
        make_fresh_forest(),
        make_rokuta_village(),
        make_ghost_home(),
    )
    for map_data in maps:
        documents[f"maps/{map_data['id']}/map.json"] = map_data

    for species_id, config in SPECIES.items():
        recruit = {"scoutable": config["scoutable"], "boss": False}
        if config.get("reacquire"):
            recruit["reacquire_rule"] = config["reacquire"]
            recruit["ownership_cap_for_reacquire"] = 1
        definition = {
            "schema_version": 1,
            "id": species_id,
            "display_name": config["name"],
            "description": config["description"],
            "family": config["family"],
            "appearance": {"type": "color", "value": config["color"], "symbol": config["symbol"]},
            "ai_profile": config["ai"],
            "experience_curve": config["xp_curve"],
            "recruit": recruit,
            "resistances": config["resistances"],
            "defeat_message": config.get("defeat"),
        }
        # 種族ごとの任意設定を保持し、再生成で逃走・経験値・出現AI・状態耐性を巻き戻しません。
        for key in ("field_ai_weights", "experience_reward", "flee_rates", "status_resistances"):
            if key in config:
                definition[key] = config[key]
        definition["portrait_path"] = config.get("portrait_path", f"characters/{species_id}/portrait.png")
        definition["field_sprite_path"] = config.get("field_sprite_path", f"characters/{species_id}/field.png")
        definition["field_sprites"] = config.get(
            "field_sprites",
            {direction: f"characters/{species_id}/field_{direction}.png" for direction in ("front", "right", "left", "back")},
        )
        folder = f"species/{species_id}"
        documents[f"{folder}/species.json"] = definition
        documents[f"{folder}/stats.json"] = {"schema_version": 1, "levels": level_table(config["base"], config["final"])}
        documents[f"{folder}/skills.json"] = {
            "schema_version": 1,
            "learnset": [{"level": level, "skill_id": skill} for level, skill in config["skills"]],
        }
        documents[f"{folder}/plus.json"] = {
            "schema_version": 1,
            "max_stage": 10,
            "stages": plus_stages(species_id, config["focus"], config["plus_skill"]),
        }
    return documents


# {
#   責務: [normalize_relative: コマンドラインで受けたdata相対パスの区切りを/に直します]
#   処理: [1: 区切りの\を/へ置き換えます]
#   引数: [
#     relative: 指定されたdata相対パス（str）
#   ]
#   戻り値: [result: /区切りのdata相対パス（str）]
# }
def normalize_relative(relative: str) -> str:
    return relative.replace("\\", "/")


# {
#   責務: [same_json_value: 2つのJSON値が中身まで同じかを、真偽値と数値を区別して判定します]
#   処理: [1: 真偽値はbool同士だけ一致とします。数値は1と1.0を同じとします。辞書と配列は中の値まで再帰的に比べ、その他は型と値を比べます]
#   引数: [
#     actual: dataから読んだJSON値（object）
#     expected: 生成器が作るJSON値（object）
#   ]
#   戻り値: [result: 中身まで同じならTrue、違えばFalse（bool）]
# }
def same_json_value(actual: object, expected: object) -> bool:
    if isinstance(actual, bool) or isinstance(expected, bool):
        return isinstance(actual, bool) and isinstance(expected, bool) and actual == expected
    if isinstance(actual, dict) and isinstance(expected, dict):
        return actual.keys() == expected.keys() and all(same_json_value(actual[key], expected[key]) for key in expected)
    if isinstance(actual, list) and isinstance(expected, list):
        return len(actual) == len(expected) and all(same_json_value(left, right) for left, right in zip(actual, expected))
    if isinstance(actual, (int, float)) and isinstance(expected, (int, float)):
        return actual == expected
    return type(actual) is type(expected) and actual == expected


# {
#   責務: [read_status: 1ファイルが生成器の値と一致するかを判定し、違いの種類を返します]
#   処理: [1: 無ければmissing、utf-8-sigで読めずJSONとして解釈できなければbroken、値が違えばdifferent、同じならsameを返します]
#   引数: [
#     path: 検査するファイルのパス（Path）
#     expected: 生成器が作るJSON値（dict）
#   ]
#   戻り値: [result: "missing"・"broken"・"different"・"same"のいずれか（str）]
# }
def read_status(path: Path, expected: dict) -> str:
    if not path.is_file():
        return "missing"
    try:
        actual = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return "broken"
    return "same" if same_json_value(actual, expected) else "different"


# {
#   責務: [create_missing: dataに無いサンプルJSONだけを作り、既にあるファイルは1バイトも変えません]
#   処理: [1: 各相対パスの存在を確かめ、無いものだけを書きます。作成数と飛ばし数を表示します]
#   引数: [
#     documents: 相対パスから保存するJSON値への順序つき辞書（dict）
#   ]
#   戻り値: [result: 終了コード（int）。常に0]
# }
def create_missing(documents: dict[str, dict]) -> int:
    created = 0
    skipped = 0
    for relative, value in documents.items():
        path = DATA / relative
        if path.exists():
            skipped += 1
            continue
        write(path, value)
        created += 1
    print(f"作成: {created}件、飛ばし（既存）: {skipped}件")
    return 0


# {
#   責務: [check_documents: 生成器の内容とdataの中身を比べ、無い・壊れている・値が違うファイルを一覧にします]
#   処理: [1: 各ファイルの状態を読み取り、違いを表示します。何も書きません]
#   引数: [
#     documents: 相対パスから保存するJSON値への順序つき辞書（dict）
#   ]
#   戻り値: [result: 終了コード（int）。違いが1件でもあれば1、無ければ0]
# }
def check_documents(documents: dict[str, dict]) -> int:
    labels = {"missing": "無い", "broken": "JSONが壊れている", "different": "値が違う"}
    differences = []
    for relative, value in documents.items():
        status = read_status(DATA / relative, value)
        if status != "same":
            differences.append((relative, status))
    for relative, status in differences:
        print(f"{labels[status]}: {relative}")
    print(f"違い: {len(differences)}件（確認: {len(documents)}件）")
    return 1 if differences else 0


# {
#   責務: [overwrite_documents: 指定されたdata相対パスのファイルだけを生成器の内容で書き直します]
#   処理: [1: 指定パスがすべて生成器の登録と一致するか確かめ、1つでも違えば何も書かず終えます。一致すれば指定分だけ書きます]
#   引数: [
#     documents: 相対パスから保存するJSON値への順序つき辞書（dict）
#     requested: コマンドラインで指定されたdata相対パスの一覧（list[str]）
#   ]
#   戻り値: [result: 終了コード（int）。0は成功、2は知らないパスがあり何も書かなかったこと]
# }
def overwrite_documents(documents: dict[str, dict], requested: list[str]) -> int:
    targets = [normalize_relative(relative) for relative in requested]
    unknown = [relative for relative in targets if relative not in documents]
    if unknown:
        for relative in unknown:
            print(f"知らないパスです（何も書きません）: {relative}", file=sys.stderr)
        return 2
    for relative in dict.fromkeys(targets):
        write(DATA / relative, documents[relative])
        print(f"書き直し: {relative}")
    return 0


# {
#   責務: [main: コマンドライン引数に従い、サンプルJSONを無いものだけ作るか、一覧にするか、指定分だけ書き直します]
#   処理: [1: 引数を解釈し、--checkなら一覧のみ、--overwriteなら指定分のみ、既定なら無いファイルだけを作ります]
#   引数: [
#     argv: コマンドライン引数（list[str] | None）。Noneは引数なしとして扱います
#   ]
#   戻り値: [result: 終了コード（int）。0は成功、1は--checkで違いあり、2は引数や指定パスの誤り]
# }
def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="サンプルデータの生成器。既定では無いファイルだけを作ります。")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="何も書かず、生成器と違うファイルを一覧にします")
    group.add_argument(
        "--overwrite",
        nargs="+",
        metavar="PATH",
        help="指定したdata相対パスのファイルだけを生成器の内容で書き直します",
    )
    args = parser.parse_args([] if argv is None else argv)
    documents = build_documents()
    if args.check:
        return check_documents(documents)
    if args.overwrite is not None:
        return overwrite_documents(documents, args.overwrite)
    return create_missing(documents)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
