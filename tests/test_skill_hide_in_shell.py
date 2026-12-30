"""殻にこもる（hide_in_shell）のデータ定義・Python正本での完全防御と次ターンペナルティのテスト。"""

# {
#   責務: [test_skill_hide_in_shell: hide_in_shellスキルの定義整合性とPython戦闘エンジンでの完全防御・ペナルティ解除を検証する]
#   フィールド: []
# }
from __future__ import annotations

import json
import random
from pathlib import Path
from types import SimpleNamespace

from kadoka_quest.core.battle import BattleEngine
from kadoka_quest.core.combatant import Combatant
from kadoka_quest.core.monster import MonsterRecord
from kadoka_quest.data.repository import GameRepository

ROOT = Path(__file__).resolve().parents[1]


# {
#   責務: [_make_combatant: テスト用の戦闘個体を組み立てる]
#   処理: [1: 指定能力値とスキル・耐性からCombatantを構築する]
#   引数: [
#     name: 個体表示名（str）
#     hp: 最大HP・現在HP（int）
#     mp: 最大MP・現在MP（int）
#     attack: 攻撃力（int）
#     magic: 魔力（int）
#     defense: 防御力（int）
#     speed: 素早さ（int）
#     skills: 所持スキル一覧（list[dict]）
#   ]
#   戻り値: [result: テスト用Combatant（Combatant）]
# }
def _make_combatant(
    name: str,
    *,
    hp: int = 120,
    mp: int = 20,
    attack: int = 30,
    magic: int = 30,
    defense: int = 10,
    speed: int = 20,
    skills: list[dict] | None = None,
) -> Combatant:
    record = MonsterRecord(
        monster={"id": name, "species_id": "test_species", "name": name, "level": 10},
        ai={},
    )
    return Combatant(
        record=record,
        stats={"hp": hp, "mp": mp, "attack": attack, "magic": magic, "defense": defense, "speed": speed},
        skills=skills or [],
        resistances={},
    )


# {
#   責務: [_make_engine: 乱数を固定したテスト用BattleEngineを組み立てる]
#   処理: [1: repositoryと味方・敵の戦闘個体リストを設定する]
#   引数: [
#     allies: 味方Combatant列（list[Combatant]）
#     enemies: 敵Combatant列（list[Combatant]）
#   ]
#   戻り値: [result: テスト用BattleEngine（BattleEngine）]
# }
def _make_engine(allies: list[Combatant], enemies: list[Combatant]) -> BattleEngine:
    repo = GameRepository(ROOT / "data")
    engine = BattleEngine(repo, [], [], rng=random.Random(42), learning_enabled=False)
    engine.allies = allies
    engine.enemies = enemies
    engine.data_loader = SimpleNamespace(species_definition=lambda _species_id: {})
    return engine


# {
#   責務: [_load_skill: data/skills/skills.jsonから指定IDのスキル定義を取得する]
#   処理: [1: skills.jsonを読み込みID一致の定義を返す]
#   引数: [skill_id: 取得するスキルID（str）]
#   戻り値: [result: スキル定義辞書（dict）]
# }
def _load_skill(skill_id: str) -> dict:
    doc = json.loads((ROOT / "data" / "skills" / "skills.json").read_text(encoding="utf-8"))
    return next(entry for entry in doc["skills"] if entry["id"] == skill_id)


# {
#   責務: [test_hide_in_shell_data_definition: data/skills/skills.jsonのhide_in_shell定義規約を確認する]
#   処理: [1: display_name・kind・damage_multiplier・full_guard・next_turn_penalty・非counter/protect_allyを検証する]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_hide_in_shell_data_definition() -> None:
    skill = _load_skill("hide_in_shell")
    assert skill["display_name"] == "殻にこもる"
    assert skill["kind"] == "defend"
    assert skill["damage_multiplier"] == 0.0
    assert skill["full_guard"] is True
    assert not skill.get("counter", False)
    assert not skill.get("protect_ally", False)
    assert skill["next_turn_penalty"] == {"attack_multiplier": 0.75, "speed_multiplier": 0.75}
    assert skill["mp_cost"] > 0


