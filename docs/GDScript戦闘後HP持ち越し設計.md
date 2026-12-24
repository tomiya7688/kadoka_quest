# GDScript戦闘後HP持ち越し設計

- 目的: 戦闘で減った味方のHP・MPを、戦闘後・セーブ・読込で持ち越します（Issue #370）。
- 状態: 実装済み（設計どおり）
- 最終確認日: 2026-12-25
- 関連: [戦闘不能と宿屋](GDScript戦闘不能と宿屋設計.md)、[戦闘シーン接続設計](戦闘シーン接続設計.md)、[GDScript戦闘個体状態契約](GDScript戦闘個体状態契約.md)、[GDScript戦闘にげる設計](GDScript戦闘にげる設計.md)、[GDScript教会登録契約](GDScript教会登録契約.md)

## 要約

味方の現在HP・MPは、セーブ（`state.json`）の `party_resources` へ個体idごとに保存します。戦闘はこの値から始まります。勝利と逃走の時には味方の値を書き戻し（倒れた仲間はHP0）、敗北の時には保存値を消して全快にします。`party_resources` が無い旧セーブは、能力値の全快として読みます。

## 問題

戦闘中のHP・MPは、戦闘ごとに `combatant_state.gd` が能力値から作ります。そのため戦闘後に残りません。毎回全快になり、HPを温存する意味がありません。

## 範囲

- 対象: フィールドの野生戦闘に出る味方（先頭4体）の現在HP・MP。
- 対象外: 敵のHP・MP、状態異常の持ち越し、宿屋・教会での回復、Python版（変更しません）。

## 採用案: 保存先は `state.json` の `party_resources`

```json
{"party_resources": {"monster_a": {"hp": 12, "mp": 3}}}
```

選んだ理由は次の3つです。

1. 個体のフォルダ（`monsters/<id>/monster.json`）は「新規作成だけ・既存は上書きしない」契約です（`monster_store.gd` の `create_new`）。HPのように頻繁に変わる値を書き込む経路がありません。
2. `state.json` はdigest照合つきの原子的な書込み（`field_save_store.save_profile`）を既に持ち、現在のパーティ（`current_party`）や復活地点など「現在の進行」を保存します。HP・MPも「現在の進行」です。
3. 保存の契約は「無関係なキーを保持する」ため、未知のキーを足しても旧版の読込・保存を壊しません。

代替案（個体の `monster.json` へ `hp` を足す）は、上の1.の契約を破り、個体の一括書換え経路を新設することになるため採りません。

## 処理の流れ

```mermaid
flowchart TD
    A[フィールド: start_wild_battle] --> B[Session開始: 全快で作る]
    B --> C[apply_initial_resources: 保存値との差をtake_damageとpay_mpで反映]
    C --> D[戦闘]
    D --> E{終わり方}
    E -->|勝利・逃走| F[味方の現在HP・MPを保存。倒れた仲間はHP0]
    E -->|敗北| G[参加した味方の保存値を削除=全快]
    E -->|中断| H[保存しない]
    F --> I[field_persistence.save_party_resources]
    G --> I
    I --> J[save_profileでdigest照合して原子的に書込み]
    J --> K[所有個体一覧を読み直す]
```

- 保存は決着の時点（`battle_finished`）と逃走の時点（`battle_escaped`）に行い、戻る操作を待ちません。
- 保存は新しい経路を作らず、`field_persistence` の `load_position` で読んだdigestを `save_profile` へ渡します。位置・パーティなど他のキーは変えません。
- セーブがまだ無い（`not_found`）場合は保存せず、戦闘の結果表示も変えません。それ以外の失敗は、戻る時のステータス文へ理由を足します。

## 値の決め方

- 戦闘開始時: Session開始は「全快のみ受け付ける」契約（[GDScript戦闘Session契約](GDScript戦闘Session契約.md)）のままにします。
  - 開始直後に `BattleSessionApplication.apply_initial_resources` が `battle_session.gd` の同名処理へ委譲します。
  - 最大値との差は、資源所有者の `take_damage`・`pay_mp` で反映します。applicationがHPを更新しない境界を守るためです。
  - 保存値のHPは0以上最大HP以下、MPは0以上最大MP以下へ丸めるため、レベルや装備の変更で最大値が下がっても超過しません。HP0の仲間は倒れた状態で戦闘に入ります。
- 保存値が不正（負数・非整数・辞書でない）な項目は読込時に捨て、その個体は全快で始まります（`field_save_contract.party_resources`）。

## 敗北時の扱い

敗北では参加した味方の保存値を削除し、全快に戻します。理由は2つです。

1. Python版は全滅すると教会から復活し、HPは能力値の全快で始まります。Godot版も同じにします（[GDScript全滅復活設計](GDScript全滅復活設計.md)）。
2. 敗北時の保存値を残すと全員がHP0のままになり、戦闘へ出られません。

## 戦闘不能の味方の扱い

勝利・逃走で戦闘不能（HP0）の味方は、HP0のまま保存します。起こせるのは宿屋などの休む場所と、全滅からの復活だけです。全員が倒れている間は野生の敵が出ません。詳細は[戦闘不能と宿屋](GDScript戦闘不能と宿屋設計.md)を参照してください。

## 後方互換

- `party_resources` が無い旧セーブは、全員を能力値の全快として読みます。
- 旧版のGodot版が `party_resources` 付きのセーブを開いても、`field_save_contract.capture` が未知のキーを複製して保持します。

## テスト

- `tests/test_gdscript_party_hp.py`（実Godot、probeは `gdscript/tests/run_party_hp_probe.gd`）
  - 旧セーブが全快で始まり、戦闘後の値が保存され、他のキーが変わらず、再戦が保存値で始まる。
  - 保存済みHPで戦闘が始まり、不正な項目は全快になる。
  - 倒れた仲間がHP0で保存され、読み直しても倒れたままで、番が来ず、経験値を得ない。
- 既存の戦闘・セーブ・名簿のGodotテストが変わらず通る。

## 未決事項

- パーティ編成の変更時に、外れた個体の保存値を残すか（現在は残します）。
