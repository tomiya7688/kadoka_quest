# {
#   責務: [key_bindings: 探索で使うキーの割当（8つの操作）について、操作の並び・はじめのキー・使えるキーの判定・入れ替え・キーから操作への変換を純粋な関数で提供します。画面とファイルには触れません]
#   フィールド: [
#     ACTIONS: 操作の並び。ID・表示名・はじめのキーを持つ辞書の配列（Array）
#     FIXED_ACTIONS: 変えられず、いつも使えるキーと操作の対応（Dictionary）
#     KEY_ALLOWED_RANGE: 印字できるASCIIの範囲の始まりと終わり（Vector2i）
#   ]
# }
extends RefCounted
## 探索のキー割当。保存する値はキー名の文字列（OS.get_keycode_string が返す形）で、物理的な位置のキーとして扱います。

const ACTIONS := [
	{"id": "move_up", "name": "上へ動く", "default": "W"},
	{"id": "move_down", "name": "下へ動く", "default": "S"},
	{"id": "move_left", "name": "左へ動く", "default": "A"},
	{"id": "move_right", "name": "右へ動く", "default": "D"},
	{"id": "interact", "name": "調べる", "default": "E"},
	{"id": "save", "name": "保存する", "default": "F5"},
	{"id": "load", "name": "読み込む", "default": "F9"},
	{"id": "roster", "name": "仲間一覧", "default": "F6"},
]
# 矢印・Enter・Spaceは変えられず、常に同じ操作へ対応させます。KP_ENTERは含めません（Enterと似ていて扱いが曖昧なため）。
const FIXED_ACTIONS := {
	KEY_UP: "move_up",
	KEY_DOWN: "move_down",
	KEY_LEFT: "move_left",
	KEY_RIGHT: "move_right",
	KEY_ENTER: "interact",
	KEY_SPACE: "interact",
}
const KEY_ALLOWED_RANGE := Vector2i(33, 126)

# テンキーの数字と記号、F1〜F12は範囲の外にあるため、一覧へ明示して加えます。
const EXTRA_KEYS: Array[int] = [
	KEY_KP_0,
	KEY_KP_1,
	KEY_KP_2,
	KEY_KP_3,
	KEY_KP_4,
	KEY_KP_5,
	KEY_KP_6,
	KEY_KP_7,
	KEY_KP_8,
	KEY_KP_9,
	KEY_KP_MULTIPLY,
	KEY_KP_DIVIDE,
	KEY_KP_SUBTRACT,
	KEY_KP_ADD,
	KEY_KP_PERIOD,
	KEY_F1,
	KEY_F2,
	KEY_F3,
	KEY_F4,
	KEY_F5,
	KEY_F6,
	KEY_F7,
	KEY_F8,
	KEY_F9,
	KEY_F10,
	KEY_F11,
	KEY_F12,
]


# {
#   責務: [defaults: 8つの操作のはじめのキーを、操作IDをキーにした新しい辞書として返します]
#   処理: [
#     1: 操作の並びを順にたどり、IDとはじめのキーの組を作ります
#   ]
#   引数: []
#   戻り値: [result: 操作IDからキー名への辞書（Dictionary）]
# }
static func defaults() -> Dictionary:
	var result := {}
	for action in ACTIONS:
		result[action["id"]] = action["default"]
	return result


# {
#   責務: [ids: 操作IDの並びを返します。表示と保存の順序をそろえるために使います]
#   処理: [
#     1: 操作の並びから、IDだけを順に取り出します
#   ]
#   引数: []
#   戻り値: [result: 操作IDの配列（Array[String]）]
# }
static func ids() -> Array[String]:
	var result: Array[String] = []
	for action in ACTIONS:
		result.append(action["id"])
	return result


# {
#   責務: [name_of: 操作IDから利用者に見せる操作名を返します]
#   処理: [
#     1: 操作の並びから一致するIDを探し、表示名を返します
#   ]
#   引数: [action: 操作ID（String）]
#   戻り値: [result: 表示名。知らない操作IDなら空文字（String）]
# }
static func name_of(action: String) -> String:
	for entry in ACTIONS:
		if entry["id"] == action:
			return entry["name"]
	return ""


