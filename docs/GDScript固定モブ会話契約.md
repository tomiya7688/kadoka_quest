# GDScript固定モブ会話契約 (#223)

正本はPython `FixedMobController.next_dialogue` と `FieldEventApplication.resolve_interaction`。map.jsonの固定モブdialogue配列をread-onlyで使い、新しいJSON形式を作らない。

## 責務と規則

- `engine/dialogue_deck.gd`: 文字列カードの検証、空白除去、一巡/再抽選。shuffle注入型でファイル/時計/UIへ依存しない。
- `engine/fixed_mob_controller.gd`: 各モブの独立したカード残数/前回台詞と、話しかけた際の向きを所有。移動と同じRNGアダプタを使う。
- `application/field_session.gd`: プレイヤーの正面マスだけからモブを選び、なければ従来のイベント選択へ戻る。同じ場所にモブとイベントがあればモブ優先。
- Scene: Enter/Space/Eの押下だけを接続し、plain結果をstatusへ表示。key echoは消費しない。描画はカードを引かない。管理modal中は従来の入力停止を守る。

空白を除いた有効カードを残りプールへ複写しshuffleする。プール末尾をpopし、全カード消費まで再抽選しない。補充後の末尾が前回台詞と同じで2枚以上なら先頭と末尾を入れ替える。Pythonの現在の選択順に一致させる。単一カードは同じ台詞を繰り返す。重複カードは原本どおり残すため、内容が同じカードの連続まで完全回避する保証ではない。

空白除去はPython str.strip()と同じUnicode空白（全角/ノーブレーク等を含む）。台詞内部の空白やゼロ幅文字を勝手に除去しない。shuffleのseed列はPython/Godotで互換ではないため、検証は同じ方向/カード順を注入する。

## 正面停止と表示

話しかけるとモブの向きをプレイヤー向きの反対へ変える（left/right、front/back）。これによりプレイヤーがモブの正面マスにいる限り、既存controllerはRNGを消費せず移動しない。周期の締切は更新され、離れた後に次の締切で通常移動する。追いつき連打はない。既に開始した180msの表示補間と整数マス占有は従来の契約どおり。

会話の表示はmodalではなくstatus。移動キーで離れられ、別モブの時間更新は止めない。正面でなければ隣接していても話しかけない。住処のまる/かどかは取得/所有状態を理由に非表示にしない。

## 失敗と未移植

未設定、非配列、非文字列カード、有効カードなしは理由付き失敗。RNG/カードを消費せず、UIに理由を表示する。Pythonの不正型の文字列化や「……」fallbackは流用せず、Issueの明示診断条件を優先した。方向の変更は不正デッキの相手にも適用し、通常の正面停止は維持する。

interactionがtalk以外なら理由付き未移植で、会話カード/RNGを消費しない。ただし `battle` は下の「戦闘になる固定モブ」のとおり、会話も乱数も消費せず戦闘の要求を返します。会話後の消滅設定があるtalkは台詞を表示し、下の「会話後の消滅」のとおり、実際に除去して必要なら記録を保存する。条件付き戦闘セリフ、湧き場の7文字暗号/仲間取得は別単位。

## 戦闘になる固定モブ

正本はPython `FieldEventApplication.resolve_interaction` の `npc_battle` と `Game.start_wild_battle(..., fixed_mob_id=...)`・`Game.return_to_field`。

- `fixed_mob_controller.talk` は、`interaction: "battle"` の固定モブに対して会話カードも乱数も消費せず、`kind: npc_battle` と `npc_id`・`name`・`species_id`・`level`（1〜100に収める）を返します。向きの反転はtalkと同じです。
- `field_application` は `npc_battle` を受けると、自身の `start_wild_battle` と同じ処理で敵1体の戦闘を始めます。敵はその種族・そのレベル（下限と上限を同じにした出現項目）で、開始後の文言は野生と同じ「（名前） が現れた。」になります。
- 戦闘中は固定モブをマップから消しません。勝利して「フィールドへ戻る」を押した時に、その固定モブへ `despawn_after_interaction`（旧 `despawn_after_talk`）が付いていれば、[会話後の消滅](#会話後の消滅)と同じ入口で取り除き、`respawn_on_map_enter` が偽なら記録を保存します。
- 敗北・逃走では取り除きません。レベルは固定モブの `level` を使い、`encounter_context` は地図の値に従います（Python版と同じ）。

## 会話後の消滅

正本はPython `Game.despawn_fixed_mob`・`FieldProgressStore.mark_despawned`。map.jsonの固定モブに `despawn_after_interaction`（旧名 `despawn_after_talk`）があると、会話の後にそのモブをマップから取り除きます。

- `engine/fixed_mob_controller.gd` の `despawn` は、参照が同じ個体を一覧・会話の状態・移動の記録から同じ位置のまま取り除き、消滅のキー（`地図ID:モブID`）と、入り直しても消えたままかを返します。idの無い固定モブは記録せず、入り直すと戻ります（キーが `地図ID:` で終わり、同じ地図の他のid無しの個体まで消えるのを防ぐため）。
- `application/field_session.gd` の `despawn_fixed_mob` は、`respawn_on_map_enter` が偽の個体だけ、キーを `despawned_fixed_mobs` へ重複なく加えます。残るモブには触れません。
- `application/fixed_mob_despawn.gd` の `apply` が、セッションの除去と、`field_persistence.save_despawned` による保存を仲介します。保存ができない時（セーブがまだ無いなど）も、その場の除去は取り消しません。保存できなかった消滅は次の手動保存で一緒に書きます。
- `engine/field_save_contract.gd` の `apply_despawned` は、既存の一覧の順を保って末尾へ足し、同じキーを重ねません。他の項目は保持します。
- `application/field_application.gd` は会話の結果に消滅の指定がある時だけ `apply` を呼び、保存に失敗した時だけ理由を状態表示へ足します。

取り除いたモブは、同じマップへ入り直しても、`despawned_fixed_mobs` にキーがあるため現れません。`respawn_on_map_enter` が真の個体は記録しないので、入り直すとまた現れます。会話のカード状態はこれまでどおり保存しません。

カード状態/前回台詞をmap.json・個体・AI・stateへ保存しない。再入場/読込で個別デッキも初期化する。正規JSON/画像/実セーブを検証に使わず、一時コピーを使う。

## 検証

`tests/test_gdscript_dialogue.py` が実Godot runnerでPythonとの順序/残数/前回カード/RNG消費を比較し、全巡回・境目・単一/重複/Unicode空白、不正診断を確認する。実SceneのEnter/Space/Eとecho、4方向の振り向き、正面対象/イベント優先、停止/占有/周期再開、管理modal、取得前後の住処2体、原本/個体AI/assetsのbyte不変を専用コピーで検証する。会話後の消滅は `tests/test_gdscript_fixed_mob_despawn.py` が `gdscript/tests/run_fixed_mob_despawn_probe.gd` で、除去・再入場・保存・重複防止・保存なしの失敗を確かめる（[検証記録](verification/2027-01-01-GDScript固定モブ消滅.md)）。戦闘になる固定モブは `tests/test_gdscript_fixed_mob_battle.py` が `gdscript/tests/run_fixed_mob_battle_probe.gd` で、実フィールド画面から話しかけて戦闘が始まること、勝利して戻ると消えること、消える設定の無い個体は残ることを確かめる（[検証記録](verification/2027-01-01-GDScript固定モブ戦闘.md)）。

性能検査は既存Pythonガードに加え、Godotの24体update+snapshotと5枚デッキのtalk効果生成を計測する。headless検証は手動ウィンドウの視認性・FPS・export済みbuildを証明しない。
