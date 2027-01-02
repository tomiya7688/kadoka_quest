# {
#   責務: [roster_view: Read-only projection, explicit editor entry and the equipment page. No persistence or AI decisions.]
#   フィールド: [
#     edit_button: edit・button（Button）
#     detail_button: 先頭の個体のステータスを開くボタン（Button）
#     status_view: 1体分の状態を表示する子ページ（VBoxContainer）
#     equipment_view: 装備を選ぶ子ページ（VBoxContainer）
#     ai_view: 1体分のAIを変える子ページ（VBoxContainer）
#     rename_view: 1体分の名前を変える子ページ（VBoxContainer）
#     item_names: 装備IDから表示名への辞書（Dictionary）
#     _help: 一覧の操作説明（Label）
#     _actions: 一覧の操作ボタンの行（HBoxContainer）
#     _records: 一覧と同じ順番の個体レコード（Array）
#     _position: 子ページで表示中の個体の順番（int、0始まり）
#     heading: heading（Label）
#     scrolling: scrolling（ScrollContainer）
#     body: body（Label）
#   ]
# }
extends PanelContainer
## Read-only projection and explicit editor entry. No persistence or AI decisions.

signal edit_requested
signal close_requested
signal equipment_requested(monster_id: String)
signal equipment_chosen(monster_id: String, equipment_id: String, digest: String)
signal ai_requested(monster_id: String)
signal ai_tactic_chosen(monster_id: String, digest: String)
signal ai_reset_chosen(monster_id: String, digest: String)
signal rename_requested(monster_id: String)
signal rename_chosen(monster_id: String, name: String, digest: String)
const Style = preload("res://ui/pixel_theme.gd")
const StatusView = preload("res://ui/status_view.gd")
const EquipmentView = preload("res://ui/equipment_view.gd")
const AiView = preload("res://ui/ai_view.gd")
const RenameView = preload("res://ui/rename_view.gd")
var edit_button: Button
var detail_button: Button
var status_view: StatusView
var equipment_view: EquipmentView
var ai_view: AiView
var rename_view: RenameView
var item_names: Dictionary = {}
var _help: Label
var _actions: HBoxContainer
var _records: Array = []
var _position := 0

var heading: Label
var scrolling: ScrollContainer
var body: Label


# {
#   責務: [_ready: 所有一覧と子ページの部品を組み立てます。]
#   処理: [
#     1: 見出し、操作説明、操作ボタン、一覧本文を縦に並べます
#     2: 操作ボタンは編成、戻る、くわしく見るの順に並べ、右キー1回で戻るへ移る操作を保ちます
#     3: ステータスと装備の子ページを非表示で追加し、操作の通知を接続します
#   ]
#   引数: []
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _ready() -> void:
	# 全体と台帳本文をスクロール可能にし、多数の個体でも操作を隠しません。
	var column := Style.modal_column(self)
	heading = Label.new()
	column.add_child(heading)
	_help = Label.new()
	_help.text = "↑↓ / PageUp・Down  スクロール    E  編成    Esc  閉じる"
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_help)
	_actions = HBoxContainer.new()
	column.add_child(_actions)
	edit_button = Style.button("パーティを編成する")
	edit_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit_button.pressed.connect(func(): edit_requested.emit())
	_actions.add_child(edit_button)
	var close_button := Style.button("探索へ戻る")
	close_button.pressed.connect(func(): close_requested.emit())
	_actions.add_child(close_button)
	# 編成の右隣は戻るのままにするため、追加の操作は末尾へ置きます。
	detail_button = Style.button("くわしく見る")
	detail_button.disabled = true
	detail_button.pressed.connect(open_detail)
	_actions.add_child(detail_button)
	Style.cycle_focus([edit_button, close_button, detail_button])
	scrolling = ScrollContainer.new()
	scrolling.custom_minimum_size.y = 220
	scrolling.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scrolling.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scrolling.focus_mode = Control.FOCUS_NONE
	column.add_child(scrolling)
	body = Label.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_constant_override("line_spacing", 6)
	scrolling.add_child(body)
	# 子ページは同じモーダル内に置き、開閉の判定を探索画面へ増やしません。
	status_view = StatusView.new()
	status_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	status_view.hide()
	column.add_child(status_view)
	status_view.previous_requested.connect(func(): _show_record_at(_position - 1))
	status_view.next_requested.connect(func(): _show_record_at(_position + 1))
	status_view.back_requested.connect(close_detail)
	status_view.equip_requested.connect(request_equipment)
	status_view.ai_requested.connect(request_ai)
	status_view.rename_requested.connect(request_rename)
	equipment_view = EquipmentView.new()
	equipment_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	equipment_view.hide()
	column.add_child(equipment_view)
	equipment_view.back_requested.connect(close_equipment)
	equipment_view.chosen.connect(func(id, equipment_id, digest): equipment_chosen.emit(id, equipment_id, digest))
	# AIの子ページも同じモーダル内に置き、開閉の判定を探索画面へ増やしません。
	ai_view = AiView.new()
	ai_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ai_view.hide()
	column.add_child(ai_view)
	ai_view.back_requested.connect(close_ai)
	ai_view.tactic_requested.connect(func(id, digest): ai_tactic_chosen.emit(id, digest))
	ai_view.reset_requested.connect(func(id, digest): ai_reset_chosen.emit(id, digest))
	# 名前の子ページも同じモーダル内に置き、入力中は文字を欄へ渡します。
	rename_view = RenameView.new()
	rename_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rename_view.hide()
	column.add_child(rename_view)
	rename_view.back_requested.connect(close_rename)
	rename_view.chosen.connect(func(id, name, digest): rename_chosen.emit(id, name, digest))


