# {
#   責務: [battle_view: 戦闘Sessionのsnapshotを、モンスター・HP/MP・状態・コマンド中心の白黒画面として表示し、選ばれたコマンドをシグナルで返します。]
#   フィールド: [
#     LOG_LINES: 常時表示する戦闘ログの最大行数
#     COMMAND_HEIGHT: コマンド欄が下段の高さを押し広げる上限。超える分はスクロールします
#     GRID_MIN_ITEMS: コマンド欄を2列にする最小の項目数
#     GRID_MAX_CHARS: コマンド欄を2列にできる項目名の最大の文字数
#     enemy_cards: 敵モンスターの表示枠の並び
#     ally_rows: 味方の資源表示枠の並び
#     command_buttons: コマンドボタンの並び
#     command_scroll: コマンドと特技の一覧を収め、選択中の項目が見える位置へ追従する枠
#     log_label: 直近の戦闘ログを表示するLabel
#     return_button: 決着後に出す「フィールドへ戻る」ボタン。決着前はnull
#   ]
# }
extends Control

const Style = preload("res://ui/pixel_theme.gd")
const LOG_LINES := 3
const COMMAND_HEIGHT := 196.0
const GRID_MIN_ITEMS := 5
const GRID_MAX_CHARS := 5
const MonsterPortrait = preload("res://ui/monster_portrait.gd")
signal command_selected(index: int)
# 決着後に「フィールドへ戻る」が押されたことを通知します。
signal return_selected
const RETURN_LABEL := "フィールドへ戻る"
var enemy_cards: Array[Control] = []
var ally_rows: Array[Control] = []
var command_buttons: Array[Control] = []
var command_scroll: ScrollContainer
var log_label: Label
var return_button: Control
var _enemy_row: HBoxContainer
var _ally_column: VBoxContainer
var _command_column: GridContainer
# 種族idから絵のTexture2D（無ければnull）を返す取得元。未設定なら敵の絵は描きません。
var _portrait_source := Callable()


# {
#   責務: [_ready: 敵・味方・コマンド・ログの四つの領域を960×540の内側に配置します。]
#   処理: [
#     1: 上段の大きな領域を敵モンスターの横並びにします
#     2: 下段の左を味方の資源、右をコマンド、最下部をログにします
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var page := VBoxContainer.new()
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.offset_left = 20
	page.offset_top = 12
	page.offset_right = -20
	page.offset_bottom = -12
	# 敵を最も広い領域に置き、モンスターを画面の主役にします。
	_enemy_row = HBoxContainer.new()
	_enemy_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_enemy_row.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_child(_enemy_row)
	var lower := HBoxContainer.new()
	page.add_child(lower)
	_ally_column = VBoxContainer.new()
	_ally_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ally_column.add_theme_constant_override("separation", 4)
	lower.add_child(_ally_column)
	# 項目が多い特技の一覧でも画面の下へはみ出さないよう、コマンド欄は縦スクロールにします。
	command_scroll = ScrollContainer.new()
	command_scroll.custom_minimum_size.x = 240
	command_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	command_scroll.follow_focus = true
	lower.add_child(command_scroll)
	_command_column = GridContainer.new()
	_command_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_command_column.add_theme_constant_override("h_separation", 4)
	_command_column.add_theme_constant_override("v_separation", 4)
	command_scroll.add_child(_command_column)
	log_label = Label.new()
	log_label.custom_minimum_size.y = 24 * LOG_LINES
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.add_theme_color_override("font_color", Style.MUTED)
	page.add_child(log_label)


# {
#   責務: [set_portrait_source: 敵の絵を取り出す取得元を受け取ります。画像の読込は呼び出し側の責務で、この画面はファイルを読みません。]
#   処理: [1: 取得元を保持します。次の show_state から敵の枠に絵を足します。]
#   引数: [
#     source: 種族idを受け取り、絵のTexture2D（無ければnull）を返す関数
#   ]
#   戻り値: [result: なし（void）]
# }
func set_portrait_source(source: Callable) -> void:
	_portrait_source = source


