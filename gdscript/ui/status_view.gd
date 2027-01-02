# {
#   責務: [status_view: 所有個体1体の状態を読み取り専用で表示し、前・次・戻る・装備の付け替えの操作を通知します。保存やゲーム状態は扱いません。]
#   フィールド: [
#     heading: 表示中の順番を示す見出し（Label）
#     body: 個体の項目を並べた本文（Label）
#     scrolling: 本文のスクロール領域（ScrollContainer）
#     previous_button: 前の個体を要求するボタン（Button）
#     next_button: 次の個体を要求するボタン（Button）
#     back_button: 所有一覧へ戻る要求のボタン（Button）
#     equip_button: 表示中の個体の装備の付け替えを要求するボタン（Button）
#     ai_button: 表示中の個体のAIを変える要求のボタン（Button）
#     rename_button: 表示中の個体の名前を変える要求のボタン（Button）
#     note: 付け替えの結果や、開けない理由（Label）
#     item_names: 装備IDから表示名への辞書。無いIDはそのまま表示します（Dictionary）
#     experience_rules: 検査済みの経験値の設定。未設定なら次のLvまでを表示しません（Dictionary）
#   ]
# }
extends VBoxContainer

signal previous_requested
signal next_requested
signal back_requested
signal equip_requested
signal ai_requested
signal rename_requested
const Style = preload("res://ui/pixel_theme.gd")
const ExperienceRules = preload("res://engine/experience_rules.gd")
var experience_rules: Dictionary = {}
var heading: Label
var body: Label
var scrolling: ScrollContainer
var previous_button: Button
var next_button: Button
var back_button: Button
var equip_button: Button
var ai_button: Button
var rename_button: Button
var note: Label
var item_names: Dictionary = {}


# {
#   責務: [_ready: 見出し・操作ボタン・スクロールする本文を組み立てます。]
#   処理: [
#     1: 見出しと操作説明を配置します
#     2: 前・次・戻る・そうびをかえる・AIをかえる・名前をかえるのボタンを通知へ接続し、フォーカスを循環させます
#     3: 本文のスクロール領域を配置します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	heading = Label.new()
	add_child(heading)
	var help := Label.new()
	help.text = "←→  個体の切替    ↑↓ / PageUp・Down  スクロール    Esc  戻る"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	# 操作は本文より上に置き、長い本文でも隠れないようにします。
	var actions := HBoxContainer.new()
	add_child(actions)
	previous_button = Style.button("前の個体")
	previous_button.pressed.connect(func(): previous_requested.emit())
	actions.add_child(previous_button)
	next_button = Style.button("次の個体")
	next_button.pressed.connect(func(): next_requested.emit())
	actions.add_child(next_button)
	back_button = Style.button("一覧へ戻る")
	back_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_button.pressed.connect(func(): back_requested.emit())
	actions.add_child(back_button)
	# 既存の操作順を変えないよう、装備とAIの操作は末尾へ置きます。
	equip_button = Style.button("そうびをかえる")
	equip_button.pressed.connect(func(): equip_requested.emit())
	actions.add_child(equip_button)
	ai_button = Style.button("AIをかえる")
	ai_button.pressed.connect(func(): ai_requested.emit())
	actions.add_child(ai_button)
	rename_button = Style.button("名前をかえる")
	rename_button.pressed.connect(func(): rename_requested.emit())
	actions.add_child(rename_button)
	Style.cycle_focus([previous_button, next_button, back_button, equip_button, ai_button, rename_button])
	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.hide()
	add_child(note)
	# 矢印キーは本文のスクロールに使うため、スクロール領域自体はフォーカスを持ちません。
	scrolling = ScrollContainer.new()
	scrolling.custom_minimum_size.y = 220
	scrolling.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scrolling.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scrolling.focus_mode = Control.FOCUS_NONE
	add_child(scrolling)
	body = Label.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_constant_override("line_spacing", 6)
	scrolling.add_child(body)


