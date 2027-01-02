# GDScript隠れ敵出現契約

## 要約

- 目的: Python版の隠れ敵（見えない野生モンスター）の出現で使う「出現候補・置けるマス・数の上限・1枠の出現抽選・フィールドAI抽選」を、純粋契約として移植します。
- 状態: 契約のみ実装済みです。フィールドへの配置・移動・接触は次の単位です。
- 最終確認日: 2027-01-02
- 関連: [目次](README.md)、[コードの地図](CODEMAP.md)、[野生遭遇の設計](移植境界機能説明書.md)

## 正本

Python版 `kadoka_engine/hidden_enemy_controller.py`（`spawn_options`・`reset` の配置）と `kadoka_engine/wild_spawn.py`（`relative_spawn_weights`・`draw_wild_spawn`・`pop_allowed`）、`kadoka_engine/field_ai.py`（`choose_field_ai`）。

## 契約（`gdscript/engine/hidden_enemy_contract.gd`）

| 関数 | 内容 |
| --- | --- |
| `spawn_options(world, flags)` | 地図の `spawns` から `ball_slime` を除き、`requires_flag` がある項目はそのフラグが真の時だけ残します |
| `spawn_tiles(world, blocks, player)` | 行→列の順に、`enemy_spawnable` と `enemy_walkable` が両方真のマスを選び、主人公のマスを除きます |
| `population_limit(world)` | `max(12, min(24, width*height//60))`（置けるマスが少ない時は呼び出し側で切り詰めます） |
| `draw_spawn(options, rate, rolls)` | 1枠分の抽選。重みが使えなければ出現なし。`rate` が100なら乱数なしで出現、それ以外は `pop` の乱数が `rate/100` 未満なら出現。不正な率は出現なし。種族は重み付き抽選、レベルは下限〜上限へ `level` の乱数を写します |
| `field_ai_weights(source)` | `random`・`chase`・`idle` の重み表を検査し、最大値で割った相対重みを返します。未知キー・真偽値・負数・全部0・空は使えないものとします |
| `choose_field_ai(sources, roll)` | 先頭から最初に使える表で抽選し、どれも使えなければ既定（70・25・5）で抽選します。表の順は出現項目・地図・種族です |
| `hidden_enemy_place.place(world, flags, shuffled_tiles, now, wander_interval_ms, slot_rolls, ai_rolls, species_ai_weights)` | Python版 `reset` の配置。出現候補が無ければ空。候補の先頭から `min(候補数, population_limit)` 枠を順に処理し、枠ごとに `draw_spawn` で出現を決め、出現したら `choose_field_ai` を選び、`x`・`y`・`spawn`（`rolled_level` を含む）・`ai`・`direction`（front）・`next_move_tick`（now + wander_interval_ms）の辞書を作ります |

乱数は引かず、呼び出し側が事前に引いた0以上1未満の値を渡します（`rolls` は `pop`・`pick`・`level`）。Python版が `random.Random` で引く順序とは値の供給方法が違うため、同じ抽出結果になることは「同じ値列を渡した時」に限って一致します。

## 制約と未決事項

- 候補マスの並べ替え（`random.shuffle` に相当）は契約に含めません。配置する単位で、乱数を注入して並べ替えます。
- フィールドへの出現・徘徊/追跡の移動・プレイヤー接触での戦闘開始は未接続です（次の単位）。
- メタルエリアなど地図の `encounter_context` の扱いは、出現時のレベルではなく戦闘開始時の `WildEncounter.level_for` が既に扱います。