# {
#   責務: [set_item_names: 一覧とステータスで装備を名前にするための辞書を設定します]
#   処理: [1: 自身と子ページへ同じ辞書を渡します]
#   引数: [names: 装備IDから表示名への辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func set_item_names(names: Dictionary) -> void:
	item_names = names
	status_view.item_names = names


# {
#   責務: [request_equipment: 表示中の個体の装備の付け替えを要求します]
#   処理: [1: 表示中の個体IDを通知します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func request_equipment() -> void:
	if not _records.is_empty():
		equipment_requested.emit(str(_records[_position]["monster"]["id"]))


# {
#   責務: [show_equipment: ステータスの代わりに装備の子ページを表示します]
#   処理: [1: ステータスを隠し、選択肢を装備の子ページへ渡して表示します]
#   引数: [options: equipment_service.optionsの成功結果（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func show_equipment(options: Dictionary) -> void:
	status_view.hide()
	equipment_view.show()
	equipment_view.show_options(options)


# {
#   責務: [request_ai: 表示中の個体のAIを変える操作を要求します]
#   処理: [1: 表示中の個体IDを通知します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func request_ai() -> void:
	if not _records.is_empty():
		ai_requested.emit(str(_records[_position]["monster"]["id"]))


# {
#   責務: [show_ai: ステータスの代わりにAIの子ページを表示します]
#   処理: [1: ステータスと装備を隠し、AIの設定を子ページへ渡して表示します]
#   引数: [options: ai_edit.optionsの成功結果（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func show_ai(options: Dictionary) -> void:
	status_view.hide()
	equipment_view.hide()
	ai_view.show()
	ai_view.show_options(options)


# {
#   責務: [request_rename: 表示中の個体の名前を変える操作を要求します]
#   処理: [1: 表示中の個体IDを通知します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func request_rename() -> void:
	if not _records.is_empty():
		rename_requested.emit(str(_records[_position]["monster"]["id"]))


# {
#   責務: [show_rename: ステータスの代わりに名前の子ページを表示します]
#   処理: [1: ステータスと装備とAIを隠し、今の名前を子ページへ渡して表示します]
#   引数: [options: name_edit.optionsの成功結果（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func show_rename(options: Dictionary) -> void:
	status_view.hide()
	equipment_view.hide()
	ai_view.hide()
	rename_view.show()
	rename_view.show_options(options)


