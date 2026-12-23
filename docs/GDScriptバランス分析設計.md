# GDScriptバランス分析設計

## 要約

- 目的: Python 版 `balance_analyzer.py` の機能（非学習の1対1戦闘を繰り返し、種族の勝率・順位と Lv100 基準の調整候補を出す）を、Godot 版の戦闘契約の上で実行できるようにする。
- 状態: 実装済み（Godot 版。`gdscript/application/balance_analysis.gd` と入口 `gdscript/tests/run_balance_analysis.gd`）。
- 最終確認日: 2026-12-23
- 関連: [バランス調整ツール機能説明書](バランス調整ツール機能説明書.md)、[GDScript戦闘Session契約](GDScript戦闘Session契約.md)、[GDScriptスキル選択契約](GDScriptスキル選択契約.md)

## 背景

`balance_analyzer.py`（2026-09-09 追加、Python 時代）は、Godot 移行の際に移植されませんでした。Godot 側には同等のバランス集計がありません。利用者の指示により、Godot 側へ移植します。Python 版は Godot 完成まで変更しません。

## 範囲

含むもの。

- 種族の全組み合わせ（順不同の対）× 同レベル帯（既定 1, 25, 50, 75, 100）の1対1戦闘を、学習無効で繰り返す。
- 勝敗・引分・平均ラウンドの集計、順位（勝率、勝数、種族IDの順）。
- Lv100 基準の能力値候補と耐性候補の提案（Python 版と同じ判定式）。
- 出力は Python 版と同じ形の JSON（`schema_version`、`kind: balance_analysis`、`matchups`、`rankings`、`recommendations`）。
- 戦闘の再現用 seed（対戦ごとに seed を記録）。

含まないもの。

- 能力値・スキル・耐性データの自動書換え（提案は候補であり、適用は担当者が行う）。
- 戦闘画面・UI への接続。
- Python 版との数値の一致（後述の決定を参照）。

## 決定

1. **乱数は Godot 側の RNG を使う。** Python の `random.Random` と Godot の乱数は一致しない。そのため、結果は Godot 側の seed に対してだけ再現する。Python 版との数値一致は目標にしない。
2. **戦闘は既存の Godot 契約を使う。** 戦闘の進行・行動順・AI選択は、`BattleSession` とスキル選択契約（`skill_choice_contract.gd`）に任せる。分析専用の戦闘ロジックは作らない。
3. **学習は無効。** Python 版の `learning_enabled=False` と同じ扱いにする。
4. **提案の判定式は Python 版と同じにする。** 対戦数、勝率のずれ、信頼度、耐性スコア（`weak -1 / normal 0 / strong 1 / immune 2 / absorb 3`）を同じ閾値で使う。閾値は変えない。
5. **出力形式は Python 版と揃える。** 既存の調整担当者の手順を変えないため。
6. **実行入口は headless の Godot スクリプトにする。** 戦闘画面を起動せず、`godot --headless` で動かす。

## 処理の流れ

1. 種族一覧を読み、未知の種族IDを拒否する。2種未満は拒否する（Python 版と同じ）。
2. レベル帯ごとに、順不同の対を作る。
3. 対戦ごとに、`battles_per_pair` 回、seed を生成して1対1戦闘する。
4. 各戦闘は `max_rounds` まで進める。勝者なしで上限ラウンドに達した場合は引分とする。
5. 対戦結果を集計し、順位を作る。
6. 勝率と対戦数から Lv100 の提案を作る。
7. JSON を出力する（既定は `reports/balance_report.json`）。

## 確定事項（旧・未決事項）

- **戦闘の進め方:** 確定。画面なしで1ラウンドずつ進める専用の入口はありません。
  `battle_scene_application.gd:116-157` の `_advance` と同じ状態機械を、`balance_analysis.gd` の `_fight` が呼び出し側として実行します。
  行動の計算は `battle_session_application.gd` の `resolve_*` 入口に任せ、分析専用の戦闘計算は持ちません。
  勝者の判定は `battle_scene_application.gd:424-437` と同じ順です（敵側に生存者がなければ味方側の勝ち）。上限ラウンドに達した場合は引分です。
- **敵のAI:** 確定。敵味方とも、`battle_scene_application.gd:135` の `enemy_skill` に相当する選択を `skill_choice_contract.gd:30` の `choose` で行います。
  本番側に `choose` の呼出元はまだありません。画面版は `attack`/`defend` だけを `_resolve` で解決します（`battle_scene_application.gd:342-365`）。
  分析側が候補（習得済み・MP足りる・解決契約あり）と事前乱数列（候補数×3＋2）を組み立てます。
  AI設定は `monster_record_contract.gd:35` の `default_ai(ai_profile)`、個体は同 `:62` の `create_record` で作ります。学習は更新しないため無効です。
  `context_tags` は、`default_ai` の `context_preferences` が空で採点に影響しないため空にします。
- **能力値の基準:** 確定。`content_repository.gd:157` の `load_progression` で読んだ stats.json と skills.json を使います。
  それを `monster_progression.gd:22` の `rebuild(stats, skills, 100)` に渡します。
  その `stats` を Lv100 の能力値とします。Python 版の `stats_at(species, 100)` と同じく、選択・装備を含まない基礎値です。
  全種族の一覧は、Python 版 `list_species_ids`（`repository.py:213`）と同じく `data/species/*/species.json` を持つフォルダ名の昇順です。
  提案の平均は、選択した種族ではなく全種族で取ります。
