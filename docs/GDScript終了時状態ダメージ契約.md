# GDScriptのターン終了時の状態ダメージ契約

## 背景・目的

Pythonの戦闘は、行動中に決着しなかったラウンドの終わりに、全生存者へ状態異常の終了時ダメージを適用します（`_tick_end_turn_status`）。現在の継続ダメージは出血だけで、各出血が最大HPの2%（切り捨て・最低1）のHPを失わせます。状態一覧の重複は累積し、HPが0になった時点で残りの状態は適用しません。

Godot版にはこの処理がなく、出血は[防御・素早さの補正](GDScript状態能力値補正契約.md)だけを実装済みでした。本契約は、終了時ダメージの予測と、終了済みラウンドの個体への一回の適用を追加します。保存JSONとPythonゲーム処理は変更しません。

## 純粋予測 `status_end_turn_contract.gd`

`quote_end_turn({"current_hp": 50, "max_hp": 100, "status_effects": ["bleeding", "bleeding"]})` は、状態を一覧の順に適用した場合の`entries`（id・要求ダメージ・実ダメージ）・`total`・`remaining_hp`を返します。要求はcurrent_hp・max_hp・status_effectsだけで、HPは0以上の整数値です。bool・文字列・小数部分・非有限値・負数・精度超過は`invalid_end_turn_hp`/`invalid_end_turn_max_hp`、未知キーは`unsupported_end_turn_request`、不正な状態一覧は`invalid_status_effects`で拒否します。

出血以外の状態（毒など未実装の継続効果を含む）はPythonと同じくダメージ0で、`entries`へ含めず一覧にも触れません。予測は入力と所有状態を変更しません。

## Session適用 `apply_end_turn_status(key)`

状態付き開始の`battle_session.gd`で、ラウンドが`round_finished`の間だけ、指定個体の最新HP・最大HP・保持状態から予測し、合計ダメージを資源所有者へ適用します。同じラウンドの同じ個体への再適用は`end_turn_status_already_applied`で、次のラウンドでは再び適用できます。未終了のラウンドと、途中決着で停止したラウンドは`round_not_finished`です（Pythonも決着後は継続効果を実行しません）。従来開始は`status_not_configured`、不正な対象は既存の`invalid_actor_key`/`actor_missing`です。

死亡・逃走済みの個体はPythonの`alive`判定に合わせ、HPを変えずに`applied=false`/`target_not_alive`を返します。0ダメージの成功（出血なし）も、そのラウンドの一回として記録します。状態一覧・予約・速度・防御倍率は変更しません。

## 検証と未接続の範囲

```text
python -m pytest tests/test_gdscript_end_turn_status.py
python tools/performance-check/script/check_gdscript_end_turn_status.py
```

性能検査は、出血付き八体のラウンド終端適用（一バッチ八回の`apply_end_turn_status`）を新規Sessionごとに測定します。固定の適用結果（各2ダメージ・HP98・二回目の`end_turn_status_already_applied`拒否）を検証したうえで、中央値が一バッチ3000us以内であることを確認します。Session構築と行動の進行は計測の外に置き、適用だけを時間に含めます。

最大HP・現在HP・出血の重複/未知状態の組合せを実Pythonの`_tick_end_turn_status`へ照合し、不正要求の拒否・入力保持・返却値の独立性・Session適用の一回制限・停止/死亡/逃走/未設定の境界を確認します。戦闘シーン（`battle_scene_application.gd`）は、通常終了したラウンドだけ、味方・敵の順に`apply_end_turn_status`を一個体ずつ呼び、その後に次のラウンドを始めます。途中決着のラウンドでは適用しません。状態を設定していない戦闘は適用を省略します。`tests/test_gdscript_battle_scene.py`の`bleeding`検査で、防御どうしのラウンド終端に出血が一回だけ入ることを確認します。毒など他の継続効果、AIは未接続です。専用の性能検査は`check_gdscript_end_turn_status.py`で確認します（ver#146）。