# {
#   責務: [show_state: Sessionの状態と状態異常一覧、選べるコマンド、ログを受け取り、画面を作り直します。]
#   処理: [
#     1: 前回の表示枠を取り除きます
#     2: 敵と味方をsnapshotの並び順に表示し、倒れた個体と逃げた個体は補助色で理由を示します
#     3: コマンドを1列か2列に並べてコマンド欄の高さを合わせ、十字キーの移動先を結んで先頭へフォーカスし、ログは最後のLOG_LINES行だけ表示します
#   ]
#   引数: [
#     session: 戦闘Sessionのsnapshot。teams.allies/enemiesに個体の辞書の並びを持ちます
#     statuses: 状態異常のsnapshot。teams.<陣営>.<個体id>に状態の並びを持ちます
#     commands: 利用者へ表示するコマンド名の並び。空なら操作を表示しません
#     log_lines: 古い順の戦闘ログ
#   ]
#   戻り値: [result: なし（void）]
# }
func show_state(session: Dictionary, statuses: Dictionary, commands: Array, log_lines: Array) -> void:
	# 前回の表示を先に破棄し、古い枠や古いボタンが残らないようにします。
	# 理由: 再表示のたびに追加し続けると、古い枠が残って表示と操作対象がずれるためです。
	_clear(_enemy_row, enemy_cards)
	_clear(_ally_column, ally_rows)
	_clear(_command_column, command_buttons)
	# 前回の決着後のボタンは_clearで取り除かれるため、参照も空にします。
	return_button = null
	var teams: Dictionary = session.get("teams", {})
	# 敵は大きな枠で、受け取った順に並べます。非辞書の要素は表示せず読み飛ばします。
	for member: Variant in teams.get("enemies", []):
		if not member is Dictionary:
			continue
		var card := _member_box(member, statuses, "enemies", true)
		_enemy_row.add_child(card)
		enemy_cards.append(card)
	# 味方は一行ずつ並べ、敵と同じく非辞書の要素を読み飛ばします。
	for member: Variant in teams.get("allies", []):
		if not member is Dictionary:
			continue
		var row := _member_box(member, statuses, "allies", false)
		_ally_column.add_child(row)
		ally_rows.append(row)
	# コマンドは番号付きで作り、押下時に番号を通知します。1つ目へ初期フォーカスを置きます。
	# 理由: 押したボタンを番号で返すと、画面の並びが変わっても呼び出し側は対象を特定できるためです。
	# 短い名前が多い時は、スクロールせずに全部見えるよう2列にします。並びは左から右、上から下です。
	_command_column.columns = _column_count(commands)
	for index in commands.size():
		var button := Style.button(str(commands[index]))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func(): command_selected.emit(index))
		_command_column.add_child(button)
		command_buttons.append(button)
	_fit_commands()
	command_scroll.scroll_vertical = 0
	if not command_buttons.is_empty():
		# 十字キーの循環と初期フォーカスは、コマンドが一つ以上あるときだけ設定します。
		Style.cycle_focus(command_buttons)
		# cycle_focusはTabだけを結ぶため、十字キーは別に結び、背面の画面へ抜けないようにします。
		_link_arrows(_command_column.columns)
		command_buttons[0].grab_focus.call_deferred()
	# ログは直近の行数だけを表示し、古い行は切り捨てます。
	# 理由: 行数を絞らないと長い戦闘で表示域を超え、最新の出来事が見えなくなるためです。
	var shown: Array = log_lines.slice(maxi(0, log_lines.size() - LOG_LINES))
	log_label.text = "\n".join(PackedStringArray(shown.map(func(line): return str(line))))


# {
#   責務: [show_result: 決着後の戦闘画面を表示し、戻るボタンを1つ出して初期フォーカスを置きます。]
#   処理: [
#     1: コマンドなしでsnapshotとログを表示し、操作の並びを空にします
#     2: 戻るボタンを作ってコマンド欄の高さを合わせ、押下を return_selected へ通知します
#     3: 親へ追加後、Tab・Shift+Tab・上下左右がボタンに留まるよう前後と四方の移動先を自分にします
#     4: 次フレームでボタンへフォーカスを移します
#   ]
#   引数: [
#     session: 決着後の戦闘Sessionのsnapshot
#     statuses: 状態異常のsnapshot
#     log_lines: 古い順の戦闘ログ（結果の行を含む）
#   ]
#   戻り値: [result: なし]
# }
func show_result(session: Dictionary, statuses: Dictionary, log_lines: Array) -> void:
	show_state(session, statuses, [], log_lines)
	# 戻るボタンは command_buttons に入れません。決着後の操作を戻る一つだけに保つためです。
	# pressed で処理するため、前の入力の離しでは発火しません。
	var button := Style.button(RETURN_LABEL)
	_command_column.columns = 1
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(func(): return_selected.emit())
	_command_column.add_child(button)
	_fit_commands()
	# 背面のフィールドのメニューへフォーカスが抜けると、Enterで戦闘画面の裏のメニューが開いてしまいます。
	# 戻るボタンは1つだけなので、前後と四方の移動先をすべて自分にして、フォーカスを留めます。
	var focus_controls: Array[Control] = [button]
	Style.cycle_focus(focus_controls)
	button.focus_neighbor_left = NodePath(".")
	button.focus_neighbor_right = NodePath(".")
	button.focus_neighbor_top = NodePath(".")
	button.focus_neighbor_bottom = NodePath(".")
	return_button = button
	button.grab_focus.call_deferred()


