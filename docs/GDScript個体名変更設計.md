# Godot版の個体名変更設計

## 要約

- 目的: 牧場台帳の「くわしく見る」から、1体の名前を変えられるようにします。
- 状態: 実装済みです。実Godotのprobeで保存・検証・拒否を確認しました。
- 最終確認日: 2027-01-01
- 関連: [目次](README.md)、[コードの地図](CODEMAP.md)、[個体AI変更設計](GDScript個体AI変更設計.md)、[装備変更設計](GDScript装備変更設計.md)

## 問題

Godot版のステータス画面は個体の名前を表示するだけで、変える手段がありませんでした。一覧とステータスは常に「名前・種族・Lv・＋」の形で名前を出すため、同じ種族を複数持つと見分けにくいままでした。

## 目標と非目標

- 目標: 1体の名前だけを検査して `monster.json` へ保存し、`ai.json` と他の項目（Lv・＋・装備・経験値）を変えません。
- 目標: 空・空白だけ・制御文字・長すぎる名前を理由付きで拒否し、書いた後に外部で変わっていれば書かないようにします。
- 非目標: Lv・＋・装備の編集（装備は[装備変更設計](GDScript装備変更設計.md)で別に実装済み）。`ai.json` の変更（[個体AI変更設計](GDScript個体AI変更設計.md)）。

## 構成

| ファイル | 責務 |
| --- | --- |
| `gdscript/engine/name_edit_contract.gd` | 名前の検査と整形（前後の空白を除く・制御文字・12文字まで）。純粋契約 |
| `gdscript/data/monster_store.gd` | `save_name`。ダイジェスト照合と原子的書込み、同一内容は書かない |
| `gdscript/application/field_persistence.gd` | `save_monster_name` の委譲 |
| `gdscript/application/name_edit.gd` | `options`・`rename`。読めない個体がある時は変更しない |
| `gdscript/ui/rename_view.gd` | 名前の入力欄と、決定・戻るの通知 |
| `gdscript/ui/status_view.gd` | 「名前をかえる」ボタンと `rename_requested` |
| `gdscript/ui/roster_view.gd` | 名前の子ページの開閉と `rename_open()` |
| `gdscript/application/field_application.gd` | 通知の接続と、入力中は文字を入力欄へ渡す振り分け |

## データと処理の流れ

1. ステータス画面の「名前をかえる」で `field_application.open_rename` が `name_edit.options` を呼びます。
2. `options` は所有一覧と `monster.json` を読み、名前・ダイジェスト・上限文字数を返します。
3. 入力を Enter か「この名前にする」で送ると、`rename` が名前を検査し、ダイジェストを確かめてから `monster.json` の `name` だけを書きます。
4. 成功時は所有一覧を読み直し、同じ個体のステータスへ戻って結果の文を表示します。入力中は文字を入力欄へ渡し、Esc だけを1段戻す操作にします。

## 名前に使える文字

- 前後の空白は除いて保存します。
- 空・空白だけは「名前を入力してください。」で拒否します。
- 制御文字（ASCII 32 未満）は拒否します。
- 12文字を超える名前は拒否します。上限は `name_edit_contract.gd` の `MAX_LENGTH` です。
- 入力欄（`rename_view.gd`）では文字数を切り詰めません（LineEdit の上限を設けません）。前後の空白込みで切ると有効な名前が短く保存されるため、超過は決定の時に `validate` が理由つきで拒否します。

## エラー

| 場面 | 扱い |
| --- | --- |
| セーブがまだ無い | 「まだ冒険を保存していないため、名前を変えられません。」 |
| 読めない個体がある | 一覧と食い違うため変更せず、理由を表示 |
| ダイジェストが変わっている | 「個体が外部で変更されたため名前を変えません。開き直してください。」 |
| 今と同じ名前 | 書かずに「名前はそのままです。」を返す |

## 確かめ方

`tests/test_gdscript_rename.py` が `gdscript/tests/run_rename_probe.gd` を実Godotで実行します（[検証記録](verification/2027-01-01-GDScript個体名変更.md)）。

```text
python -m pytest tests/test_gdscript_rename.py -q
```

## 制約と未決事項

- 画面での入力とボタン操作は実ウィンドウで確認していません。probeはサービス層を直接呼びます。
- Lv・＋の編集は未移植です。
- 名前は一覧とステータスの1行に収まる長さ（12文字）に制限しています。長い名前が必要になったら、表示側の折り返しと合わせて見直します。
