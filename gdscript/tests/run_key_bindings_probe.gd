# {
#   責務: [run_key_bindings_probe: キー割当の既定値・保存の検査・入れ替え・使えないキー・固定キー・設定契約への組込みを、実Godotの純粋な関数で検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧（PackedStringArray）
#     checks: 実行した確認の件数（int）
#   ]
# }
extends SceneTree

const KeyBindings = preload("res://engine/key_bindings.gd")
const Contract = preload("res://engine/settings_contract.gd")
var failures: PackedStringArray = []
var checks := 0
const DEFAULT_BINDINGS := {
	"move_up": "W",
	"move_down": "S",
	"move_left": "A",
	"move_right": "D",
	"interact": "E",
	"save": "F5",
	"load": "F9",
	"roster": "F6",
}


# {
#   責務: [_initialize: 全ての確認を順に実行し、結果をBase64のJSONで出力して終了します]
#   処理: [
#     1: 既定値・保存の検査・入れ替え・固定キー・設定契約の確認を順に行います
#     2: 失敗の一覧と件数を出力し、失敗があれば終了コード1で終わります
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_check_defaults()
	_check_allowed_keys()
	_check_normalize()
	_check_assign()
	_check_action_for()
	_check_contract()
	var payload := {"ok": failures.is_empty(), "checks": checks, "failures": failures}
	print("KADOKA_KEY_BINDINGS_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(payload)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を失敗一覧へ記録します]
#   処理: [
#     1: 確認の件数を増やします
#     2: 条件が偽なら説明を一覧へ追加します
#   ]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


# {
#   責務: [_check_defaults: はじめのキーと操作の並びを確認します]
#   処理: [
#     1: 既定の割当が仕様どおりであることを確認します
#     2: 操作の並びが仕様の順序であることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_defaults() -> void:
	_check(KeyBindings.defaults() == DEFAULT_BINDINGS, "既定の割当が仕様と一致する: %s" % str(KeyBindings.defaults()))
	_check(
		KeyBindings.ids() == ["move_up", "move_down", "move_left", "move_right", "interact", "save", "load", "roster"],
		"操作の並びが仕様の順"
	)
	_check(KeyBindings.name_of("roster") == "仲間一覧", "表示名が引ける")


# {
#   責務: [_check_allowed_keys: 使えるキーの全てが、キー名へ変換して戻せる正しい表記であることを確認します]
#   処理: [
#     1: 使えるキーの一覧の件数（英字・数字・記号・テンキー・F1〜F12）を確認します
#     2: 各キーについて、キー名への変換と名前からの変換が往復し、保存の検査を通ることを確認します
#     3: 小文字・修飾キー付き・固定キーが含まれないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_allowed_keys() -> void:
	var allowed := KeyBindings.allowed_keycodes()
	_check(allowed.size() == 95, "使えるキーは95件（英字26・数字10・記号32・テンキー15・F1〜F12の12）: %d件" % allowed.size())
	for code in allowed:
		var name := OS.get_keycode_string(code)
		_check(OS.find_keycode_from_string(name) == code and KeyBindings.is_allowed_name(name), "往復しない使えるキー: %s" % name)
	_check(not KeyBindings.is_allowed_keycode(KEY_SPACE), "Spaceは使えない")
	_check(not KeyBindings.is_allowed_keycode(KEY_KP_ENTER), "テンキーのEnterは使えない")
	_check(not KeyBindings.is_allowed_keycode(KEY_A | KEY_MASK_CTRL), "Ctrl付きのAは使えない")
	_check(not KeyBindings.is_allowed_name("w"), "小文字の名前は正しい表記ではない")
	_check(not KeyBindings.is_allowed_name("Ctrl+A"), "修飾キーつきの名前は正しくない")


# {
#   責務: [_check_normalize: 保存された割当の検査を確認します。不正な値は全体を既定へ戻し、足りない操作は補い、知らない操作は無視します]
#   処理: [
#     1: 辞書でない値・型違い・使えないキー・固定キー・修飾キーは、全体を既定へ戻すことを確認します
#     2: 足りない操作の補完と、補った後の重なりによる既定化を確認します
#     3: 知らない操作の無視と、並び順の統一を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_normalize() -> void:
	var fallback := KeyBindings.defaults()
	for bad in ["Ctrl+A", "w", "Tab", "Space", "Escape", "Enter", "Up", "Shift", "Backspace", "", "Kp Enter", "bogus"]:
		_check(KeyBindings.normalize({"move_up": bad}) == fallback, "使えない値は既定へ戻す: '%s'" % bad)
	_check(KeyBindings.normalize({"move_up": 5}) == fallback, "数値の値は既定へ戻す")
	_check(KeyBindings.normalize({"move_up": null}) == fallback, "nullの値は既定へ戻す")
	_check(KeyBindings.normalize("text") == fallback, "辞書でない割当は既定へ戻す")
	_check(KeyBindings.normalize(null) == fallback, "nullの割当は既定へ戻す")
	_check(KeyBindings.normalize({}) == fallback, "空の割当は既定になる")
	_check(KeyBindings.normalize({"move_up": "E"}) == fallback, "同じキーが2つの操作にある時は既定へ戻す（interactの既定Eと重なる）")
	_check(KeyBindings.normalize({"save": "W"}) == fallback, "補った後に重なる時は既定へ戻す（move_upの既定Wと重なる）")
	_check(KeyBindings.normalize({"move_up": "S"}) == fallback, "補った後に重なる時は既定へ戻す（move_downの既定Sと重なる）")
	var partial := KeyBindings.normalize({"move_up": "I"})
	var expected := DEFAULT_BINDINGS.duplicate(true)
	expected["move_up"] = "I"
	_check(partial == expected, "足りない操作ははじめのキーで補い、正しい値は残す: %s" % str(partial))
	var unknown := DEFAULT_BINDINGS.duplicate(true)
	unknown["zzz"] = "Q"
	_check(KeyBindings.normalize(unknown) == fallback, "知らない操作名は無視する")
	var reordered := KeyBindings.normalize({"roster": "K", "move_up": "I"})
	_check(reordered.keys() == KeyBindings.ids(), "結果は操作の並び順にそろう")


# {
#   責務: [_check_assign: 割り当てと入れ替えを確認します。使えないキーは元のまま拒否し、重なりは入れ替え、元の辞書は変えません]
#   処理: [
#     1: 知らない操作・固定キー・使えないキーを拒否し、割当が変わらないことを確認します
#     2: 同じキーの割り当てと、空いているキーへの割り当てを確認します
#     3: 他の操作のキーとの入れ替えを確認し、入れ替え後に重なりが無いことを確認します
#     4: 元の辞書が変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_assign() -> void:
	var before := DEFAULT_BINDINGS.duplicate(true)
	var unknown := KeyBindings.assign(before, "nope", KEY_I)
	_check(not unknown["ok"] and unknown["bindings"] == before and unknown["message"] != "", "知らない操作は拒否する")
	for code in [
		KEY_UP,
		KEY_DOWN,
		KEY_ENTER,
		KEY_SPACE,
		KEY_ESCAPE,
		KEY_TAB,
		KEY_SHIFT,
		KEY_CTRL,
		KEY_ALT,
		KEY_META,
		KEY_KP_ENTER,
		KEY_BACKSPACE,
		KEY_A | KEY_MASK_CTRL
	]:
		var rejected := KeyBindings.assign(before, "move_up", code)
		_check(
			not rejected["ok"] and rejected["bindings"] == before and rejected["message"] != "",
			"使えないキーは元のまま拒否する: %s" % OS.get_keycode_string(code)
		)
	var same := KeyBindings.assign(before, "move_up", KEY_W)
	_check(same["ok"] and same["swapped"] == "" and same["bindings"] == before, "同じキーは成功し、入れ替えはしない")
	var plain := KeyBindings.assign(before, "move_up", KEY_I)
	var plain_expected := before.duplicate(true)
	plain_expected["move_up"] = "I"
	_check(plain["ok"] and plain["bindings"] == plain_expected and plain["swapped"] == "", "空いているキーを割り当てる")
	var swap := KeyBindings.assign(before, "move_down", KEY_W)
	_check(swap["ok"] and swap["swapped"] == "move_up", "使用中のキーは入れ替えを伝える")
	_check(swap["bindings"]["move_up"] == "S" and swap["bindings"]["move_down"] == "W", "入れ替えで元のキーを相手へ渡す")
	_check(KeyBindings.normalize(swap["bindings"]) == swap["bindings"], "入れ替えた後も重なりが無い")
	var fixed_swap := KeyBindings.assign(before, "save", KEY_W)
	_check(
		fixed_swap["ok"] and fixed_swap["bindings"]["save"] == "W" and fixed_swap["bindings"]["move_up"] == "F5",
		"F5とWも入れ替えられる"
	)
	_check(before == DEFAULT_BINDINGS, "元の辞書を変えない")


# {
#   責務: [_check_action_for: キーから操作への変換を確認します。固定キーは割当に関係なく対応し、割り当てを外したキーは対応しません]
#   処理: [
#     1: はじめのキーと固定キーの対応を確認します
#     2: 対応しないキー（Esc・Tab・テンキーのEnter・修飾キー付き）が空になることを確認します
#     3: 割り当てを変えた後、古いキーが外れ、新しいキーが対応することを確認します
#     4: キー名の表示を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_action_for() -> void:
	var defaults := KeyBindings.defaults()
	_check(KeyBindings.action_for(defaults, KEY_W) == "move_up", "Wは上へ動く")
	_check(KeyBindings.action_for(defaults, KEY_F5) == "save", "F5は保存する")
	_check(KeyBindings.action_for(defaults, KEY_F9) == "load", "F9は読み込む")
	_check(KeyBindings.action_for(defaults, KEY_F6) == "roster", "F6は仲間一覧")
	_check(KeyBindings.action_for(defaults, KEY_E) == "interact", "Eは調べる")
	_check(KeyBindings.action_for(defaults, KEY_UP) == "move_up", "↑は上へ動く（固定）")
	_check(KeyBindings.action_for(defaults, KEY_DOWN) == "move_down", "↓は下へ動く（固定）")
	_check(KeyBindings.action_for(defaults, KEY_LEFT) == "move_left", "←は左へ動く（固定）")
	_check(KeyBindings.action_for(defaults, KEY_RIGHT) == "move_right", "→は右へ動く（固定）")
	_check(KeyBindings.action_for(defaults, KEY_ENTER) == "interact", "Enterは調べる（固定）")
	_check(KeyBindings.action_for(defaults, KEY_SPACE) == "interact", "Spaceは調べる（固定）")
	for code in [KEY_ESCAPE, KEY_TAB, KEY_KP_ENTER, KEY_A | KEY_MASK_CTRL, KEY_X]:
		_check(KeyBindings.action_for(defaults, code) == "", "対応しないキーは空: %s" % OS.get_keycode_string(code))
	var changed: Dictionary = KeyBindings.assign(defaults, "move_up", KEY_I)["bindings"]
	_check(KeyBindings.action_for(changed, KEY_I) == "move_up", "変えたキーで上へ動く")
	_check(KeyBindings.action_for(changed, KEY_W) == "", "古いキーは外れる")
	_check(KeyBindings.action_for(changed, KEY_UP) == "move_up", "矢印は変えた後も動く")
	_check(KeyBindings.label(changed, "move_up") == "I", "表示のキー名は変えた後の名前")
	_check(KeyBindings.label(defaults, "save") == "F5", "表示のキー名は既定のF5")
	_check(KeyBindings.label(defaults, "nope") == "", "知らない操作の表示は空")


# {
#   責務: [_check_contract: 設定の契約へ組み込まれたキー割当を確認します。keysが無い・壊れた場合も音量と画面を保ちます]
#   処理: [
#     1: 既定値にキー割当が入ることを確認します
#     2: keysが無い以前の設定は既定のキーで読むことを確認します
#     3: keysが壊れていても、音量と画面を保ち、キーだけ既定へ戻すことを確認します
#     4: 正しいキーは保つことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_contract() -> void:
	_check(Contract.defaults() == {"volume": 100, "screen": "window", "keys": DEFAULT_BINDINGS}, "設定の既定値に既定のキーが入る")
	_check(Contract.DEFAULTS == {"volume": 100, "screen": "window"}, "音量と画面の既定値の定数は変えていない")
	_check(
		(
			Contract.normalize({"volume": 30, "screen": "fullscreen"})
			== {"volume": 30, "screen": "fullscreen", "keys": DEFAULT_BINDINGS}
		),
		"keysが無い以前の設定はキーの既定で読む"
	)
	var broken := Contract.normalize({"volume": 30, "screen": "fullscreen", "keys": "bad"})
	_check(
		broken == {"volume": 30, "screen": "fullscreen", "keys": DEFAULT_BINDINGS}, "壊れたkeysは既定へ戻し、音量と画面は保つ: %s" % str(broken)
	)
	var moved := DEFAULT_BINDINGS.duplicate(true)
	moved["move_up"] = "I"
	var kept := Contract.normalize({"volume": 45, "screen": "window", "keys": moved})
	_check(kept["keys"] == moved and kept["volume"] == 45, "正しい割当は保つ")
	var dup := Contract.normalize({"volume": 45, "screen": "window", "keys": {"move_up": "E"}})
	_check(dup["keys"] == DEFAULT_BINDINGS and dup["volume"] == 45, "重なった割当は既定のキーへ戻し、音量は保つ")