# {
#   責務: [show_record: 指定の個体の状態を表示し、本文を先頭へ戻します。]
#   処理: [
#     1: 順番を見出しへ表示します
#     2: 名前・経験値・次のLvまで・能力値・装備・AIの項目を本文へ並べます
#   ]
#   引数: [
#     record: 所有一覧のsnapshotが持つ個体レコード
#     position: 所有一覧の中の順番（0始まり）
#     total: 所有個体の総数
#   ]
#   戻り値: [result: なし]
# }
func show_record(record: Dictionary, position: int, total: int) -> void:
	heading.text = "ステータス（%d / %d）" % [position + 1, total]
	var monster: Dictionary = record["monster"]
	var ai: Dictionary = record["ai"]
	var lines: PackedStringArray = [summary_text(record), "経験値: " + _count_text(monster.get("experience", 0))]
	var next_level := _next_level_text(record)
	if not next_level.is_empty():
		lines.append(next_level)
	lines.append_array(_ability_lines(record.get("progression", {})))
	lines.append("装備: " + equipment_text(monster.get("equipment_id"), item_names))
	lines.append(
		(
			"AI: %s・%s / 戦闘回数: %s回"
			% [str(ai.get("profile", "normal")), str(ai.get("tactic", "balanced")), _count_text(ai.get("battles", 0))]
		)
	)
	body.text = "\n".join(lines)
	# 本文の高さが確定してから先頭へ戻すため、遅延して設定します。
	scrolling.set_deferred("scroll_vertical", 0)


# {
#   責務: [show_note: 付け替えの結果や開けない理由を表示します。空なら行を隠します]
#   処理: [1: 文を設定し、空でない時だけ表示します]
#   引数: [text: 表示する文（String）]
#   戻り値: [result: なし（void）]
# }
func show_note(text: String) -> void:
	note.text = text
	note.visible = not text.is_empty()


# {
#   責務: [equipment_text: 装備IDを表示名にします]
#   処理: [1: nullは「なし」、名前があれば名前、未知のIDはIDのままにします]
#   引数: [
#     id: 装備ID（Variant）
#     names: 装備IDから表示名への辞書（Dictionary）
#   ]
#   戻り値: [result: 表示する文字列（String）]
# }
static func equipment_text(id: Variant, names: Dictionary) -> String:
	if id == null:
		return "なし"
	return str(names.get(id, id))


# {
#   責務: [_next_level_text: 次のレベルまでの残り経験値の行を作ります]
#   処理: [1: 設定が無いか経験値が不正なら空にし、Lv100は最大レベル、ほかは種族の曲線で残りを出します]
#   引数: [record: 個体レコード（Dictionary）]
#   戻り値: [result: 表示する行。表示しない時は空（String）]
# }
func _next_level_text(record: Dictionary) -> String:
	var monster: Dictionary = record["monster"]
	var experience: int = ExperienceRules.experience_value(monster)
	if experience_rules.is_empty() or experience < 0:
		return ""
	var left: int = ExperienceRules.remaining(
		experience_rules, int(monster.get("level", 1)), experience, record["species"].get("experience_curve")
	)
	return "最大レベルです" if left < 0 else "次のLvまで: あと%d" % left


# {
#   責務: [summary_text: 個体の名前・種族・Lv・＋の数を1行の文字列にします。]
#   処理: [1: 種族の表示名がない場合は種族IDを使って組み立てます。]
#   引数: [record: 個体レコード（Dictionary）]
#   戻り値: [result: 所有一覧とステータス画面で共通の見出し行（String）]
# }
static func summary_text(record: Dictionary) -> String:
	var monster: Dictionary = record["monster"]
	return (
		"%s（%s） Lv.%d / ＋%d"
		% [
			monster["name"],
			record["species"].get("display_name", monster["species_id"]),
			int(monster.get("level", 1)),
			monster.get("plus_choices", []).size()
		]
	)


# {
#   責務: [stats_text: 能力値を1行の文字列にします。]
#   処理: [1: HP・MP・攻・防・速・魔の順に並べます。]
#   引数: [stats: 能力値（Dictionary）]
#   戻り値: [result: 所有一覧とステータス画面で共通の能力値の表記（String）]
# }
static func stats_text(stats: Dictionary) -> String:
	return (
		"HP %d / MP %d / 攻 %d / 防 %d / 速 %d / 魔 %d"
		% [stats["hp"], stats["mp"], stats["attack"], stats["defense"], stats["speed"], stats["magic"]]
	)