# {
#   責務: [close_rename: 名前の子ページを閉じてステータスへ戻します]
#   処理: [1: 開いていれば閉じ、名前をかえるへフォーカスします]
#   引数: []
#   戻り値: [result: 閉じた場合だけtrue（bool）]
# }
func close_rename() -> bool:
	if not rename_view.visible:
		return false
	rename_view.hide()
	status_view.show()
	if status_view.rename_button.is_visible_in_tree():
		status_view.rename_button.grab_focus()
	return true


# {
#   責務: [rename_open: 名前の入力中かを返します]
#   処理: [1: 名前の子ページが表示中なら真を返します]
#   引数: []
#   戻り値: [result: 名前の入力中はtrue（bool）]
# }
func rename_open() -> bool:
	return rename_view.visible


# {
#   責務: [close_ai: AIの子ページを閉じてステータスへ戻します]
#   処理: [1: 開いていれば閉じ、AIをかえるへフォーカスします]
#   引数: []
#   戻り値: [result: 閉じた場合だけtrue（bool）]
# }
func close_ai() -> bool:
	if not ai_view.visible:
		return false
	ai_view.hide()
	status_view.show()
	if status_view.ai_button.is_visible_in_tree():
		status_view.ai_button.grab_focus()
	return true


# {
#   責務: [close_equipment: 装備の子ページを閉じてステータスへ戻します]
#   処理: [1: 開いていれば閉じ、そうびをかえるへフォーカスします]
#   引数: []
#   戻り値: [result: 閉じた場合だけtrue（bool）]
# }
func close_equipment() -> bool:
	if not equipment_view.visible:
		return false
	equipment_view.hide()
	status_view.show()
	status_view.equip_button.grab_focus()
	return true


# {
#   責務: [reload_detail: 読み直した一覧から、同じ個体のステータスを開き直します]
#   処理: [1: 一覧を作り直し、個体の位置のステータスを開いて結果の文を出します]
#   引数: [
#     snapshot: 読み直した所有一覧（Dictionary）
#     monster_id: 開き直す個体ID（String）
#     message: 結果の文（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func reload_detail(snapshot: Dictionary, monster_id: String, message: String) -> void:
	show_snapshot(snapshot)
	var position: int = snapshot.get("records", {}).keys().find(monster_id)
	if position < 0:
		return
	_set_detail_visible(true)
	_show_record_at(position)
	status_view.show_note(message)
	status_view.equip_button.grab_focus()


# {
#   責務: [detail_open: ステータスか装備の子ページを表示しているかを返します]
#   処理: [1: どちらかが表示中なら真です]
#   引数: []
#   戻り値: [result: 子ページの表示中はtrue（bool）]
# }
func detail_open() -> bool:
	return status_view.visible or equipment_view.visible or ai_view.visible or rename_view.visible


