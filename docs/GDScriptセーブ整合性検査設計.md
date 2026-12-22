# GDScriptのセーブ整合性検査の設計

- 目的: 1つのセーブの中で、壊れたファイル・欠けたファイル・参照切れを見つけ、区別して示します（Issue #339）。
- 状態: 実装済み
- 最終確認日: 2026-12-23
- 関連: [GDScriptセーブ世代バックアップ設計](GDScriptセーブ世代バックアップ設計.md)、[GDScript所持品設計](GDScript所持品設計.md)

## 要約

開発者がセーブ名を指定して実行すると、問題の一覧をJSONで出します。検査は読むだけで、セーブを一切変えません。ゲームの画面からは呼びません。

## 範囲

- 今回: `state.json`、`items/items.json`、`monsters/`、手持ちの参照の検査と、コマンドからの実行。
- 対象外: 自動の修復、プレイヤー向けの画面、セーブ中断の再現試験。

## 読むだけにする理由

`load_profile` は、壊れた `state.json` を退避する時にファイルの名前を変えます。検査で呼ぶと、調べたい状態が変わります。そのため、検査は `load_profile` を呼ばず、ファイルを直接読みます。

## 問題の種類

| 種類（`kind`） | 意味 | 例 |
| --- | --- | --- |
| `missing` | 必要なファイルが無い | `monster.json` はあるのに `ai.json` が無い |
| `corrupt` | 読めない、または形が正しくない | JSONの途中で切れている、所持数が負 |
| `broken_reference` | 参照先が無い | 手持ちの個体が `monsters/` に無い |

それぞれの問題は、`kind`、`severity`、`path`（セーブのフォルダからの相対パス）、`detail` を持ちます。

- `severity` が `error`: 遊ぶとデータを失う、または読めない問題です。
- `severity` が `warning`: 遊べますが、記録が一部使われない問題です。

## 検査の内容

| 対象 | 検査 | 重さ |
| --- | --- | --- |
| `state.json` | 無い・壊れている・形が違う | error |
| `state.json` の現在地 | マップのデータが無い | error |
| `current_party` | 配列でない、5枠を超える、個体が無い、同じ個体が2回ある、文字列でない値がある | error |
| `current_party` の空き枠（`null`） | 正常なので読み飛ばす（問題にしない） | なし |
| `party_resources` | 個体が無い | warning |
| `items/items.json` | 壊れている・形が違う | error |
| `items/items.json` | 無い | warning |
| `claimed_events` | マップまたはイベントが無い | warning |
| `monsters/<ID>/` | `monster.json` か `ai.json` が無い・壊れている・IDが違う | error |
| `monsters/<ID>/monster.json`・`ai.json` | リンクなら読まずに corrupt（そのファイルのパスで出す） | error |
| `monsters/<ID>/ai.json` | `schema_version` などAI側の形式だけが不正な時は `ai.json` のパスで出す | error |
| `monsters/<ID>/` | 種族のデータが無い、または種族の `id` が `species_id` と違う | error |

`current_party` の空き枠は、`party_selection.gd` と `party_editor.gd` が4枠まで `null` を補って保存するための正常な形です。`items/items.json` が無いのは、道具を一度も手に入れていない時にも起こるので、warning です。

セーブ名は40文字を超えると保存先が切り詰めるため、指定した名前と解決後の名前が違う時は検査せず、`invalid_name`（終了コード2）で拒否します。

## 一部だけ古い状態の方針

道具を拾うと `items/items.json` だけを、歩いて保存すると `state.json` だけを書きます。片方だけが新しいのは普通の状態なので、更新日時の差は問題として扱いません。

代わりに、内容の食い違い（参照切れ）で見つけます。個体のファイルを書く前に手持ちだけが保存された場合は、`broken_reference` になります。参照に表れない食い違い（道具の数だけが古い場合など）は、この検査では見つかりません。

## 出力

```json
{
  "ok": false,
  "save": "default",
  "counts": {"error": 1, "warning": 0},
  "issues": [
    {"kind": "broken_reference", "severity": "error", "path": "state.json", "detail": "current_party[0]: slime_01 が monsters にありません"}
  ]
}
```

- `ok` は、error が0件の時に true です。
- 並び順は `path`、`kind`、`detail` の昇順です。同じセーブなら、いつも同じ出力になります。
- 終了コードは、error の件数が0なら0、1以上なら1です。セーブが無い時と名前が不正な時は2です。

## 構成

| 層 | ファイル | 役割 |
| --- | --- | --- |
| engine | `gdscript/engine/save_check_contract.gd` | 読み込んだ値から問題を作る純粋な処理 |
| application | `gdscript/application/save_inspector.gd` | ファイルを読むだけで集め、結果にまとめる |
| 実行口 | バランス分析の実行口と同じ置き方 | 引数を受け、JSONと終了コードを返す |

ゲームの画面と起動の処理からは参照しません。

## テスト

- 正常なセーブで、問題が0件になること。
- 上の表の各行で、決めた `kind` と `severity` が1件だけ出ること。
- 検査の前後で、セーブのフォルダの全ファイルの名前と中身が同じこと。
- 複数の問題が、決めた順に並ぶこと。
- 終了コードが0・1・2に分かれること。

## 未決事項

- 参照に表れない食い違いを見つける印（保存の通し番号など）を付けるかどうか。
