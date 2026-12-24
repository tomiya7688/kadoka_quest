# GDScript回復施設設計

- 目的: 宿屋などの回復施設で、味方のHP・MPを全快にし、保存・読込で保ちます（Issue #359）。
- 状態: 実装済み（設計どおり）
- 最終確認日: 2026-12-25
- 関連: [戦闘不能と宿屋](GDScript戦闘不能と宿屋設計.md)、[GDScript戦闘後HP持ち越し設計](GDScript戦闘後HP持ち越し設計.md)、[GDScript教会登録契約](GDScript教会登録契約.md)、[RPG最低限機能](RPG最低限機能.md)

## 要約

マップのイベント種別 `inn` に話しかけると、セーブ済みの全味方の保存値（`party_resources`）を消します。保存値が無い味方は戦闘で全快から始まるため、消すことが全快になります。倒れた仲間（HP0）もこれで起き上がります。何度でも使えて、利用料は無料です。

## 範囲

- 対象: フィールドの `inn` イベント、全快の更新を作る純粋関数、greenwood の宿屋1か所。
- 対象外: 所持金と利用料（#358）、教会の復活地点登録（変更しません）、状態異常の治療、Python版（変更しません）。

## 構成

| 部品 | 役割 |
| --- | --- |
| `gdscript/engine/field_save_contract.gd` の `heal_updates` | 検証済みの保存値の個体idを全て null（削除）にする更新を作る純粋関数 |
| `gdscript/application/field_application.gd` の `_use_inn` | 更新を作って保存し、表示文を出す。ロジックは持たない |
| `gdscript/application/field_persistence.gd` の `save_party_resources` | digest照合つきの既存の保存経路（変更なし） |

## データ

```json
{"id": "greenwood_inn", "x": 22, "y": 8, "type": "inn", "blocking": false, "text": "宿屋で休んだ。体力が回復した。"}
```

`text` は省略でき、省略時は「体力が回復した。」を表示します。宿屋の位置（22,8）は以前から通行できる草地で、既存セーブが（22,8）にあっても読み込めるよう `blocking` は false にします。話しかけは向いた先のマスか自分のマスのイベントを引くため、blockingの有無に関係なく動きます。

## 処理の流れ

```mermaid
flowchart TD
    A[話しかける] --> B[_use_inn]
    B --> C[load_position で現在のセーブを読む]
    C --> D[heal_updates: 保存済み全員をnullにする]
    D --> E[save_party_resources で保存]
    E -->|成功| F[所有個体一覧を読み直し、textを表示]
    E -->|失敗| G[理由を表示]
```

セーブ未作成（`not_found`）は回復対象が無いので成功扱いで表示します。それ以外の保存失敗は隠さず、「回復できません」の文に理由を付けます。

## 判断

- 利用料は無料: 所持金が #358 で未決のため、料金を取る設計は決められません。所持金の導入時に `price` を足せるよう、施設はイベントの項目で表します。
- 全快は保存値の削除: 戦闘の敗北時と同じ経路で、新しい保存形式を増やしません。
- 教会は変えない: 教会は復活地点の登録（`register_church`）で、回復とは別の施設です。

## テスト

- `tests/test_gdscript_inn_heal.py`: 純粋関数（全員消える、未保存・不正な項目は変わらない）と、実Godotで「宿屋で全快、保存、読み直した保存から再戦が全快で始まる、二回目も使える」「全員が倒れている間は野生戦が起こらず、宿屋の後は全快で出られる」を確認します。
- 探針: `gdscript/tests/run_inn_heal_contract_probe.gd`、`gdscript/tests/run_inn_heal_probe.gd`、`gdscript/tests/run_inn_revive_probe.gd`。

## 制約・未決事項

- 利用料と所持金は #358 で決めます。
- 戦闘不能（HP0）の仲間は、宿屋の全快で起き上がります（[戦闘不能と宿屋](GDScript戦闘不能と宿屋設計.md)）。
- 施設は、マスの目印で表します（[地図の目印設計](GDScript地図の目印設計.md)）。複数マスの建物は #215 で扱います。