# {
#   責務: [show_snapshot: 所有個体の台帳を表示し、一覧内の表示中の操作部品がフォーカスを持たなければ編成ボタンへ置く予約をします。]
#   処理: [
#     1: 個体・パーティの内容を本文と見出しへ組み立て、子ページを閉じます
#     2: 一覧内の表示中の部品がフォーカスを持たない時だけ、編成ボタンへのフォーカス移動を遅延実行に予約します
#   ]
#   引数: [snapshot: 所有個体・パーティ・警告を含む表示用の状態（Dictionary）]
#   戻り値: [result: なし]
# }
func show_snapshot(snapshot: Dictionary) -> void:
	var records: Dictionary = snapshot.get("records", {})
	# 子ページは一覧と同じ順番で切り替え、読み直した後は必ず一覧から始めます。
	_records = records.values()
	detail_button.disabled = _records.is_empty()
	_set_detail_visible(false)
	heading.text = "パーティ・保有個体（%d体）" % records.size()
	var lines: PackedStringArray = ["現在パーティ（最大4枠）"]
	for index in 4:
		var entry: Dictionary = snapshot.get("party", [])[index] if index < snapshot.get("party", []).size() else {}
		var record: Variant = entry.get("record")
		var text := "空き枠"
		if record is Dictionary:
			text = StatusView.summary_text(record)
		elif entry.get("id") != null:
			text = "読込不可: " + str(entry["id"])
		lines.append("%d. %s" % [index + 1, text])
	lines.append("\n保有個体 / 名前とAIは「くわしく見る」から変えられます。Lv・＋の編集は未対応です。")
	for id: String in records:
		var record: Dictionary = records[id]
		var ai: Dictionary = record["ai"]
		lines.append(StatusView.summary_text(record) + "\n  ID: " + id)
		lines.append(_progression_summary(record.get("progression", {})))
		lines.append("  装備: %s / AI: %s・%s / 戦闘経験: %s回\n" % [
			StatusView.equipment_text(record["monster"].get("equipment_id"), item_names),
			str(ai.get("profile", "normal")),
			str(ai.get("tactic", "balanced")), str(ai.get("battles", 0)),
		])
	if records.is_empty():
		lines.append("初めての冒険では、メニューの「冒険を保存する」で初期仲間を作成します。" if snapshot.get("new_profile", false)
			else "このセーブに読込可能な個体はありません。既存セーブへ初期仲間は自動追加しません。")
	for warning in snapshot.get("warnings", []):
		lines.append("注意: " + str(warning))
	body.text = "\n".join(lines)
	scrolling.set_deferred("scroll_vertical", 0)
	# 開いた直後は操作部品が一つも選ばれていないため、編成ボタンへ置きます。
	# 理由: 再表示のたびに奪うと、利用者が別の操作を選んでいる最中に選択位置が戻るためです。
	if not _has_visible_focus_in_list():
		_focus_edit_button_if_shown.call_deferred()


# {
#   責務: [_has_visible_focus_in_list: 一覧（自身と子孫）の表示中の部品がフォーカスを持つかを返します。]
#   処理: [
#     1: 現在のフォーカス先を取得します
#     2: フォーカス先が一覧の内側で表示中なら真を返します
#   ]
#   引数: []
#   戻り値: [result: 一覧内の表示中の部品がフォーカスを持つならtrue（bool）]
# }
func _has_visible_focus_in_list() -> bool:
	var owner := get_viewport().gui_get_focus_owner()
	return owner != null and (owner == self or is_ancestor_of(owner)) and owner.is_visible_in_tree()


# {
#   責務: [_focus_edit_button_if_shown: 遅延実行の時点で一覧内の別の表示中部品がフォーカスを持たず、編成ボタンが表示中の場合だけ、そのボタンへフォーカスを移します。]
#   処理: [
#     1: 遅延実行の時点で一覧内の表示中の部品がフォーカスを持つなら、何もせず戻ります（利用者の選択を奪わないため）
#     2: 同じ処理内で子ページが開かれて編成ボタンが隠れていれば、何もせず戻ります
#     3: 表示中であれば編成ボタンへフォーカスを移します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _focus_edit_button_if_shown() -> void:
	# 予約後に別の部品へ移った選択を上書きしないよう、実行時点のフォーカスを改めて確かめます。
	if _has_visible_focus_in_list():
		return
	# 遅延登録後に open_detail などで隠れたボタンへフォーカスを戻すと、操作できない位置に残るため確かめます。
	if edit_button.is_visible_in_tree():
		edit_button.grab_focus()


