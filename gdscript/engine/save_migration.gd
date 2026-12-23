# {
#   責務: [save_migration: セーブ状態の版を調べ、今の版まで写しの上で一段ずつ変換します。ファイルには触りません]
#   フィールド: [
#     CURRENT: 今の版。新しいセーブはこの版で書きます（int）
#     OLDEST: 読める最も古い版（int）
#     STORY_MAIN_COMPLETE: 本編を終えた印の正本のキー（String）
#   ]
# }
extends RefCounted
## Save schema versions and one-step migrations on copies. Never writes files.

const CURRENT := 2
const OLDEST := 1
const STORY_MAIN_COMPLETE := "story.main_complete"
const FUTURE_MESSAGE := "新しい版のゲームで作られたセーブのため、読み込めません。"
const UNSUPPORTED_MESSAGE := "未対応のセーブ形式です。"
const FAILED_MESSAGE := "セーブの形式を変換できません。元のセーブは変更していません。"


# {
#   責務: [version_of: セーブ状態の版を、値のまま返します。版キーが無い旧形式は1とみなします]
#   処理: [1: schema_versionを取り出し、無ければ1を返します]
#   引数: [state: セーブ状態（Dictionary）]
#   戻り値: [result: 版の値そのまま。整数かどうかはcheck_versionで確かめます（Variant）]
# }
static func version_of(state: Dictionary) -> Variant:
	return state.get("schema_version", 1)


# {
#   責務: [check_version: 版が整数で、読める範囲にあるかを確かめます。今より新しい版は理由を変えて拒否します]
#   処理: [
#     1: 版が整数でなければ、未対応として拒否します
#     2: 今の版より大きければ、新しい版として拒否します
#     3: 読める最も古い版より小さければ、未対応として拒否します
#     4: 範囲内なら、整数に直した版を返します
#   ]
#   引数: [state: セーブ状態（Dictionary）]
#   戻り値: [result: ok・version（範囲内の整数版）、または理由付きの拒否（Dictionary）]
# }
static func check_version(state: Dictionary) -> Dictionary:
	var raw: Variant = version_of(state)
	if not _is_integer(raw):
		return {"ok": false, "error": "unsupported_schema", "message": UNSUPPORTED_MESSAGE}
	var version := int(raw)
	if version > CURRENT:
		return {"ok": false, "error": "future_schema", "message": FUTURE_MESSAGE}
	if version < OLDEST:
		return {"ok": false, "error": "unsupported_schema", "message": UNSUPPORTED_MESSAGE}
	return {"ok": true, "version": version}


# {
#   責務: [migrate: 古い版のセーブ状態を、写しの上で今の版まで一段ずつ変換します。入力は変えません]
#   処理: [
#     1: 版を確かめ、範囲外なら理由付きで拒否します
#     2: 入力の写しを作り、版が今の版に届くまで変換表の一段を順に当てます
#     3: 最後に版を今の版にそろえ、一段以上変換したかを返します
#   ]
#   引数: [state: セーブ状態（Dictionary）]
#   戻り値: [result: 成功時はok・value（変換後の写し）・from（元の版）・changed（変わったか）。失敗時はok=false・error・message（Dictionary）]
# }
static func migrate(state: Dictionary) -> Dictionary:
	var checked := check_version(state)
	if not checked["ok"]:
		return checked
	var from: int = checked["version"]
	var value: Dictionary = state.duplicate(true)
	var version := from
	while version < CURRENT:
		var step := _step(version, value)
		if not step["ok"]:
			return step
		value = step["value"]
		version += 1
	value["schema_version"] = CURRENT
	# 変換の前後の比較は、整数と小数の型の違いで誤って変わったと判定されるため、段を進めたかで決めます。
	return {"ok": true, "value": value, "from": from, "changed": from != CURRENT}


# {
#   責務: [_step: 版ごとの変換を1段だけ行います。変換表の役を持ちます]
#   処理: [
#     1: 変換元の版に対応する変換を呼びます
#     2: 対応する変換が無い版は、変換失敗として返します
#   ]
#   引数: [
#     version: 変換元の版（int）
#     value: 変換中の写し（Dictionary）
#   ]
#   戻り値: [result: 成功時はok・value、失敗時はok=false・error・message（Dictionary）]
# }
static func _step(version: int, value: Dictionary) -> Dictionary:
	# GDScriptの定数に関数を置けないため、版ごとの変換は一段ずつ並べたmatchで選びます。
	match version:
		1:
			return _upgrade_1_to_2(value)
	return _failed()


# {
#   責務: [_upgrade_1_to_2: 版1のセーブを版2へ一段変換します（本編を終えた印を新しいキーに置きます）]
#   処理: [
#     1: flagsが無ければ空の辞書を作ります。辞書でなければ変換失敗にします
#     2: story.main_completeが真偽値ならそのまま残し、それ以外はfalseにします
#     3: 古いstory_completeは値を変えず残します（古い印から新しい印への写しはしません）
#     4: 版を2にします。知らない項目はそのまま残します
#   ]
#   引数: [value: 変換中の写し（Dictionary）]
#   戻り値: [result: 成功時はok・value、失敗時はok=false・error・message（Dictionary）]
# }
static func _upgrade_1_to_2(value: Dictionary) -> Dictionary:
	var flags: Variant = value.get("flags", {})
	if not flags is Dictionary:
		return _failed()
	var upgraded: Dictionary = flags
	# 古い印が真でも、何を指していたか確かめられないため、新しい印は勝手にtrueにしません。
	if not upgraded.get(STORY_MAIN_COMPLETE) is bool:
		upgraded[STORY_MAIN_COMPLETE] = false
	value["flags"] = upgraded
	value["schema_version"] = 2
	return {"ok": true, "value": value}


# {
#   責務: [_failed: 変換失敗の理由を、利用者へ見せる形で返します]
#   処理: [1: 変換失敗の固定のエラーとメッセージを返します]
#   引数: []
#   戻り値: [result: ok=false・error=migration_failed・message（Dictionary）]
# }
static func _failed() -> Dictionary:
	return {"ok": false, "error": "migration_failed", "message": FAILED_MESSAGE}


# {
#   責務: [_is_integer: 値が整数（整数値の小数を含む）かを判定します。真偽値は整数としません]
#   処理: [1: int、または有限で整数値のfloatかを判定します]
#   引数: [value: 判定する値（Variant）]
#   戻り値: [result: 整数ならtrue（bool）]
# }
static func _is_integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value))
