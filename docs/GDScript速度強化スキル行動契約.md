# GDScriptの速度強化スキル行動契約

## 背景・目的と所有者

[速度強化スキルの純粋予測](GDScript速度強化スキル予測契約.md)と[予約付き速度付与](GDScript予約付き速度強化契約.md)は、それぞれ倍率・期間条件の検証と、取得済み予約への一回の付与を担当します。両者を接続する行動がなければ、ピオラの習得確認・MP支払い・対象選択・期間の抽選値の保持を、呼び出し側が個別に組み合わせることになります。

`gdscript/engine/speed_skill_action.gd` は、開始時に固定した習得・許可装備・定義と、Sessionの最新の予約・資源・速度を使い、ピオラと互換MODを一回分の行動として実行します。処理は取得済み予約の確認→MP消費→対象への速度付与→行動完了の順に同期実行し、HP・状態一覧・防御は変更しません。ゲーム画面の新しい操作は追加せず、AI・戦闘画面は未接続です。Applicationの状態付き開始は、この行動処理も同じ候補Sessionで構築し、`resolve_speed_skill(request)`から委譲します。保存JSONとPythonゲーム処理は変更しません。

## 開発者の呼び出し方法

開発者は、満HP/MPで速度設定済みのSession（`start_with_statuses`）を作り、`begin_round`の前に`start(teams, skills)`を一度だけ呼んでください。teamsはsnapshot・skill_ids・equipmentを持つ両陣営で、数値資源がSessionと一致しない場合は`speed_context_mismatch`、速度が未設定なら`speed_not_configured`で拒否します。

```gdscript
var action = SpeedAction.new(session)
assert(action.start(teams, skills)["ok"])
session.begin_round(order)
var ticket = session.next_actor()["pending"]["ticket"]
var result = action.resolve({"ticket": ticket, "skill_id": "piora", "duration_roll": 4})
assert(result["executed"])
```

要求はticketとskill_idに加え、範囲期間のときだけ必須のduration_rollを持ちます。対象は要求から指定せず、定義の対象方針で決まります。未知キーと、不足キーは`invalid_speed_skill_request`で拒否します。乱数はこの行動が生成しません。乱数の所有者が`minimum`～`maximum`の整数を一回引き、渡してください。

## 対象選択と期間の抽選値

- target省略（`lowest_speed_multiplier`）は、行動者と同じ陣営の生存・未逃走の参加者から、最新の現在速度倍率が最小の個体を選びます。同値では参加者列の先頭を残し、Pythonの`min`と同じ順序です。死亡者は候補にしません。
- target=selfは行動者本人を選びます。
- 期間は[choose_duration](GDScript速度強化スキル予測契約.md#明示抽選値による一期間の選択)へ委譲します。無期限・固定期間では抽選値を受け付けず（`unexpected_speed_buff_duration_roll`）、範囲期間で欠落すると`missing_speed_buff_duration_roll`、範囲外は`invalid_speed_buff_duration_roll`です。

範囲期間で最初に有効だった抽選値は、行動票ごとに一件だけ保持します。同じ票で、MP不足などにより拒否された後の再試行は、抽選値を省略するか同じ値を渡すと保持済みの値を使います。異なる有効値は`duration_roll_conflict`で拒否し、引き直しを許しません。JSONのfloat票と内部のint票は同じ行動票として扱います。別の票では保持を置き換えます。

## Applicationからの利用

`battle_session_application.gd`の`start_with_statuses`は、速度所有者を持つ候補Sessionと保存個体の習得から`speed_skill_action.gd`を構築し、全行動処理の設定と初回ラウンドが成功した後にだけ公開します。従来の`start`では構築せず、`resolve_speed_skill`は`not_initialized`で拒否します。Applicationは対象選択・期間の抽選・MP計算を行わず、要求をそのまま委譲します。

## 拒否順と非変更境界

未設定は`not_initialized`、習得していないIDは`skill_not_learned`、予約の不一致・未提示・取得済みは既存のSession理由です。行動者が死亡・逃走などで実行できない場合は、MP不足に置き換えず、予約を取り消して`executed=false`を返します。MP不足は`insufficient_mp`で、予約・MP・速度を変更しません。検証から完了まではawaitやcallbackを挟まず、同期的です。複数スレッドの同時更新には対応しません。

成功は`executed=true`・`scope=explicit_speed_skill_only`・ticket・target・numbers（倍率・MP消費・残MP）・duration・spent_mp・speed（対象の速度snapshot三キー）・sessionを持つ独立辞書です。速度の更新は現在ラウンドの順序を再整列せず、次の`begin_round`が最新倍率を使い、ラウンド終端の期間経過は既存契約に従います。

## 検証方法と未接続の範囲

```text
python -m pytest tests/test_gdscript_speed_skill_action.py
```

実Godotの行動結果を、実Pythonの`_take_action`（AI選択と乱数だけを固定）と照合し、対象・倍率・残り期間・復元先・術者MPと`randint(3, 6)`の呼出を比べます。同値・死亡者・本人最小・MOD自己対象と、拒否後の資源保持・抽選値の保持/矛盾・JSON票・実行済み票の再送拒否・返却値編集後の独立性も確認します。

性能検査は`python tools/performance-check/script/check_gdscript_speed_skill.py`です。標準20000段階・7サンプル・2000段階事前実行で、八行動ごとの新規Session/行動構築・予約取得・検証・MP消費・対象選択・速度付与・完了・八体の終端経過を含む一段階中央値3000us以内を要求します。固定八体の最終数値/速度・最後の結果・全正常件数・原本保持を独立照合し、Godot未指定は終了コード2の未検証です。起動/I/O・AI・描画・保存は計測外です。

Applicationの検証は、習得済みの保存個体（ball_slime Lv30）を専用開始し、抽選値の欠落拒否と同じ票での成功、従来開始での`not_initialized`を確認します。Godot未指定のskipを成功と扱いません。AI・戦闘画面・他の攻撃入口への補正・継続効果は未接続・未検証で、全スキル移植の完了ではありません。