# {
#   責務: [allowed_keycodes: 割り当ててよい物理キーの一覧を返します。英字・数字・記号・テンキー・F1〜F12だけを明示して含めます]
#   処理: [
#     1: 印字できるASCIIの範囲を順にたどり、小文字は除きます（Godotは英字を大文字のキーとして表すため）
#     2: テンキーの数字・記号、F1〜F12を追加します
#   ]
#   引数: []
#   戻り値: [result: 使えるKey値の配列（Array[int]）]
# }
static func allowed_keycodes() -> Array[int]:
	var result: Array[int] = []
	for code in range(KEY_ALLOWED_RANGE.x, KEY_ALLOWED_RANGE.y + 1):
		# 小文字は含めません。大文字のキーで英字を表し、小文字の入力は別のキーとして扱わないためです。
		if code >= 97 and code <= 122:
			continue
		result.append(code)
	result.append_array(EXTRA_KEYS)
	return result


# {
#   責務: [is_allowed_keycode: 物理キーが割り当ててよい範囲に含まれるかを判定します。修飾キーの付いた値も含まれません]
#   処理: [
#     1: 許可の一覧と完全に一致するかを調べます（修飾キーのビットが付くと一致しません）
#   ]
#   引数: [keycode: 判定するKey値（int）]
#   戻り値: [result: 割り当てられる時はtrue（bool）]
# }
static func is_allowed_keycode(keycode: int) -> bool:
	return allowed_keycodes().has(keycode)


# {
#   責務: [is_allowed_name: 保存されたキー名が、割り当てられる正しい表記かを判定します]
#   処理: [
#     1: キー名からKey値を求めます。知らない名前は弾きます
#     2: そのKey値をキー名へ戻して、元の文字列と一致するかを確かめます（小文字や別名を弾くため）
#     3: 割り当ててよい範囲に含まれるかを確かめます
#   ]
#   引数: [name: 保存されたキー名（String）]
#   戻り値: [result: 正しいキー名ならtrue（bool）]
# }
static func is_allowed_name(name: String) -> bool:
	var keycode := OS.find_keycode_from_string(name)
	if keycode == KEY_NONE:
		return false
	return name == OS.get_keycode_string(keycode) and is_allowed_keycode(keycode)


# {
#   責務: [normalize: 保存されたキー割当を検査し、8つの操作がそろった割当にします。不正な値や重なりがあれば全体をはじめのキーへ戻します]
#   処理: [
#     1: 辞書でなければ既定値を返します
#     2: 知らない操作名は無視し、無い操作ははじめのキーで補います
#     3: 値が文字列でないか、使えないキーなら既定値を返します
#     4: 補った後に同じキーが2つの操作にあれば、既定値を返します（一部だけ直すと重なるおそれがあるため）
#     5: 操作の並び順に詰めた辞書を返します
#   ]
#   引数: [raw: 保存されていた割当（Variant）]
#   戻り値: [result: 検査済みの操作IDからキー名への辞書（Dictionary）]
# }
static func normalize(raw: Variant) -> Dictionary:
	var fallback := defaults()
	if not raw is Dictionary:
		return fallback
	var source: Dictionary = raw
	var result := {}
	for id in ids():
		if not source.has(id):
			result[id] = fallback[id]
			continue
		var value: Variant = source[id]
		if not value is String or not is_allowed_name(value):
			return fallback
		result[id] = value
	if not _is_unique(result):
		return fallback
	return result


# {
#   責務: [_is_unique: 割当の中に同じキーが二つの操作にないかを判定します]
#   処理: [
#     1: 操作ごとのキーを順に記録し、既に使われていればfalseを返します
#   ]
#   引数: [bindings: 操作IDからキー名への辞書（Dictionary）]
#   戻り値: [result: 重なりがなければtrue（bool）]
# }
static func _is_unique(bindings: Dictionary) -> bool:
	var seen := {}
	for id in bindings:
		var name: String = bindings[id]
		if seen.has(name):
			return false
		seen[name] = true
	return true


