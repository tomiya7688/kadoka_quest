# Godot版の個体AI変更設計（行動指針の切り替えとAI初期化）

## 要約

- 目的: 牧場台帳の「くわしく見る」から、1体のAIの行動指針（tactic）を切り替え、AIを初期状態へ戻せるようにします。
- 状態: 実装済みです。実Godotのprobeで保存・拒否・Python正本との一致を確認しました。
- 最終確認日: 2027-01-01
- 関連: [目次](README.md)、[コードの地図](CODEMAP.md)、[装備変更設計](GDScript装備変更設計.md)、[戦闘Session契約](GDScript戦闘Session契約.md)

## 問題

Godot版の個体は `monster.json` と `ai.json` を持ちますが、牧場台帳では `ai.json` を読んで表示するだけでした。プレイヤーが行動指針を変えられず、戦闘で学習した判断の重みも戻せません。Python版には個体管理（`apps/manage.py`・`apps/ranch_manager.py`）から行動指針を切り替える操作とAIを初期化する操作があり、その移植が残っていました。

## 目標と非目標

- 目標: 1体のAIの行動指針を定義済みの順に切り替えて `ai.json` だけを保存し、AIを種族のAI傾向に合わせた初期状態へ戻せるようにします。
- 目標: Python正本（`core/ai.py` の `TACTICS`・`default_ai` と `data/monsters.py` の `reset_ai`・`set_tactic`）と同じ結果になることを、実Godotで照合します。
- 非目標: 名前・Lv・＋・装備の編集（個体編集）。AIの学習そのもの（戦闘後の更新）。装備の付け替え（別設計）。

## 構成

```mermaid
flowchart LR
  S[status_view の「AIをかえる」] --> R[roster_view の ai_view]
  R -->|tactic_requested / reset_requested| F[field_application]
  F --> A[application/ai_edit]
  A --> C[engine/ai_edit_contract]
  A --> P[application/field_persistence]
  P --> M[data/monster_store]
  M --> J[monsters/<id>/ai.json]
```

| ファイル | 責務 |
| --- | --- |
| `gdscript/engine/ai_edit_contract.gd` | 行動指針の定義・切り替え・初期化の計画。入力の辞書を変更しない純粋契約 |
| `gdscript/engine/monster_record_contract.gd` | `validate_ai` を追加し、AIの文書の形を検査 |
| `gdscript/data/monster_store.gd` | `read_ai` と `save_ai` を追加。ダイジェストで外部変更を検出し、同一内容は書き直さない |
| `gdscript/application/field_persistence.gd` | プロファイル解決のうえで `read_monster_ai` と `save_monster_ai` を委譲 |
| `gdscript/application/ai_edit.gd` | `options`・`cycle_tactic`・`reset_ai` を提供。読めない個体がある時は変更しない |
| `gdscript/ui/ai_view.gd` | 行動指針の表示と、切り替え・初期化・戻るの通知 |
| `gdscript/ui/status_view.gd` | 「AIをかえる」ボタンと `ai_requested` を追加 |
| `gdscript/ui/roster_view.gd` | AIの子ページを開閉し、`field_application` へ通知 |
| `gdscript/application/field_application.gd` | 通知を受け、結果を台帳とステータス画面へ反映 |

## データ

- 行動指針は `balanced` → `aggressive` → `careful` → `variety` → `balanced` の順に一周します。表示は日本語（バランス・積極的・慎重・多彩）で、保存はIDのままです。対応はPythonの `TACTIC_LABELS` と同じです。
- 初期化は `default_ai(種族のai_profile, 残した行動指針)` と同じ内容を作ります。対象は `ai.json` だけで、`monster.json` と `state.json` は書き換えません。
- 書く前後に `ai.json` のダイジェストを照らし、読んだ後に別の操作や外部の変更があれば書きません。

## 処理の流れ

1. ステータス画面の「AIをかえる」で、`field_application.open_ai_edit` が `ai_edit.options` を呼びます。
2. `options` は所有一覧と `ai.json` を読み、読めない個体があれば理由を返します。成功時は名前・ダイジェスト・種族のAI傾向・保存済みのAI傾向・行動指針・回数を返します。
3. 「行動指針を切り替える」は `cycle_tactic` を呼び、ダイジェストを確かめて `ai.json` だけを原子的に書きます。
4. 「AIを初期化する」は `reset_ai` を呼び、すでに初期状態と同じなら書かずにそのことを返します。
5. 成功時は所有一覧を読み直し、同じ個体のステータスへ戻って結果の文を表示します。

## エラー

| 場面 | 扱い |
| --- | --- |
| セーブがまだ無い | 「まだ冒険を保存していないため、AIを変えられません。」を表示 |
| 読めない個体がある | 一覧と食い違うため変更せず、理由を表示 |
| AIの文書が壊れている | `validate_ai` の理由を表示し、書かない |
| ダイジェストが変わっている | 「個体のAIが外部で変更されたため〜」を表示し、書かない |
| すでに初期状態 | 書かずに「すでに初期状態です。」を表示 |

## 確かめ方

`tests/test_gdscript_ai_edit.py` が `gdscript/tests/run_ai_edit_probe.gd` を実Godotで実行します。

- 行動指針が一周し、結果の文と保存されたIDがPythonの `TACTICS` と同じ順になります。
- `monster.json` と `state.json` のbyte列が変わらないことを確認します。
- 学習したAIの初期化が `default_ai` と一致し、名前・Lv・＋が残ることを確認します。
- 古いダイジェスト、壊れた `ai.json`、欠けた `ai.json` では書かずに理由を返すことを確認します。

```text
python -m pytest tests/test_gdscript_ai_edit.py -q
```

## 制約と未決事項

- 画面の操作（ボタンのフォーカス移動と実際の押下）は実ウィンドウで確認していません。probeはサービス層を直接呼びます。
- AIの傾向（profile）そのものは種族の定義で決まり、画面からは変えられません。
- 学習した判断の重みは、戦闘後の更新がGodot版で未接続です。
- 個体の名前・Lv・＋・装備の編集は引き続き未移植です。
