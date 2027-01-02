# Godot版の個体AI変更の検証（2027-01-01）

- 目的: 牧場台帳から個体の行動指針を切り替え、AIを初期状態へ戻す操作を、実Godotで確かめた記録です。
- 状態: 完了しました。実ウィンドウでのボタン操作は未確認です。
- 最終確認日: 2027-01-01
- 関連: [個体AI変更設計](../GDScript個体AI変更設計.md)、[検証の記録の目次](README.md)

## 実行したこと

`tests/test_gdscript_ai_edit.py` が `gdscript/tests/run_ai_edit_probe.gd` を Godot 4.7.2 のヘッドレスで実行しました。保存先は毎回作る一時フォルダで、正規の `data/` を複製して使います。実際のセーブは使いません。

```text
KADOKA_GODOT_EXECUTABLE=<Godot 4.7.2 のconsole実行ファイル>
python -m pytest tests/test_gdscript_ai_edit.py -q
```

## 結果

- 5 passed（skip 0）。所要は94.74秒でした。
- 行動指針は `balanced` → `aggressive` → `careful` → `variety` → `balanced` の順に一周し、結果の文は Python の `TACTIC_LABELS` と同じ日本語でした。
- 切り替えの前後で `monster.json` と `state.json` のbyte列は変わりませんでした。
- 学習したAIの初期化は Python の `default_ai("support", "careful")` と一致し、名前・Lv・＋は残りました。種族 `maru` の個体は `default_ai("maru", "aggressive")` と一致しました。
- 古いダイジェストでの切り替えと初期化は拒否され、`ai.json` は1回目の結果のままでした。行動指針が数値の `ai.json`、欠けた `ai.json`、存在しない個体IDも、書かずに理由を返しました。

## 未確認

- 実ウィンドウでのボタン押下、フォーカス移動、見た目。
- 戦闘でのAIの学習（Godot版で未接続）。
- 個体の名前・Lv・＋・装備の編集（未移植）。