# {
#   責務: [assign: 操作に新しいキーを割り当てます。使えないキーは拒否し、他の操作と重なる時は入れ替えます。元の辞書は変更しません]
#   処理: [
#     1: 割当を検査して複製し、知らない操作と使えないキーを理由つきで拒否します。元のキーのままです
#     2: 同じキーならそのまま成功にします
#     3: 他の操作が同じキーを持っていれば、その操作へ元のキーを渡して入れ替えます
#     4: 操作に新しいキーを入れ、結果と説明の文を返します
#   ]
#   引数: [
#     bindings: 今の割当（Dictionary）
#     action: 割り当てる操作ID（String）
#     keycode: 押された物理キー（int）
#   ]
#   戻り値: [result: ok（成功したか、bool）、bindings（結果の割当、Dictionary）、swapped（入れ替えた相手の操作ID、無ければ空文字、String）、message（利用者へ見せる文、String）を持つDictionary]
# }
static func assign(bindings: Dictionary, action: String, keycode: int) -> Dictionary:
	var current := normalize(bindings)
	var result := {"ok": false, "bindings": current, "swapped": "", "message": ""}
	if not ids().has(action):
		result["message"] = "この操作は設定にありません。"
		return result
	var name := OS.get_keycode_string(keycode)
	if not is_allowed_keycode(keycode):
		result["message"] = "「%s」は使えません。矢印・Enter・Space・Esc・Tab・Shift・Ctrl・Alt・Windowsキーは使えません。" % name
		return result
	var before: String = current[action]
	result["ok"] = true
	if before == name:
		result["message"] = "「%s」は、もう「%s」です。" % [name_of(action), name]
		return result
	var updated := current.duplicate(true)
	for id in ids():
		# 同じキーを持つ相手の操作へ、今の操作のキーを渡して重なりを残さないようにします。
		if id != action and current[id] == name:
			updated[id] = before
			result["swapped"] = id
	updated[action] = name
	result["bindings"] = updated
	if str(result["swapped"]).is_empty():
		result["message"] = "「%s」を「%s」に変えました。" % [name_of(action), name]
	else:
		result["message"] = "「%s」と「%s」のキーを入れ替えました。" % [name_of(action), name_of(result["swapped"])]
	return result


# {
#   責務: [action_for: 押された物理キーに対応する操作IDを返します。矢印・Enter・Spaceは割当に関係なく対応させます]
#   処理: [
#     1: 変えられないキーなら、固定の対応を返します
#     2: 割り当ててよいキーでなければ、対応なしとします
#     3: 割当の中で同じキー名の操作を探します
#   ]
#   引数: [
#     bindings: 今の割当（Dictionary）
#     physical_keycode: 押された物理キー（int）
#   ]
#   戻り値: [result: 操作ID。対応する操作が無ければ空文字（String）]
# }
static func action_for(bindings: Dictionary, physical_keycode: int) -> String:
	if FIXED_ACTIONS.has(physical_keycode):
		return FIXED_ACTIONS[physical_keycode]
	if not is_allowed_keycode(physical_keycode):
		return ""
	var name := OS.get_keycode_string(physical_keycode)
	var current := normalize(bindings)
	for id in ids():
		if current[id] == name:
			return id
	return ""


# {
#   責務: [label: 操作に今割り当てられているキーの名前を返します。画面の表示と説明文に使います]
#   処理: [
#     1: 割当を検査して、操作のキー名を返します
#   ]
#   引数: [
#     bindings: 今の割当（Dictionary）
#     action: 操作ID（String）
#   ]
#   戻り値: [result: キー名。知らない操作IDなら空文字（String）]
# }
static func label(bindings: Dictionary, action: String) -> String:
	var current := normalize(bindings)
	return str(current.get(action, ""))


# {
#   責務: [keycode_of: 操作に割り当てたキー名を、Godotの物理キー値へ直します。探索の入力の判定と移動キーの作成に使います]
#   処理: [
#     1: 割当の検査を通したキー名を取り出します
#     2: キー名をGodotのキー値へ直します。名前が空なら対応なしとします
#   ]
#   引数: [
#     bindings: 今の割当（Dictionary）
#     action: 操作ID（String）
#   ]
#   戻り値: [result: 物理キー値。対応が無ければKEY_NONE（int）]
# }
static func keycode_of(bindings: Dictionary, action: String) -> int:
	var name := label(bindings, action)
	if name.is_empty():
		return KEY_NONE
	return OS.find_keycode_from_string(name)
