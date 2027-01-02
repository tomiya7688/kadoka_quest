# {
#   責務: [name_edit_contract: 個体の名前として保存できる文字列かを検査し、保存する形に整える純粋契約です。保存も表示も扱いません]
#   フィールド: []
# }
# 設計書: docs/GDScript個体名変更設計.md
extends RefCounted

# 名前の最大文字数です。一覧とステータスの1行に収まる長さにします。
const MAX_LENGTH := 12


# {
#   責務: [validate: 入力された名前を、前後の空白を除いて保存できるか検査します]
#   処理: [
#     1: 前後の空白を除き、空なら理由を返します
#     2: 制御文字が入っていれば理由を返します
#     3: 最大文字数を超えていれば理由を返します
#     4: 問題がなければ、整えた名前を返します
#   ]
#   引数: [text: 入力された名前（String）]
#   戻り値: [result: 成功時はok・name、失敗時はok・message（Dictionary）]
# }
static func validate(text: String) -> Dictionary:
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return {"ok": false, "message": "名前を入力してください。"}
	for index in trimmed.length():
		if trimmed.unicode_at(index) < 32:
			return {"ok": false, "message": "名前には使えない文字が入っています。"}
	if trimmed.length() > MAX_LENGTH:
		return {"ok": false, "message": "名前は%d文字までです。" % MAX_LENGTH}
	return {"ok": true, "name": trimmed}