# {
#   責務: [test_hide_in_shell_blocks_physical_magic_and_breath_damage: 使用ターン中の単体物理・単体魔法・全体ブレスのダメージが0になることを確認する]
#   処理: [
#     1: 味方がhide_in_shellを使った同一ターン中に物理・魔法・全体ブレスを被弾させる
#     2: 味方HPが減らず、反撃・かばうも付与されないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_hide_in_shell_blocks_physical_magic_and_breath_damage() -> None:
    hide_in_shell = _load_skill("hide_in_shell")
    attack = _load_skill("attack")
    fireball = _load_skill("fireball")
    fire_breath = _load_skill("fire_breath")

    ally = _make_combatant("カメ", hp=100, mp=20, defense=10, speed=40, skills=[hide_in_shell, attack])
    enemy_phys = _make_combatant("ゴブリン", hp=100, mp=20, attack=40, speed=30, skills=[attack])
    enemy_mag = _make_combatant("メイジ", hp=100, mp=20, magic=40, speed=20, skills=[fireball])
    enemy_breath = _make_combatant("ドラゴン", hp=100, mp=20, magic=40, speed=10, skills=[fire_breath])
    engine = _make_engine([ally], [enemy_phys, enemy_mag, enemy_breath])

    # {
    #   責務: [choose: テスト用に使用可能スキル列の先頭を返す]
    #   処理: [1: usableの先頭要素を返す]
    #   引数: [
    #     _ai: AI状態（未使用）
    #     usable: 使用可能スキル列（list[dict]）
    #     _args: その他の状況引数
    #   ]
    #   戻り値: [result: 選択したスキル定義（dict）]
    # }
    def choose(_ai, usable, *_args):
        return usable[0]

    engine.inference = SimpleNamespace(choose=choose)
    engine.run_round()

    assert ally.hp == 100
    assert ally.mp == 20 - int(hide_in_shell["mp_cost"])
    assert not ally.counter_ready
    assert not ally.protect_ally
    assert not ally.full_guard
    # ラウンド終了後に次ターンペナルティが1ターンだけ有効化される
    assert ally.active_turn_penalty == {"attack_multiplier": 0.75, "speed_multiplier": 0.75}
    assert ally.next_turn_penalty is None


# {
#   責務: [test_hide_in_shell_penalty_applies_next_turn_and_clears_after: 次ターンのみステータスマイナス補正が適用され翌々ターンには解除されることを確認する]
#   処理: [
#     1: ラウンド1でhide_in_shellを使用する
#     2: ラウンド2で速度・攻撃ダメージが0.75倍補正されることを確認する
#     3: ラウンド3ではペナルティが解除され元の速度・攻撃力に戻ることを確認する
#   ]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_hide_in_shell_penalty_applies_next_turn_and_clears_after() -> None:
    hide_in_shell = _load_skill("hide_in_shell")
    attack = _load_skill("attack")

    ally = _make_combatant("カメ", hp=200, mp=20, attack=40, defense=10, speed=40, skills=[hide_in_shell, attack])
    enemy = _make_combatant("スライム", hp=500, mp=10, attack=1, defense=0, speed=10, skills=[attack])
    engine = _make_engine([ally], [enemy])

    script = [hide_in_shell, attack, attack]
    turn_idx = {"i": 0}

    # {
    #   責務: [choose: テスト用に台本順で行動スキルを返す]
    #   処理: [1: 複数候補がある時はscriptから順番に返し、単一なら先頭を返す]
    #   引数: [
    #     _ai: AI状態（未使用）
    #     usable: 使用可能スキル列（list[dict]）
    #     _args: その他の状況引数
    #   ]
    #   戻り値: [result: 選択したスキル定義（dict）]
    # }
    def choose(_ai, usable, *_args):
        if len(usable) > 1:
            chosen = script[turn_idx["i"]]
            turn_idx["i"] += 1
            return chosen
        return usable[0]

    engine.inference = SimpleNamespace(choose=choose)
    engine.rng = SimpleNamespace(
        shuffle=lambda _items: None,
        random=lambda: 0.99,
        uniform=lambda _a, _b: 1.0,
        randint=lambda a, _b: a,
    )

    # ラウンド1: 殻にこもる
    assert ally.speed == 40
    engine.run_round()
    assert ally.active_turn_penalty == {"attack_multiplier": 0.75, "speed_multiplier": 0.75}
    assert ally.speed == 30  # 40 * 0.75

    # ラウンド2: 攻撃力0.75倍で攻撃（40 * 0.75 = 30ダメージ）
    hp_before_r2 = enemy.hp
    engine.run_round()
    dealt_r2 = hp_before_r2 - enemy.hp
    assert dealt_r2 == 30
    assert ally.active_turn_penalty is None
    assert ally.speed == 40

    # ラウンド3: ペナルティ解除済み（40ダメージ）
    hp_before_r3 = enemy.hp
    engine.run_round()
    dealt_r3 = hp_before_r3 - enemy.hp
    assert dealt_r3 == 40
    assert ally.active_turn_penalty is None
    assert ally.next_turn_penalty is None


# {
#   責務: [test_defend_remains_different_from_hide_in_shell: 通常のぼうぎょは完全防御ではなく魔法ダメージを軽減しないことを確認する]
#   処理: [1: defend使用中の個体へfireballを当て、HPが減ることを確認する]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def test_defend_remains_different_from_hide_in_shell() -> None:
    defend = _load_skill("defend")
    fireball = _load_skill("fireball")

    ally = _make_combatant("スライム", hp=100, mp=10, defense=10, speed=40, skills=[defend])
    enemy = _make_combatant("メイジ", hp=100, mp=20, magic=40, speed=10, skills=[fireball])
    engine = _make_engine([ally], [enemy])
    engine.inference = SimpleNamespace(choose=lambda _ai, usable, *_args: usable[0])
    engine.run_round()

    assert ally.hp < 100
    assert ally.active_turn_penalty is None
