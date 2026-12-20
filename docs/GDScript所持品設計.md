# GDScript版の所持品設計

- 目的: Godot版で所持品を読込・保存・消費・入手する方法を定めます。
- 状態: 段階1（読込・入手・消費の部品）と段階2（戦闘の「どうぐ」）を実装しました。フィールドの入手とアイテム画面は未実装です。
- 最終確認日: 2026-12-19
- 関連: [保存形式](FORMATS.md)、[設計書の目次](README.md)、[段階1の検証記録](verification/2026-12-14-GDScript所持品.md)、Issue #195・#155・#40

## 問題

Godot版には所持品の仕組みがありません。初回保存で `items/items.json` を作るだけで、読込と更新は行いません。そのため、アイテム画面（Issue #195の残り）を作れません。

## 目標と非目標

目標は次のとおりです。

- Python版と同じファイルを、Godot版でも読み書きできること。
- 壊れたファイルを、初期値で上書きしないこと。
- 画面・戦闘・フィールドが、同じ部品で入手と消費を行えること。

非目標は次のとおりです。

- 画面の作成。
- 回復量、価格、新しいアイテムの決定。
- Python版の変更。

## データ形式

保存先は `<セーブフォルダ>/items/items.json` です。Python版と同じ形式です。

```json
{"schema_version": 1, "items": {"orange": 3}}
```

新しいセーブの`items/items.json`は、空の持ち物（`{"schema_version": 1, "items": {}}`）で作ります。Godot版に初期のみかんはありません。

| 項目 | 条件 | 不正なときの`error` |
| --- | --- | --- |
| `schema_version` | 1です。省略は1とみなします | `unsupported_schema` |
| `items` | 辞書です。必須です | `invalid_items` |
| `items`のキー | 空でない文字列です | `invalid_item_id` |
| `items`の値 | 0以上、9,007,199,254,740,991以下の整数です。`3.0`は3として扱います | `invalid_count` |

- 小数、負の数、真偽値、文字列、`null`の個数は拒否します。
- 保存時は個数と`schema_version`を整数で書き出します。
- 最上位の未知キーは残します。未知キー内の整数は、Godotの再出力で小数表記になる場合があります。
- ファイル全体のバイト列は維持しません。

## 構成

| 層 | ファイル | 役割 |
| --- | --- | --- |
| engine | `gdscript/engine/inventory_contract.gd` | 文書の検証と、個数の増減。ファイルに触れません |
| application | `gdscript/application/inventory.gd` | 文書とセーブ状態の検証、入手と消費の調停。ファイルは直接扱いません |
| data（新規） | `gdscript/data/inventory_store.gd` | items.json・state.jsonの読込、リンクと欠落の判定、digest照合つきの置換 |
| data（既存） | `gdscript/data/field_save_store.gd` | セーブ名とリンクの検査 |
| data（既存） | `gdscript/data/json_documents.gd` | JSONの読込と、置換による保存 |

呼出し側は `Inventory.new(保存先, セーブ名)` を作り、次の関数を使います。結果は`ok`を持つ辞書です。失敗時は`error`と`message`を持ちます。

| 関数 | 成功時の結果 |
| --- | --- |
| `load_items()` | `items`、`document`、`digest` |
| `gain(item_id, amount = 1)` | `count`（増減後の個数）、`items` |
| `consume(item_id, amount = 1)` | `count`、`items` |
| `save_document(document, expected_digest)` | `path` |

## 処理の流れ

### 読込

1. セーブ名と、リンクされたフォルダを検査します。
2. `state.json`を読み、形式を検証します。位置がマップ上で有効かは検査しません。
3. `items/items.json`を読み、検証します。

読込では、ファイルを作成せず、書き換えません。

| 状況 | `error` |
| --- | --- |
| `state.json`がない | `not_found` |
| `items/items.json`がない | `missing_items` |
| JSONが壊れている | `invalid_json` |
| ファイルを開けない | `read_failed` |
| 保存データがリンクされている | `linked_profile` |

### 入手と消費

1. 所持品を読み込みます。
2. 数量が1以上の整数であることを確認します。違う場合は`invalid_amount`です。
3. 消費で所持数が足りない場合は`insufficient`を返し、何も書きません。未所持のアイテムは0個とみなします。
4. 上限を超える入手は`count_overflow`です。
5. 0個になったキーは残します。Python版の戦闘での消費と同じです。

### 保存

1. 現在の`items.json`の内容が、読込時と同じことをdigestで確認します。違う場合は`changed`です。
2. 一時ファイルを書き、元のファイルと置き換えます。失敗した場合は`write_failed`か`replace_failed`を返し、前のファイルが残ります。