# {
#   責務: [_column_count: コマンド欄の列数を決めます]
#   処理: [1: 項目がGRID_MIN_ITEMS以上で、全部の名前がGRID_MAX_CHARS文字以下なら2列、それ以外は1列にします]
#   引数: [commands: 表示する項目名の並び（Array）]
#   戻り値: [result: 列数。1か2（int）]
# }
func _column_count(commands: Array) -> int:
	if commands.size() < GRID_MIN_ITEMS:
		return 1
	var short := commands.all(func(command: Variant) -> bool: return str(command).length() <= GRID_MAX_CHARS)
	return 2 if short else 1


# {
#   責務: [_link_arrows: 十字キーの移動先を、列の並びに合わせて結びます]
#   処理: [
#     1: 上下は同じ列の中で循環させます
#     2: 左右は同じ行の中で循環させ、隣が無い項目と1列の時は自分に留めます
#   ]
#   引数: [columns: 列数（int）]
#   戻り値: [result: なし（void）]
# }
func _link_arrows(columns: int) -> void:
	var count := command_buttons.size()
	for index in count:
		var current := command_buttons[index]
		var column := index % columns
		var rows := ceili(float(count - column) / columns)
		var row := index / columns
		var above := column + posmod(row - 1, rows) * columns
		var below := column + posmod(row + 1, rows) * columns
		current.focus_neighbor_top = current.get_path_to(command_buttons[above])
		current.focus_neighbor_bottom = current.get_path_to(command_buttons[below])
		# 2列の行には2項目しか無いため、左右のどちらも同じ行のもう一方へ移ります。
		var beside := index - column + (column + 1) % columns
		if beside >= count:
			beside = index
		current.focus_neighbor_left = current.get_path_to(command_buttons[beside])
		current.focus_neighbor_right = current.get_path_to(command_buttons[beside])


# {
#   責務: [_fit_commands: コマンド欄の最小の高さを、並べた項目に合わせます。]
#   処理: [1: 項目の高さの合計とCOMMAND_HEIGHTの小さい方を、欄の最小の高さにします。]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _fit_commands() -> void:
	command_scroll.custom_minimum_size.y = minf(_command_column.get_combined_minimum_size().y, COMMAND_HEIGHT)


# {
#   責務: [_clear: 前回の表示枠を親から外して破棄し、記録用の並びを空にします。]
#   処理: [1: 子を外して破棄し、並びを空にします。]
#   引数: [
#     parent: 表示枠を持つ親
#     list: 表示枠の記録
#   ]
#   戻り値: [result: なし]
# }
func _clear(parent: Control, list: Array) -> void:
	# 子を親から外してから破棄し、同じフレームで二重に描画されないようにします。
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
	list.clear()


