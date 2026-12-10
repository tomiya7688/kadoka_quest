# GDScriptスキル選択契約

## 要約

Pythonの`BattleInference.choose`（AIの行動選択）を、GDScriptの純粋契約`SkillChoiceContract.choose`として移植しました。乱数は引く処理を持たず、呼び出し側が事前に引いた値の列を受け取ります。ピオラ等の速度強化スキルは種別`buff`として、他の`buff`と同じ採点を受けます。戦闘シーンへの接続は未実施です。

## 入力と出力

- `ai`: 戦術・プロファイル・種別/行動/文脈の嗜好・重み（Dictionary）
- `skills`: 候補スキル一覧（Array）。`field_only`のスキルは採点しません。
- `situation`: `hp_ratio`、`ally_missing_hp_ratio`、`mp_ratio`、`context_tags`、`draws`（事前乱数列）
- 戻り値: `{"ok": true, "skill_id": 候補のid、または候補なしのnull}`。乱数が足りない場合は`{"ok": false, "reason": "missing_roll"}`を返し、選択を推測しません。

## 採点

Pythonと同じ順序で採点します。戦術表、種別/行動/文脈の嗜好（文脈は±1に制限）、MP残量が25%未満のときのMP節約、種別ごとの補正、揺らぎを加えます。揺らぎは通常の`[-0.12, 0.12]`の後に、maruは`[-0.9, 0.9]`、kadokaは`[-0.35, 0.35]`を、Pythonの`uniform`と同じ式（`low + (high - low) * r`）で取ります。

同点は元の順序を保つ降順で並べ、maruのみ確率0.38で二番目以降から選びます。確率判定と選択も乱数列から取ります。

## 検証

`tests/test_gdscript_skill_choice.py`は、全採点分岐（全プロファイル・戦術・文脈・MP不足・field_only）を含む300ケースを決定的に作り、同じ事前乱数列でPython参照と実Godotの選択を一件ずつ照合します。選択結果が5種類以上に分かれることも確認します。揺らぎの係数を外すとテストが失敗することを確認しました。

```text
python -m pytest tests/test_gdscript_skill_choice.py
```

## 未接続

- 戦闘シーン・AIへの接続（Pythonの`random.Random`と違い、GDScript側は乱数の引き方を持ちません）
- 実際の`random.Random.choice`の分布（本契約は事前の値から同じ式で選ぶため、同じ値列でのみ一致します）