digestの確認と置換の間に、別のプロセスが書き込む可能性は残ります。既存の保存部品と同じ制約です。`state.json`は書き換えません。

## フィールドの一度きりの入手

マップの木などから、道具を1回だけ入手するための仕組みです。

- マップイベントの`give_item`に`once`（真偽値、省略は`false`）を指定します。`message`の`then`に置くと、メッセージの後で入手します。
- `once: true`のときは、`claim_key`（`<マップID>/<イベントID>`）が取得済みか確認します。未取得なら入手と記録を同時に保存し、取得済みなら何も書きません。
- 取得済みの記録は`items.json`の最上位キー`claimed_events`（`{"<claim_key>": true}`）に置きます。入手と記録が同じファイルの1回の置換で保存されるため、片方だけ残りません。保存に失敗すると、どちらも残りません。
- `claimed_events`が辞書でない、または値が`true`でない場合は、`invalid_claimed_events`として拒否します。
- `message`の`then`に置いた`give_item`では、`text`（入手）か`claimed_text`（取得済み）を、メッセージの本文の後ろへ足して表示します。
- 単独の`give_item`では、入手結果の文（`text`か`claimed_text`）だけを表示します。本文が二重にならないよう、イベントの`text`は使いません。
- 数量は`quantity`で指定します（検査は従来どおり）。個数の調整は未決です。
- `greenwood`の`orange_tree`が、この仕組みでみかんを1個、1回だけ渡します。
- `greenwood`の`orange_grove`（実がたくさん実る木）が、この仕組みでみかんを3個、1回だけ渡します。

別案として、`state.json`のフラグに記録する案がありました。しかし、`state.json`は所持品と別ファイルで、2回の保存の間に中断すると二重入手か入手漏れが起きるため、採用しませんでした。

## Python版の現在の動作（接続時の参照）

段階2以降は、次の動作を基準にします。

- 初期所持品は`{"orange": 3}`です。
- 戦闘の「アイテム」は、みかんが0個なら「みかんを持っていない。」を表示します。
- 1個以上あれば、1個減らして保存します。次に生存している味方全員を、最大HPの20%（整数化、最低1）だけ回復します。最大HPは超えません。その後1ラウンドを進めます。
- フィールドの`orange_tree`を調べると、みかんを1個入手します。
- `use_requirement`の`gain_item`効果は、指定アイテムを1個入手します（[保存形式](FORMATS.md)）。

## 検討した代替案

| 案 | 捨てた理由 |
| --- | --- |
| `field_save_store.gd`へ所持品の保存を足す | この部品は既存のitemsを書き換えない約束です。約束を保ちます |
| `items.json`がなければ`{"orange": 3}`とみなす（Python版の動作） | 所持品の消失に気付けず、次の保存で初期値が確定します |
| `state.json`内の旧`inventory`キーを自動で移す | 移行の条件が決まっていません。段階1では`missing_items`を返します |
| 読込に`field_persistence.gd`を使う | マップの定義まで必要になります。所持品の操作には不要です |
| 不明なアイテムIDを拒否する | アイテムの定義一覧がまだありません |

## 段階分け

1. 読込・検証・入手・消費・保存の部品（実装済み）。
2. 戦闘の「どうぐ」への接続（実装済み。[戦闘どうぐ設計](GDScript戦闘どうぐ設計.md)）。
3. フィールドの入手（`orange_tree`、`use_requirement`）への接続。
4. アイテム画面（Issue #195）。
5. 果物4種の定義と好物の反映（Issue #155・#40）。

段階2と3の順番は、互いに依存しません。

## テスト

`tests/test_gdscript_inventory.py`が、実Godotで`gdscript/tests/run_inventory_probe.gd`を実行します。Python版の`SaveDataManager`で作ったセーブを使い、往復の互換と、失敗時にファイルが変わらないことを確認します。

## 未決事項

| 事項 | 内容 |
| --- | --- |
| 回復の対象 | Python版のみかんは味方全員を回復します。Issue #155・#40は「味方1体へ使用」です。どちらにするかは未定です |
| 果物の回復量と好物補正 | Issue #40は最終的な回復量を固定していません |
| アイテムの定義 | 定義ファイル、表示名、説明の形式がありません。現行コードが使うIDは`orange`だけです |
| 0個の表示 | アイテム画面で0個の項目を出すかは未定です |
| 旧形式のセーブ | `items.json`がなく`state.json`に`inventory`があるセーブを、移行するかは未定です |