- **実行時間:** 確定: 既定値（5レベル帯、20戦、全8種族、2800戦）は約67秒（headless、同じ値を2回実測）です。読込結果は分析の間だけ `balance_memo_repository.gd` で共用します。
- **解決契約のないスキル:** Godot の戦闘契約に解決入口がないスキルは候補から外します。
  対象は、`focus`・`cheer`・`baishiru` の攻撃強化、`counter`・`protect`、回避系 `vanish`・`avoid_light`・`fluid_defense`、`dice_strike`・`dice_magic`、フィールド専用です。
  除外した習得スキルは出力の `unsupported_skills` に、解決契約の拒否回数は `resolver_rejections` に残します（Python 版にないキーの追加）。
  核になるスキルを失う種族（例: `dice_slime`、`hero`）の勝率は、Python 版の傾向と一致しない可能性があります。
  戦闘契約に入口が追加されるまで、この2種の順位は参考値として扱います。

## テスト

- 単体: 順位の並び順、勝率の丸め、信頼度の判定、耐性スコアの値を、表形式の入力で検査します。
- 結合: 同じ seed で2回実行し、出力 JSON が完全に一致することを確かめます。
- 形式: 出力の必須キー（`schema_version`、`kind`、`matchups`、`rankings`、`recommendations`）を検査します。
- 収支: 手計算した小さな入力で、費用・好物・売値・勝ちなしの行が合うこと。同じ seed で同じ結果になること。`economy` を除いた出力が、追加の前と同じこと。
- 制約: 学習が無効であることと、提案が自動適用されないことを確かめます。

## 制約

- 分析は戦闘の結果を集計するだけで、データを書き換えません。
- 既存の戦闘契約を変えません。必要な変更が出た場合は、この設計書を先に更新します。
- 結果は Godot 版の seed に対してだけ再現します。Python 版の結果と比べるときは、勝率の傾向で判断します。

## お金の収支

敵のお金と店の値段を決めるため、1回の勝利で得る額と、減ったHPを店の果物で戻す費用を比べます（Issue #378）。

- 出力の最上位に `economy` を1つ足します。既存のキーと値、乱数の引き方は変えません。
- 1行は「レベル・自分の種族・敵の種族」の組です。1つの対戦から、左右を入れ替えた2行を作ります。
- 並びは、レベル（指定順）、自分の種族ID、敵の種族IDの昇順です。

| キー | 意味 |
| --- | --- |
| `level`、`species_id`、`enemy_species_id` | 行の組 |
| `wins` | 自分が勝った回数 |
| `average_hp_loss_rate` | 勝った戦闘で減ったHPの割合の平均（0〜1）。勝ちが無い時は `null` |
| `gold` | 敵1体のお金（`drops.json` の `gold`。無い種族は0） |
| `expected_drop_value` | 落とす道具の「確率×売値」の合計（売値が無い道具は0） |
| `recovery_item_id`、`recovery_cost` | 最も安く戻せる果物と、減った割合を戻す費用。勝ちが無い時と、店で買える回復の果物が無い時は `null` |
| `net_gold` | `gold + expected_drop_value - recovery_cost`。勝ちが無い時と、店で買える回復の果物が無い時は `null` |

- 回復の費用は「減った割合 ÷ 果物の回復率 × 買値」です。果物の回復率は、好物なら好物の率を使います。個数は切り上げず、何度も戦った時の平均として扱います。
- 戻せる果物は、店で買えて、`fruits.json` に回復率がある道具です。同じ費用なら道具IDの昇順で選びます。小数の丸め誤差で順番が変わらないよう、差が1e-9以下なら同じ費用とみなします。複数の店で買える時は、最も安い値段です。
- ドロップ表（`data/items/drops.json`）に不正な部分がある時は、分析を失敗にします。戦闘では、不正な部分だけを除いて続けます。分析では、除いた結果が「報酬なし」に見え、値段の判断を誤るためです。`DropTable.issues` が検査し、`tables`・`fixed`・`gold` のどこが不正かを返します。項目が無い時は、正しい表として扱います。
- 売値は、複数の店で違う時、最も高い値段です。
- `drops.json` の `fixed`（必ず渡す道具）は、期待値に含めません。いまは空です。
- 確率が1を超える行は、1として数えます。
- 割合は小数4桁、お金は小数2桁に丸めます。
- 店・果物・ドロップのファイルが読めない時は、0とみなさず分析を失敗にします。誤った収支で値段を決めないためです。
- 分析は1対1です。味方が複数いる実際の戦闘では、減るHPはこれより小さくなります。そのため、収支は厳しめの見積もりです。

## ADR（判断の記録）

- **決定:** Python 版と数値を一致させず、Godot の RNG と戦闘契約を使う。
- **理由:** 乱数の仕組みが違うため、一致は保証できません。戦闘契約を二重に持つと、保守が難しくなります。
- **代替案:** Python 版の乱数を Godot で再現する。実装が重く、戦闘契約との乖離を生むため採用しません。