# {
#   責務: [_progression_summary: 所有個体台帳・表示のprogression・summaryを求める]
#   処理: [1: 所有個体台帳・表示のprogression・summaryを求める]
#   引数: [progression: progression（Dictionary）]
#   戻り値: [result: 所有個体台帳・表示のprogression・summaryを求めるための結果（String）]
# }
static func _progression_summary(progression: Dictionary) -> String:
	if not progression.get("ok", false):
		return "  基礎能力値/習得スキル: 読込不可（完成能力値ではありません）"
	var lines: PackedStringArray = ["  基礎能力値（＋/装備補正前）: " + StatusView.stats_text(progression["stats"]),
		"  Lv習得スキルID（＋追加前）: " + StatusView.skill_text(progression["skill_ids"])]
	var modified: Dictionary = progression.get("modifiers", {})
	if not modified.get("ok", false):
		lines.append("  補正後能力値: 読込不可（基礎値を補正後の代用にしません）: " + str(modified.get("message", "未構築")))
	else:
		lines.append("  補正後能力値（＋/装備）: " + StatusView.stats_text(modified["stats"]))
		lines.append("  使用可能スキルID（Lv習得＋＋追加）: " + StatusView.skill_text(modified["skill_ids"]))
		for note in modified.get("warnings", []):
			lines.append("  注意: " + str(note))
	return "\n".join(lines)


# {
#   責務: [open_detail: 先頭の個体のステータスを子ページで開きます。]
#   処理: [
#     1: 個体がない場合は何もしません
#     2: 一覧の部品を隠し、先頭の個体を表示して子ページへフォーカスします
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func open_detail() -> void:
	if _records.is_empty():
		return
	_set_detail_visible(true)
	_show_record_at(0)
	# 隠した一覧のボタンからフォーカスが失われるため、子ページへ移します。
	status_view.next_button.grab_focus()


# {
#   責務: [close_detail: 子ページを1段閉じます。装備はステータスへ、ステータスは一覧へ戻ります。]
#   処理: [
#     1: 装備の子ページが開いていれば、ステータスへ戻して終えます
#     2: 子ページが開いていない場合は何もしません
#     3: 一覧の部品を表示し、くわしく見るへフォーカスします
#   ]
#   引数: []
#   戻り値: [result: 子ページを閉じた場合だけtrue]
# }
func close_detail() -> bool:
	if close_equipment():
		return true
	if close_ai():
		return true
	if close_rename():
		return true
	if not status_view.visible:
		return false
	_set_detail_visible(false)
	detail_button.grab_focus()
	return true


# {
#   責務: [_set_detail_visible: 一覧の部品と子ページの表示を入れ替えます。]
#   処理: [1: 一覧の4部品とステータスへ、互いに反対の表示状態を設定し、装備とAIと名前の子ページは隠します。]
#   引数: [detail: 子ページを表示する場合はtrue]
#   戻り値: [result: なし]
# }
func _set_detail_visible(detail: bool) -> void:
	for control: Control in [heading, _help, _actions, scrolling]:
		control.visible = not detail
	status_view.visible = detail
	equipment_view.visible = false
	ai_view.visible = false
	rename_view.visible = false


# {
#   責務: [_show_record_at: 指定の順番の個体を子ページへ表示します。]
#   処理: [
#     1: 個体がない場合は何もしません
#     2: 範囲外の順番を反対側の端へ循環させ、前の付け替えの結果の文を消して表示します
#   ]
#   引数: [position: 表示する順番（0始まり、範囲外を許可）]
#   戻り値: [result: なし]
# }
func _show_record_at(position: int) -> void:
	# 個体がない時は posmod の除算が0で失敗するため、何もせず戻ります。
	if _records.is_empty():
		return
	_position = posmod(position, _records.size())
	status_view.show_note("")
	status_view.show_record(_records[_position], _position, _records.size())


# {
#   責務: [handle_key: 表示中のページに応じて、個体の切り替えとスクロールのキーを処理します。]
#   処理: [
#     1: 装備・AI・名前の子ページでは何も処理せず、一覧の操作部品へ任せます。ステータスの表示中はステータスへ渡します
#     2: 一覧ではスクロール用のキーだけを処理します
#   ]
#   引数: [key: キー（int）]
#   戻り値: [result: この画面で処理した場合だけtrue]
# }
func handle_key(key: int) -> bool:
	# TabとEnterはGodotの操作部品へ渡し、台帳のボタンもキーボードで押せます。
	if equipment_view.visible or ai_view.visible or rename_view.visible:
		return false
	if status_view.visible:
		return status_view.handle_key(key)
	return StatusView.scroll_by_key(scrolling, key)