# {
#   責務: [_member_box: 一体分の名前・HP/MP・状態を縦に並べた枠を作ります。]
#   処理: [
#     1: 名前の行に、倒れた・逃げた個体の理由を添えます
#     2: HPとMPを棒と数値で表示し、状態があれば一行で並べます
#   ]
#   引数: [
#     member: 個体のsnapshot（identity・stats・hp・mp・fled・alive）
#     statuses: 状態異常のsnapshot
#     side: allies または enemies
#     large: 敵の大きな枠にするか
#   ]
#   戻り値: [result: 個体の表示枠]
# }
func _member_box(member: Dictionary, statuses: Dictionary, side: String, large: bool) -> Control:
	# 一体分の枠を作り、名前・HP・MP・状態の順に子を追加します。
	# 理由: 名前を先頭に置くと、どの個体の数値かを読み間違えずに済むためです。
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	if large:
		box.custom_minimum_size = Vector2(200, 0)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var identity: Dictionary = member.get("identity", {})
	var stats: Dictionary = member.get("stats", {})
	# 逃走と戦闘不能は、名前の後ろの文字と淡い色で区別します。
	var state := ""
	if member.get("fled", false):
		state = "  (にげた)"
	elif not member.get("alive", true):
		state = "  (たおれた)"
	var name_label := Label.new()
	name_label.text = str(identity.get("name", "?")) + state
	# 長い名前は折り返し、枠の最小幅を押し広げないようにします。
	# 理由: 最小幅を名前の長さで決めると、長い名前の個体が画面外へ押し出されるためです。
	name_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	name_label.custom_minimum_size.x = 0
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if large:
		name_label.add_theme_font_size_override("font_size", 24)
	if not state.is_empty():
		name_label.add_theme_color_override("font_color", Style.MUTED)
	box.add_child(name_label)
	box.add_child(_bar("HP", member.get("hp", 0), stats.get("hp", 0)))
	box.add_child(_bar("MP", member.get("mp", 0), stats.get("mp", 0)))
	# 状態があるときだけ、表示名の並びを一行で添えます。
	var effects: Array = _effects_of(statuses, side, identity.get("id", ""))
	if not effects.is_empty():
		var line := Label.new()
		line.text = " ".join(PackedStringArray(effects.map(_effect_name)))
		line.add_theme_color_override("font_color", Style.FOCUS)
		box.add_child(line)
	if not large:
		return box
	# 敵は、文字の枠と絵を縦に包んで返します。包み箱の間隔は0にするため、絵を足しても文字の枠の高さが変わりません。
	# 理由: 同じ箱に絵を足すと区切りの間隔2pxが増え、敵の上段が伸びて下段のコマンドや味方が押し下げられるためです。
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 0)
	card.custom_minimum_size = Vector2(200, 0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 敵の枠は上段の高さいっぱいに広げ、文字の枠は上に寄せて、残りを絵に使います。
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	card.add_child(box)
	# 敵の枠の最後に、種族の絵を足します。絵が無い・読めない時は、絵だけを省きます。
	if _portrait_source.is_valid():
		var picture: Variant = _portrait_source.call(str(identity.get("species_id", "")))
		if picture is Texture2D:
			var portrait := MonsterPortrait.new(picture)
			# 倒れた敵と逃げた敵の絵は薄く描き、生きている敵と見分けられるようにします。
			if not state.is_empty():
				portrait.modulate.a = 0.35
			card.add_child(portrait)
	return card


# {
#   責務: [_bar: ラベル・横棒・現在値/最大値を一行にまとめます。]
#   処理: [1: 棒は最大値が0以下なら空とし、現在値は0から最大値へ丸めて描きます。]
#   引数: [
#     caption: HPまたはMP
#     current: 現在値
#     maximum: 最大値
#   ]
#   戻り値: [result: 一行の表示枠]
# }
func _bar(caption: String, current: int, maximum: int) -> Control:
	# ラベル・横棒・数値を左から一行に並べます。
	# 理由: HP・MPの行を揃えると、味方の一覧を縦に比べやすくなるためです。
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	var tag := Label.new()
	tag.text = caption
	tag.custom_minimum_size.x = 28
	line.add_child(tag)
	# 横棒は最大値を1以上に補正し、現在値を0から最大値の範囲へ収めて描きます。
	var gauge := ProgressBar.new()
	gauge.show_percentage = false
	gauge.custom_minimum_size = Vector2(80, 12)
	gauge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gauge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gauge.max_value = maxi(maximum, 1)
	gauge.value = clampi(current, 0, maxi(maximum, 0))
	gauge.add_theme_stylebox_override("background", Style.frame(Style.MUTED, 1, 0))
	var fill := Style.frame(Style.PAPER, 0, 0)
	fill.bg_color = Style.PAPER
	gauge.add_theme_stylebox_override("fill", fill)
	line.add_child(gauge)
	var number := Label.new()
	number.text = "%d/%d" % [current, maximum]
	line.add_child(number)
	return line


# {
#   責務: [_effects_of: 状態異常snapshotから一体分の状態の並びを取り出し、型が合わない値は空として扱います。]
#   処理: [1: 陣営→個体idの順に辞書か確かめて辿り、配列でなければ空の並びを返します。]
#   引数: [
#     statuses: 状態異常のsnapshot
#     side: allies または enemies
#     id: 個体id
#   ]
#   戻り値: [result: 状態の並び]
# }
func _effects_of(statuses: Dictionary, side: String, id: Variant) -> Array:
	# 陣営の辞書を確かめてから個体の並びを取り出し、型が違えば空を返します。
	var teams: Variant = statuses.get("teams", {})
	var side_map: Variant = teams.get(side, {}) if teams is Dictionary else {}
	var list: Variant = side_map.get(id, []) if side_map is Dictionary else []
	return list if list is Array else []


# {
#   責務: [_effect_name: 状態異常の一件を、表示用の文字列にします。]
#   処理: [1: 辞書ならidを、それ以外は文字列化した値を返します。]
#   引数: [effect: 状態異常の一件]
#   戻り値: [result: 表示名]
# }
func _effect_name(effect: Variant) -> String:
	# 辞書は表示名を優先し、表示名がなければidを使います。文字列はそのまま表示します。
	if effect is Dictionary:
		return str(effect.get("display_name", effect.get("id", "?")))
	return str(effect)
