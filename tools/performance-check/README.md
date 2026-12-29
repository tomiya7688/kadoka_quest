# 性能検査ツール（performance-check）

`tools/performance-check/` は Kadoka Quest 固有の開発・CI 専用マイクロベンチマーク群です。Player ランタイムへは組み込まず、実行時プロファイリングの負荷を入れずに大きな性能退行だけを検出します。

The performance thresholds intentionally allow normal CI variance and fail only large runtime regressions. Grow this tool with the project: when field updates, battle resolution, data transformations, or other runtime paths become performance-sensitive, add representative benchmark cases here rather than introducing runtime profiling overhead into the game.

## 共通前提（GDScript 性能検査）

- 開発者はリポジトリルートで環境変数 `KADOKA_GODOT_EXECUTABLE` へ使用可能な Godot 実行ファイルを設定し、指定 Python から各 CLI を実行してください。
- `KADOKA_GODOT_EXECUTABLE` 未指定は終了コード 2 の「未検証（Unverified）」となり、成功の代替にはなりません。
- 各スクリプトは固定 fixture を使い、本番セーブや定義ファイルは変更しません。特に断りがない限り、標準条件は `20000` 反復（段階/回）・`7` サンプル・`2000` 事前実行（warmup）です。

## コマンド一覧

```text
python tools/performance-check/script/check_runtime_performance.py
python tools/performance-check/script/check_player_ui_performance.py
python tools/performance-check/script/check_gdscript_fixed_mobs.py
python tools/performance-check/script/check_gdscript_combatant.py
python tools/performance-check/script/check_gdscript_battle_session.py
python tools/performance-check/script/check_gdscript_battle_session.py --with-speeds
python tools/performance-check/script/check_gdscript_battle_session.py --with-statuses
python tools/performance-check/script/check_gdscript_normal_attack.py
python tools/performance-check/script/check_gdscript_basic_defend.py
python tools/performance-check/script/check_gdscript_physical_skill.py
python tools/performance-check/script/check_gdscript_physical_action.py
python tools/performance-check/script/check_gdscript_magic_skill.py
python tools/performance-check/script/check_gdscript_magic_action.py
python tools/performance-check/script/check_gdscript_magic_action.py --self-damage
python tools/performance-check/script/check_gdscript_magic_action.py --drain-mp
python tools/performance-check/script/check_gdscript_magic_action.py --heal
python tools/performance-check/script/check_gdscript_self_damage_magic.py
python tools/performance-check/script/check_gdscript_drain_mp_skill.py
python tools/performance-check/script/check_gdscript_heal_skill.py
python tools/performance-check/script/check_gdscript_speed_buff.py
python tools/performance-check/script/check_gdscript_speed_skill.py
python tools/performance-check/script/check_gdscript_speed_update.py
python tools/performance-check/script/check_gdscript_speed_state.py
python tools/performance-check/script/check_gdscript_status_cure.py
python tools/performance-check/script/check_gdscript_status_cure.py --cure-heal
python tools/performance-check/script/check_gdscript_status_cure.py --status-state
python tools/performance-check/script/check_gdscript_status_cure.py --session-status
python tools/performance-check/script/check_gdscript_status_cure.py --status-apply
python tools/performance-check/script/check_gdscript_status_cure.py --status-apply-state
python tools/performance-check/script/check_gdscript_status_cure.py --roster-status-apply
python tools/performance-check/script/check_gdscript_status_cure.py --session-status-apply
python tools/performance-check/script/check_gdscript_status_cure.py --cure-action
python tools/performance-check/script/check_gdscript_status_cure.py --cure-context
python tools/performance-check/script/check_gdscript_status_physical.py
python tools/performance-check/script/check_gdscript_status_physical.py --context
python tools/performance-check/script/check_gdscript_status_physical.py --preflight
python tools/performance-check/script/check_gdscript_status_stats.py
python tools/performance-check/script/check_gdscript_status_turn_order.py
python tools/performance-check/script/check_gdscript_status_physical_action.py
python tools/performance-check/script/check_gdscript_end_turn_status.py
```

## Python ランタイム・UI

- `check_runtime_performance.py`: 専用 fixture による既存 Python runtime（コマンドルーティング、フィールド・戦闘コア等）の性能を測定し、大きな退行を検出します（CI の `project-integrity` および `local-ci` で実行）。
- `check_player_ui_performance.py`: 保存先へアクセスせず専用 fixture を用いてキャッシュ済み Player 画面（タイトル・24 野生個体のフィールド・8 体戦闘）の CPU 描画時間を測り、画面ごとの予算超過を検出します。