# {
#   責務: [skill_text: スキルIDの一覧を1行の文字列にします。]
#   処理: [1: IDをコンマで連結し、空の場合は「なし」にします。]
#   引数: [ids: スキルIDの一覧（Array）]
#   戻り値: [result: 所有一覧とステータス画面で共通のスキルIDの表記（String）]
# }
static func skill_text(ids: Array) -> String:
	var skills: PackedStringArray = []
	for id in ids:
		skills.append(str(id))
	return ", ".join(skills) if not skills.is_empty() else "なし"


# {
#   責務: [scroll_by_key: スクロール用のキーに応じて、指定の領域を縦に移動します。]
#   処理: [1: 上下は32px、PageUpとPageDownは1画面分、HomeとEndは端へ移動します。]
#   引数: [
#     target: 移動するスクロール領域
#     key: 押されたキー
#   ]
#   戻り値: [result: スクロール用のキーを処理した場合だけtrue]
# }
static func scroll_by_key(target: ScrollContainer, key: int) -> bool:
	var bar := target.get_v_scroll_bar()
	match key:
		KEY_UP:
			target.scroll_vertical -= 32
		KEY_DOWN:
			target.scroll_vertical += 32
		KEY_PAGEUP:
			target.scroll_vertical -= int(bar.page)
		KEY_PAGEDOWN:
			target.scroll_vertical += int(bar.page)
		KEY_HOME:
			target.scroll_vertical = 0
		KEY_END:
			target.scroll_vertical = int(bar.max_value - bar.page)
		_:
			return false
	return true


# {
#   責務: [handle_key: 左右キーで個体の切り替えを通知し、他はスクロールとして処理します。]
#   処理: [
#     1: 左右キーは前後の個体の要求を通知します
#     2: それ以外はスクロール用のキーだけを受け取ります
#   ]
#   引数: [key: 押されたキー]
#   戻り値: [result: この画面で処理した場合だけtrue。TabとEnterは操作部品へ渡すためfalse]
# }
func handle_key(key: int) -> bool:
	match key:
		KEY_LEFT:
			previous_requested.emit()
		KEY_RIGHT:
			next_requested.emit()
		_:
			return scroll_by_key(scrolling, key)
	return true


# {
#   責務: [_ability_lines: 能力値とスキルIDの行を、読込の成否に応じて作ります。]
#   処理: [
#     1: 基礎の再構築に失敗した場合は、読込不可だけを返します
#     2: 補正に失敗した場合は、理由と補正前の値を分けて返します
#     3: 成功した場合は、補正後の値・スキルID・補正の注意を返します
#   ]
#   引数: [progression: 能力値の再構築結果（Dictionary）]
#   戻り値: [result: 本文へ追加する行（PackedStringArray）]
# }
static func _ability_lines(progression: Dictionary) -> PackedStringArray:
	if not progression.get("ok", false):
		return ["能力値: 読込不可", "スキルID: 読込不可"]
	var label := "能力値（＋/装備の補正後）: "
	var modified: Dictionary = progression.get("modifiers", {})
	# 補正前の値を補正後の代わりに見せないため、失敗時は別の行へ明記します。
	if not modified.get("ok", false):
		return [
			label + "読込不可: " + str(modified.get("message", "未構築")),
			"補正前の能力値: " + stats_text(progression["stats"]),
			"スキルID: 読込不可",
		]
	var lines: PackedStringArray = [label + stats_text(modified["stats"]), "スキルID: " + skill_text(modified["skill_ids"])]
	# 補正されなかった項目がある場合に、値の読み違いを防ぎます。
	for note in modified.get("warnings", []):
		lines.append("注意: " + str(note))
	return lines


# {
#   責務: [_count_text: 経験値や回数を、保存された値を変えずに表示用の文字列にします。]
#   処理: [1: 有限で整数値の小数型のうち、64bit整数の範囲内（abs(value) < 2^63）のものだけ小数点なしで表記します。範囲外や小数部のある値は、str(value)のまま返します。]
#   引数: [value: 保存された値]
#   戻り値: [result: 表示用の文字列（String）]
# }
static func _count_text(value: Variant) -> String:
	# 範囲外をint()へ変換すると値が壊れるため、範囲内に限ります。
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 9223372036854775808.0:
		return str(int(value))
	return str(value)