## フィールド・個体・Session 基本動作

- `check_gdscript_fixed_mobs.py`:
  - The GDScript fixed-mob guard requires `KADOKA_GODOT_EXECUTABLE` and measures real headless Godot update + snapshot for 24 actors (20,000 iterations / 7 samples / 2,000 warmup; median <= 2ms). It uses private fixtures and does not measure drawing, I/O, window FPS, or exported builds. Missing Godot is Unverified with exit 2, never a successful substitute.
  - It also measures dialogue selection + plain effect generation for the last of 24 actors with five cards (median <= 100us), including repeated deck refills. This is not timing of keyboard delivery or text rendering.
- `check_gdscript_combatant.py`:
  - The GDScript combatant guard measures eight battle-only resource states (init + damage + MP + flee + snapshot + living) in real headless Godot: 20,000 iterations / 7 samples / 2,000 warmup, median <= 1ms. It does not execute a battle round, AI or scene, and never changes save/content files. Missing Godot exits 2 as Unverified. These tools remain outside Player runtime imports.
  - It also measures base-speed round planning plus one latest-resource eligibility check for eight combatants (same standard counts, median <= 2ms). It does not time eight actions, attack/AI resolution, an executed round, rendering or I/O.
- `check_gdscript_battle_session.py`:
  - Default: The GDScript battle-session guard measures one next/claim/zero-resource/finish stage in an eight-actor session (20,000 iterations / 7 samples / 2,000 warmup, median <= 2ms), amortizing one new round plan every eight stages. State initialization is outside timing. This is not eight resolved actions, a real battle round, AI, rendering, I/O or export.
  - `--with-speeds`: 参加者速度を保持する Session の性能を確認します。標準 20000 段階・7 サンプル・2000 段階事前実行で、状態と倍率 2/0.75 を持つ八体の正常ラウンド計画を八段階ごとに含め、一段階中央値 2000us 以内と固定入力/最終資源/状態/速度/実順序を要求します。高速拒否は合格にせず、初期構築・I/O・AI・描画は計測外、Godot 未指定は終了コード 2 の未検証です。[Session速度保持契約](../../docs/GDScript戦闘Session速度保持契約.md)に初期条件・読取・未接続範囲を記載しています。
  - `--with-statuses`: 状態付き八体の Session ラウンド開始（8 段階ごとの補正順序を含む 1 行動段階）を標準回数・一段階中央値 2000us 以内で照合します。詳細は[状態補正行動順契約](../../docs/GDScript状態補正行動順契約.md#sessionの状態付きラウンド開始)を参照してください。

## 通常攻撃・防御・物理スキル

- `check_gdscript_normal_attack.py`:
  - The GDScript normal-attack guard measures one next/validate/claim/actual-HP/finish action in an eight-actor session (20,000 iterations / 7 samples / 2,000 warmup, median <= 3ms), amortizing a round plan every eight actions. HP persists; content preparation and state initialization are outside timing. It does not select AI actions, render a battle, measure eight complete actions together or touch saves. Missing Godot exits 2 as Unverified.
- `check_gdscript_basic_defend.py`:
  - The basic-defend guard cycles four explicit defend actions then four actual guarded attacks in an eight-actor Session. It measures one stage (20,000 iterations / 7 samples / 2,000 warmup; median <= 3ms), amortizing plan and terminal guard clearing every eight stages. It also checks actual HP loss and final guard=1 without resetting resources. This is not AI, a complete skills runtime, rendering, I/O, export or all eight actions timed as one. Nonstandard total counts must end on an eight-stage boundary to verify terminal clearing.
- `check_gdscript_physical_skill.py` / `check_gdscript_physical_action.py`:
  - 純粋な物理スキル予測および実 MP/HP 適用を伴う物理スキル行動を実 Godot で計測します。

## 魔法・回復・吸 MP・自傷スキル

- `check_gdscript_magic_skill.py`:
  - 単体魔法の性能検査は、実 Godot の純粋予測 1 回を 20000 回・7 サンプル・2000 回の事前実行で測定します。中央値 3000us 以内、期待した HP/MP 予測、入力不変のすべてを確認します。実 MP 消費・描画・ファイル読込は計測しません。Godot 未指定時は終了コード 2 の未検証です。対応範囲と失敗対応は[魔法予測契約](../../docs/GDScript魔法スキル予測契約.md)を確認してください。
- `check_gdscript_magic_action.py` (default):
  - 単体魔法行動の性能検査は、8 体 Session の次行動取得から検証・claim・実 MP/HP 適用・finish までを 1 行動ずつ測ります。標準 20000 回・7 サンプル・2000 回 warmup、中央値 3000us 以内と累積 MP 消費・通常/無効/吸収/強耐性の HP 変化を確認します。8 行動ごとのラウンド準備を含めますが、起動・読込・初期再構築・描画・AI・保存は計測しません。Godot 未指定は終了コード 2 の未検証、診断・資源不一致・時間超過は失敗です。[魔法行動契約](../../docs/GDScript魔法スキル行動契約.md)で入力と失敗条件を確認してください。
- `check_gdscript_magic_action.py --self-damage`:
  - 自傷魔法の実適用性能は、専用 8 体の 1 行動を標準 20000 回・7 サンプル・2000 回の事前実行で測り、中央値 3000us 以内と累積 MP 消費・敵 HP 効果・術者 HP 代償を確認します。全員の生存を維持する専用 MOD 率 1e-9 を使い、正規率 0.1 と HP1 下限は回帰テストへ分けます。実セーブ・描画・AI の性能は測りません。入力・資源・失敗対応は[自傷魔法行動契約](../../docs/GDScript自傷魔法行動契約.md)を確認してください。
- `check_gdscript_magic_action.py --drain-mp`:
  - 吸 MP 魔法の実適用性能は、専用 8 体の 1 行動を標準 20000 回・7 サンプル・2000 回の事前実行で測り、中央値 3000us 以内、各行動の実 MP 移転・8 体の累積資源・HP 変化を確認します。専用係数 0.7 を使い、無効/吸収では MP を奪いません。初回の満タン回復で味方 2 体が各 2MP を回復できないため、累積 MP 純減は総行動数×消費 MP5 に 4 を加えた量です。総反復数が 8 未満または 8 の倍数でない設定は拒否します。実セーブ・描画・AI の性能は測りません。入力と失敗対応は[吸MPスキル行動契約](../../docs/GDScript吸MPスキル行動契約.md)を確認してください。
- `check_gdscript_magic_action.py --heal`:
  - 単体 HP 回復の実適用性能は、専用 8 体の次行動取得から実 MP 消費・実 HP 回復・予約完了までを標準 20000 回・7 サンプル・2000 回事前実行で測り、中央値 3000us 以内と 8 体の累積 HP/MP を確認します。全反復で回復する専用 MOD 率 1e-9 を使い、満 HP での MP 消費・正規回復率は回帰テストへ分けます。実セーブ・描画・AI は測りません。入力と失敗対応は[回復スキル行動契約](../../docs/GDScript回復スキル行動契約.md)を確認してください。
- `check_gdscript_self_damage_magic.py`:
  - 自傷付き魔法の純粋予測は、通常魔法と同じ 20000 回・7 サンプル・2000 回の事前実行で測ります。時間上限 3000us に加え、敵 HP・術者 HP 代償・残 MP の期待値と元入力の保持を確認します。実資源更新や描画は測りません。Godot 未指定は終了コード 2 の未検証です。入力と失敗時の確認方法は[自傷魔法予測契約](../../docs/GDScript自傷魔法予測契約.md)を参照してください。
- `check_gdscript_drain_mp_skill.py`:
  - 吸 MP 付き魔法の純粋予測性能は、標準 20000 回・7 サンプル・2000 回の事前実行で予測 1 回を測り、中央値 3000us 以内、敵 HP975・術者 MP19・敵 MP66、敵 MP 喪失/術者 MP 回復がともに 14 と元入力の保持を確認します。起動・読込・実資源更新・描画・AI は測りません。Godot 未指定は終了コード 2 の未検証です。入力と失敗対応は[吸MPスキル予測契約](../../docs/GDScript吸MPスキル予測契約.md)を確認してください。
- `check_gdscript_heal_skill.py`:
  - 単体 HP 回復の純粋予測性能は、標準 20000 回・7 サンプル・2000 回の事前実行で予測 1 回を測り、中央値 3000us 以内、回復上限量 220・実回復 100・残 HP1000/MP4 と元入力の保持を確認します。起動・読込・実資源更新・描画・AI は測りません。Godot 未指定は終了コード 2 の未検証です。入力と失敗対応は[回復スキル予測契約](../../docs/GDScript回復スキル予測契約.md)を確認してください。

## 速度強化スキル・一時速度状態

- `check_gdscript_speed_buff.py`:
  - 速度強化スキルの純粋予測性能は、標準 20000 回・7 サンプル・2000 回事前実行で予測一回を測り、中央値 3000us 以内と倍率 1.5・期間上下限 3/6・消費後 MP5・対象方針・元 MP10・入力保持・要求と一致する反復条件を要求します。抽選・対象選択・実資源更新・起動/I/O・AI・描画・保存は計測しません。Godot 未指定は終了コード 2 の未検証です。入力と拒否後の修正方法は[速度強化スキル予測契約](../../docs/GDScript速度強化スキル予測契約.md)を確認してください。
- `check_gdscript_speed_skill.py`:
  - 速度強化スキル行動の性能は、標準 20000 段階・7 サンプル・2000 段階事前実行で、八行動ごとの新規 Session 構築から終端経過までを含む一段階中央値 3000us 以内を要求し、固定八体の最終数値/速度・最後の結果・全正常件数を独立照合します。Godot 未指定は終了コード 2 の未検証です。[速度強化スキル行動契約](../../docs/GDScript速度強化スキル行動契約.md)に条件を記載しています。
- `check_gdscript_speed_update.py`:
  - 取得済み予約による速度実付与と終端復元の性能は、標準 20000 段階・7 サンプル・2000 段階事前実行で、八行動ごとの新規八体構築・予約取得・実付与・再送拒否・全保持確認・完了・八体の終端復元を含む一段階中央値 3000us 以内を要求します。固定入力/期限前の各段階/終端の復元倍率と期間/全正常件数を独立照合し、no-op・高速拒否・早期減算・復元漏れは合格にしません。起動/I/O・MP 消費・AI・描画・保存は計測外で、Godot 未指定は終了コード 2 の未検証です。[予約付き速度強化契約](../../docs/GDScript予約付き速度強化契約.md)に呼出条件と未接続範囲を記載しています。
- `check_gdscript_speed_state.py`:
  - 一時速度強化の保持性能は、新しい一所有者の開始・三付与・三回経過の七操作を、標準 20000 回・7 サンプル・2000 回事前実行で反復し、全中間状態・全反復件数と中央値 3000us 以内を照合します。高速な拒否や更新欠落は合格にせず、Godot 未指定は終了コード 2 の未検証です。Session・行動・AI・描画・起動/I/O・保存は計測しません。入出力と未接続範囲は[一時速度強化保持契約](../../docs/GDScript一時速度強化保持契約.md)で確認してください。

## 状態異常・治療・付与・能力値補正・終端

- `check_gdscript_status_cure.py` (区分なし):
  - 状態異常一つの治療予測性能を測ります。解除不可 2 件を飛ばした毒一件の治療予測を標準 20000 回・7 サンプル・2000 回事前実行で測り、中央値 3000us 以内・毒だけの除去・元一覧保持を確認します。起動/読込・実治療・描画・AI は測りません。Godot 未指定は終了コード 2 の未検証です。入力と失敗対応は[状態治療予測契約](../../docs/GDScript状態治療予測契約.md)を確認してください。
- `check_gdscript_status_cure.py --cure-heal`:
  - 治療付き HP 回復の予測性能を測ります。HP990/1000・MP10 から回復上限 30/実回復 10・残 HP1000/MP6 と毒一件の解除・入力保持を照合します。20000 回・7 サンプル・2000 回事前実行で一回中央値 3000us 以内を確認し、治療単体は区分なしで再測定できます。実 Session 治療・描画・AI は測らず、具体的な入力と拒否は[治療付き回復予測契約](../../docs/GDScript治療付き回復予測契約.md)を確認してください。
- `check_gdscript_status_cure.py --status-state`:
  - 戦闘状態一覧の保持/更新性能を測ります。各反復で新しい四件状態の開始→非破壊予測→読取→毒一件の実治療→読取を実行します。標準 20000 回・7 サンプル・2000 回事前実行で、中央値 3000us 以内・開始/予測後四件・実治療後三件・原本保持を照合します。Session・起動/I/O・保存・描画・AI は測りません。Godot 未指定は終了コード 2 の未検証です。入力と拒否対応は[戦闘状態一覧契約](../../docs/GDScript戦闘状態一覧契約.md)を確認してください。
- `check_gdscript_status_cure.py --session-status`:
  - 状態付き Session 開始の性能を測ります。各反復で八体を新規開始し、個別/全体状態と数値 snapshot を読み取ります。標準 20000 回・7 サンプル・2000 回事前実行で中央値 3ms 以内と、固定参加者/初期状態の実結果・原本保持が成功条件です。従来カーソルとは別の開始ライフサイクルで、治療行動・AI・描画・I/O・実セーブは含みません。詳細は[状態保持契約](../../docs/GDScript戦闘Session状態保持契約.md)を参照してください。
- `check_gdscript_status_cure.py --status-apply`:
  - 状態一件の非破壊付与予測を測ります。四件の状態に対するネスト付き出血の成功予測を標準 20000 回・7 サンプル・2000 回事前実行で測り、一予測中央値 3000us 以内・確率 0.5・五件の結果一覧・固定原本保持を成功条件とします。拒否や重複だけの高速結果は通過しません。実状態/Session 更新・保存・AI・描画・I/O は測りません。Godot 未指定は終了コード 2 の未検証です。入力と失敗対応は[付与予測契約](../../docs/GDScript状態付与予測契約.md)を確認してください。
- `check_gdscript_status_cure.py --status-apply-state`:
  - 個体の一件実付与の性能を測ります。各反復で四件の新規開始・付与準備・予測/読取・出血一件追加/読取・判定値なしの同 ID 再付与/読取を行います。標準 20000 回・7 サンプル・2000 回事前実行で一サイクル中央値 3000us 以内と、固定原本/初期四件/予測非変更/更新後五件/重複後五件を照合します。構築/準備/読取は含め、I/O・Session・描画・AI・保存は測りません。Godot 未指定は終了コード 2 の未検証です。入力と拒否対応は[状態一覧契約](../../docs/GDScript戦闘状態一覧契約.md#最新一覧への一件付与)を確認してください。
- `check_gdscript_status_cure.py --roster-status-apply`:
  - 参加者状態集合の対象一体付与を測ります。各反復で同 ID の両陣営各四体を開始し、enemies/member_2 だけへの準備/予測/読取/出血一件追加/同 ID 重複/個別全体読取を測ります。標準 20000 回・7 サンプル・2000 回事前実行で一サイクル中央値 3000us 以内、対象一体三件→四件・他七体三件保持・固定原本と全実結果一致を照合します。構築/保持/読取は含み、I/O・Session 予約/攻撃・AI・描画・保存は測りません。Godot 未指定は終了コード 2 の未検証です。入力と拒否対応は[参加者状態付与契約](../../docs/GDScript参加者状態付与契約.md)を確認してください。
- `check_gdscript_status_cure.py --session-status-apply`:
  - 取得済み予約の状態付与を測ります。八行動ごとの新規八体構築/初回順序込みで、予約提示/取得・敵一体への実付与・同予約の別対象への再判定拒否・個別/全体読取・完了を測ります。標準 20000 回・7 サンプル・2000 回事前実行で、一判定中央値 3000us 以内と全反復確認数/最終八体四状態/数値不変/固定原本を照合します。iterations と warmup は八の倍数が必要です。起動/I/O・MP 消費・攻撃計算・耐性再構築・AI・描画・保存は測りません。Godot 未指定は終了コード 2 の未検証です。入力と拒否対応は[予約付き付与契約](../../docs/GDScript予約付き状態付与契約.md)を確認してください。
- `check_gdscript_status_cure.py --cure-action`:
  - 治療付き回復の実適用性能を測ります。標準 20000 回・7 サンプル・2000 回事前実行で、八行動ごとの新規構築を含む一行動中央値 3000us 以内と、全行動の実 HP1 回復/MP6 消費/毒解除・固定八体の最終資源/状態・原本保持が成功条件です。総行動数は八の倍数が必要です。AI・描画・I/O・実セーブは計測しません。[実治療契約](../../docs/GDScript治療付き回復行動契約.md)を確認してください。
- `check_gdscript_status_cure.py --cure-context`:
  - 治療付き回復の準備済み定義選択を測ります。八体/千件の準備済み索引からの選択だけを標準 20000 回・7 サンプル・2000 回事前実行で測り、中央値 3000us 以内・正常定義・参加数/索引数・入力/準備保持を確認します。初期状態検証/索引構築・起動/I/O・実更新・Session・描画・AI は計測しません。Godot 未指定は終了コード 2 の未検証です。入力・境界・再試行方法は[準備契約](../../docs/GDScript治療付き回復準備契約.md)を参照してください。
- `check_gdscript_status_physical.py` (区分なし):
  - 付与付き物理の純粋予測を測ります。共用起動/診断へ委譲し、標準 20000 回・7 サンプル・2000 回事前実行で、一予測中央値 3000us 以内と固定原本・79 ダメージ/残 HP921/MP97/出血一件成功を照合します。致死/重複/拒否だけの高速結果は通過しません。起動/I/O・一覧 prepare・実更新/予約・能力/耐性再構築・AI・描画・保存は測りません。Godot 未指定は終了コード 2 の未検証です。条件と拒否対応は[専用予測契約](../../docs/GDScript状態付与付き物理予測契約.md)を確認してください。
- `check_gdscript_status_physical.py --context`:
  - 付与付き物理の準備済み索引からの選択を測ります。標準 20000 回・7 サンプル・2000 回事前実行で一選択中央値 3000us 以内、固定八体/千定義・付与定義・装備倍率 2/加算 3・初期状態/耐性・数値六キーと原本保持を照合します。準備/索引構築・I/O・実 HPMP/状態更新・予約・AI・描画・保存は測りません。拒否だけの高速結果は通過せず、Godot 未指定は終了コード 2 の未検証です。入出力と未接続範囲は[実行準備契約](../../docs/GDScript状態付与付き物理準備契約.md)を確認してください。
- `check_gdscript_status_physical.py --preflight`:
  - 付与付き物理の最新予約/資源/状態の非消費検査を測ります。標準 20000 回・7 サンプル・2000 回事前実行で一検査中央値 3000us 以内と、固定八体/千定義・成功選択/最新状態・満資源/提示予約の保持を照合します。高速拒否だけでは通過しません。準備/索引作成・起動/I/O・実行/能力補正・AI・描画・保存は測りません。Godot 未指定は終了コード 2 の未検証です。入出力/拒否/未接続範囲は[開始/検査契約](../../docs/GDScript状態付与付き物理検査契約.md)を確認してください。
- `check_gdscript_status_stats.py`:
  - 状態能力値補正の性能検査は、四状態・重複出血・一時速度倍率 1.5 を含む固定入力から防御 45・速度 55 を予測し、入力保持も照合します。標準計測は 20000 回・7 サンプル・2000 回事前実行で、一予測中央値 3000us 以内が合格条件です。起動/I/O・戦闘行動・AI・描画・保存を含めません。専用 CLI は Godot 未指定時に終了コード 2 を返し、未検証として扱います。入力と拒否対応は[状態能力値補正契約](../../docs/GDScript状態能力値補正契約.md)で確認してください。
- `check_gdscript_status_turn_order.py`:
  - 状態補正済み行動順の性能を検査します。同 ID の両陣営各四体・四状態・重複出血・倍率 1.5/0 と同速を含む正常計画を反復し、固定入力・全速度・安定順序・原本保持を独立期待値へ照合します。標準 20000 回・7 サンプル・2000 回事前実行で一計画中央値 3000us 以内を要求します。起動/I/O・Session・行動・AI・描画・保存は計測せず、Godot 未指定は終了コード 2 の未検証です。入力と拒否対応は[状態補正行動順契約](../../docs/GDScript状態補正行動順契約.md)で確認してください。
- `check_gdscript_status_physical_action.py`:
  - 状態付与付き物理の実行性能を検査します。八体/千定義・八行動ごとの新規構築込みで、実 MP 消費・ダメージ・出血・予約完了/再送拒否を測ります。固定入力/最終資源/状態と確認件数を照合し、標準 20000 回・7 サンプル・2000 回事前実行で一行動中央値 3000us 以内を要求します。起動/I/O・AI・描画・保存は測りません。Godot 未指定は終了コード 2 の未検証です。API と内部失敗時の制限は[専用行動契約](../../docs/GDScript状態付与付き物理行動契約.md)で確認してください。
- `check_gdscript_end_turn_status.py`:
  - 出血付き八体のラウンド終端適用を実 Godot で測り、固定適用結果（最大 HP100 の 2%＝2 ダメージ、同ラウンド重複適用の拒否）と一バッチ中央値 3000us 以内を照合します。詳細は[終了時状態ダメージ契約](../../docs/GDScript終了時状態ダメージ契約.md)を確認してください。
