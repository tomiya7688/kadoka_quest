# {
#   責務: [battle_scene_application: 開始済みの戦闘Sessionと戦闘画面の表示部品を仲介し、味方の操作で戦闘を決着まで進めます。]
#   フィールド: [
#     COMMANDS: 味方の手番で出すコマンド名の並び
#     COMMAND_SKILLS: COMMANDSと同じ並びのスキルid
#     SKILL_COMMAND: 使える特技がある味方だけに出すコマンド名
#     NO_MP_LINE: MPが足りない特技を選んだ時の戦闘ログ
#     ROLL_LIMIT: 1未満の乱数を求める判定へ渡す値の上限
#     _judged_ticket: ねむりとまひを判定し終えた行動予約。同じ番を二度判定しないために保持します
#     ITEM_COMMAND: 所持品を渡された場合だけ末尾に出すコマンド名
#     BUNDLE_ID: 全体回復の道具「まとめたみかん」のアイテムID。消費にもこのIDを使います
#     BACK_COMMAND: 道具・対象の選択を取り消して元のコマンドへ戻る項目名
#     BUNDLE_USED_LINE: まとめたみかんを使えた時の戦闘ログ
#     ESCAPE_COMMAND: 常に末尾へ出す逃走のコマンド名
#     SCOUT_COMMAND: 誘える敵がいる時だけ、逃走の前に出すスカウトのコマンド名
#     _recruits: 種族idからrecruit設定への辞書。空なら「スカウト」を出しません
#     view: 戦闘画面の表示部品
#     log_lines: 戦闘ログの行の並び
#     _session: 開始済みの戦闘Session
#     _enemy_skill: 敵の手番で使うスキルidを返す関数
#     _roll: 0以上1以下の乱数を返す関数
#     _inventory: 道具の消費を保存する所持品。渡されない戦闘ではnull
#     _fruit_items: 果物の使用に使う検証済みカタログのitems辞書。未設定なら空
#     _item_names: 戦利品の文に使う道具・装備の表示名。未設定なら果物の名前かID
#     _ticket: 入力を待っている味方の行動予約
#     _menu: 選択画面の段階。空ならコマンド、item/targetは道具と対象の一覧、skill/skill_targetは特技と対象の一覧
#     _menu_item: 対象を選んでいる道具のID
#     _menu_targets: 対象の一覧に並べた味方の個体id
#     _menu_items: 道具の一覧を開いた時に読んだ、所持数1以上の定義済み道具（id・name・count）の並び。一覧と選択の並びを一致させるため、開いた時の1回だけ読みます
#     _menu_skill: 対象を選んでいる特技の項目
#     _started: 戦闘の進行を開始したかどうか
#     _waiting: 味方の入力を受け付けているかどうか
#     _winner: 決着した戦闘の勝者（allies/enemies）。決着前は空
#     _returned: 戻る要求を通知済みかどうか
#     _drop_tables: 種族idごとのドロップ表。既定は空の表で、field_applicationがdata/items/drops.jsonから設定します
#     _fixed_rewards: 勝利時に必ず入る固定の報酬。既定は空
#     _drop_roll: ドロップ抽選の乱数を返す関数。未設定なら戦闘の乱数
#     _gold_table: 種族idごとの所持金（int）の表。既定は空で、field_applicationがdata/items/drops.jsonから設定します
#     _rewarded: 勝利の報酬を入れ終えたかどうか
#   ]
# }
extends Control

const Rewards = preload("res://engine/battle_rewards.gd")
const Dialogue = preload("res://engine/battle_dialogue_contract.gd")
const View = preload("res://ui/battle_view.gd")
const Style = preload("res://ui/pixel_theme.gd")
const Order = preload("res://engine/turn_order.gd")
const Numbers = preload("res://engine/attack_numbers.gd")
const EnemyAction = preload("res://application/enemy_action.gd")
const StatusTurn = preload("res://engine/status_turn_action.gd")
const COMMANDS := ["こうげき", "ぼうぎょ"]
const COMMAND_SKILLS := ["attack", "defend"]
# 道具はスキルではないため、スキルidを持たないコマンドとして末尾へ足します。
const ITEM_COMMAND := "どうぐ"
# 全体回復の道具「まとめたみかん」の定義ID。消費と、生存味方全員を回復する割合のカタログ参照に使います。
const BUNDLE_ID := "orange_bundle"
# 単体回復の道具「みかん」の定義ID。味方1体を選んで use_fruit で使います。
const BACK_COMMAND := "もどる"
const SKILL_COMMAND := "とくぎ"
const NO_MP_LINE := "MPが足りません。"
const ROLL_LIMIT := 0.999999
const BUNDLE_USED_LINE := "まとめたみかんを分けた。パーティのHPが回復した。"
const PartyItem = preload("res://engine/party_item_action.gd")
const FruitCatalog = preload("res://engine/fruit_catalog.gd")
const ESCAPE_COMMAND := "にげる"
const SCOUT_COMMAND := "スカウト"
signal battle_finished(winner: String)
signal battle_halted(reason: String)
# 味方の逃走が成功し、勝敗なしで戦闘を終えたことを通知します。
signal battle_escaped
# 味方のスカウトが成功し、勝敗なしで戦闘を終えたことを通知します。
signal battle_scouted
# 決着後に利用者が戻る操作をしたことを、勝者とともに通知します。
signal return_requested(winner: String)
var view: Control
var log_lines: Array[String] = []
var _session: RefCounted
var _recruits: Dictionary = {}
var _enemy_skill: Callable
var _roll: Callable
var _inventory: RefCounted
var _fruit_items: Dictionary = {}
var _item_names: Dictionary = {}
var _menu := ""
var _menu_item := ""
var _menu_targets: Array = []
var _menu_items: Array = []
var _menu_skill: Dictionary = {}
var _ticket: Dictionary = {}
# ねむりとまひを判定し終えた行動予約です。同じ番を描き直しても判定し直しません。
var _judged_ticket: Dictionary = {}
var _started := false
# この戦闘で敵が攻撃しない行動を実行したかを、行動者のidごとに覚えます。戦闘ごとに空へ戻します。
var _enemy_non_attacks: Dictionary = {}
var _waiting := false
var _winner := ""
var _returned := false
var _drop_tables: Dictionary = {}
var _fixed_rewards: Array = []
var _drop_roll: Callable = Callable()
var _gold_table: Dictionary = {}
var _rewarded := false
# 種族idから種族定義辞書（battle_dialoguesを含む）への表。未設定ならセリフは表示しません。
var _species_data: Dictionary = {}
# 敵の絵の取得元。未設定なら敵の絵は描きません（戦闘は続きます）。
var _portrait_source := Callable()


# {
#   責務: [_ready: 画面全体へ表示部品を置き、コマンドの通知を受け取れるようにします。]
#   処理: [1: テーマを設定し、不透明な背景と表示部品を追加してコマンドの通知を接続します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Style.create()
	# 背面のフィールド表示が透けないよう、最初の子として不透明な背景で全面を覆います。
	var backdrop := ColorRect.new()
	# 白い文字（モンスター名・HP/MP）が読めるよう、白ではなく黒の背景にします。
	backdrop.color = Style.INK
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view = View.new()
	add_child(view)
	view.command_selected.connect(_on_command_selected)
	view.return_selected.connect(_on_return_selected)
	# 取得元は画面を作る前に渡されることもあるため、作成後に画面へ渡します。
	view.set_portrait_source(_portrait_source)


# {
#   責務: [set_species_data: 戦闘セリフ評価に使う種族定義辞書を設定します]
#   処理: [1: 種族idをキーとする辞書を複製して保持します]
#   引数: [data: 種族idから種族定義辞書への表（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func set_species_data(data: Dictionary) -> void:
	_species_data = data.duplicate(true)


# {
#   責務: [_take_hit_event: 被ダメージ時の戦闘セリフ評価イベント辞書を作ります]
#   処理: [1: ダメージ量・最大HP比・被弾後HP比を算出してイベント辞書を返します]
#   引数: [
#     member: 行動前の対象スナップショット（Dictionary）
#     dealt: 実際に減らしたHP（int）
#     skill_id: 使用したスキルid（String）
#     element: 属性名（String）
#   ]
#   戻り値: [result: battle_dialogue_contract用のイベント辞書（Dictionary）]
# }
func _take_hit_event(member: Dictionary, dealt: int, skill_id: String = "", element: String = "") -> Dictionary:
	var max_hp := maxi(1, int(member.get("stats", {}).get("hp", 1)))
	var after_hp := maxi(0, int(member.get("hp", 0)) - maxi(0, dealt))
	return {
		"event": "take_hit",
		"species_id": str(member.get("identity", {}).get("species_id", "")),
		"skill_id": skill_id,
		"element": element,
		"damage": dealt,
		"damage_ratio": float(dealt) / float(max_hp),
		"actor_hp_ratio": float(after_hp) / float(max_hp),
	}


# {
#   責務: [_append_battle_dialogue: 戦闘イベントに一致する種族セリフを1件だけ戦闘ログへ追加します]
#   処理: [
#     1: 種族定義が登録済みならselect_battle_dialogueで一致セリフを選択する
#     2: 一致かつ本文が空でなければ「名前「セリフ」」形式でlog_linesへ追加する
#   ]
#   引数: [
#     member: セリフ判定対象の個体スナップショット（Dictionary）
#     event: 判定対象の戦闘イベント辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _append_battle_dialogue(member: Dictionary, event: Dictionary) -> void:
	var species_id := str(member.get("identity", {}).get("species_id", ""))
	if species_id.is_empty() or not _species_data.has(species_id):
		return
	var selected: Variant = Dialogue.select_battle_dialogue(_species_data[species_id], event)
	if not selected is Dictionary:
		return
	var text := str(selected.get("text", "")).strip_edges()
	if not text.is_empty():
		log_lines.append("%s「%s」" % [_name_of(member), text])


# {
#   責務: [_append_skill_dialogues: 実行した特技で被弾した対象の条件付きセリフを戦闘ログへ追加します]
#   処理: [
#     1: ブレスは全体対象ごと、それ以外の攻撃系ルートは単体対象について吸収を除外する
#     2: take_hitイベントを作成し、_append_battle_dialogueで一致セリフを追加する
#   ]
#   引数: [
#     entry: 実行した特技の項目（Dictionary）
#     result: 実行に成功したSessionの結果（Dictionary）
#     before: 行動前のsnapshot（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _append_skill_dialogues(entry: Dictionary, result: Dictionary, before: Dictionary) -> void:
	var route := str(entry.get("route", ""))
	var skill_id := str(entry.get("id", ""))
	var element := str(entry.get("element", ""))
	if route == "breath":
		for item: Dictionary in result.get("targets", []):
			var hit_target: Dictionary = item.get("target", {})
			var hit_numbers: Dictionary = item.get("numbers", {})
			# 吸収した対象と外れた対象には、被弾の台詞を出しません。
			if item.get("missed", false) or hit_numbers.get("resistance_kind", "") == "absorb":
				continue
			var hit_member := _member(before, str(hit_target.get("side", "")), str(hit_target.get("id", "")))
			_append_battle_dialogue(
				hit_member, _take_hit_event(hit_member, int(hit_numbers.get("dealt", 0)), skill_id, element)
			)
		return
	if route in ["physical", "status_physical", "magic", "status_magic", "self_damage_magic", "drain_mp"]:
		var target: Dictionary = result.get("target", {})
		var hurt := _member(before, str(target.get("side", "")), str(target.get("id", "")))
		var dealt := 0
		if route == "status_physical":
			dealt = int(result.get("dealt", 0))
		elif route == "status_magic":
			var magic_numbers: Dictionary = result.get("numbers", {}).get("magic", {})
			if magic_numbers.get("resistance_kind", "") == "absorb":
				return
			dealt = int(result.get("dealt", 0))
		else:
			var numbers: Dictionary = result.get("numbers", {})
			if numbers.get("resistance_kind", "") == "absorb":
				return
			dealt = int(numbers.get("dealt", 0))
		_append_battle_dialogue(hurt, _take_hit_event(hurt, dealt, skill_id, element))


# {
#   責務: [set_portrait_source: 敵の絵の取得元を保持し、戦闘画面へ渡します。画像の読込はしません。]
#   処理: [1: 取得元を保持し、画面が作成済みなら画面へ渡します。]
#   引数: [
#     source: 種族idを受け取り、絵のTexture2D（無ければnull）を返す関数
#   ]
#   戻り値: [result: なし（void）]
# }
func set_portrait_source(source: Callable) -> void:
	_portrait_source = source
	if view != null:
		view.set_portrait_source(source)


# {
#   責務: [start: 開始済みの戦闘Sessionを受け取り、最初の味方の手番か決着まで進めます。]
#   処理: [
#     1: シーンツリーへ追加する前の呼出し、二重開始、未開始のSessionを拒否します
#     2: 敵の行動と乱数の関数、所持品を保持し、進行を始めます
#   ]
#   引数: [
#     session: 開始済みの戦闘Session application
#     enemy_skill: snapshotと行動予約を受け取り、敵が使うスキルidを返す関数
#     roll: 0以上1以下の乱数を返す関数
#     inventory: 道具に使う所持品（inventory.gd）。省略かnullなら「どうぐ」を出しません
#   ]
#   戻り値: [result: okと、拒否した場合はreasonを持つ辞書]
# }
func start(session: RefCounted, enemy_skill: Callable, roll: Callable, inventory: RefCounted = null) -> Dictionary:
	if view == null:
		return {"ok": false, "reason": "scene_not_ready"}
	if _started:
		return {"ok": false, "reason": "already_started"}
	if session.snapshot()["phase"] == "not_started":
		return {"ok": false, "reason": "session_not_started"}
	_started = true
	_enemy_non_attacks = {}
	_judged_ticket = {}
	_session = session
	_enemy_skill = enemy_skill
	_roll = roll
	_inventory = inventory
	_advance()
	return {"ok": true}


# {
#   責務: [_advance: 味方の入力待ち、決着、停止のいずれかになるまで手番を進めます。]
#   処理: [
#     1: 行動予約を取り、ねむり/まひで動けない番は入力も行動選択もせずに使い終えます
#     2: 敵の手番は受け取った関数の行動で解決します
#     3: ラウンドの終端では状態のダメージを適用して次のラウンドを始めます
#     4: 味方の手番では画面を更新して入力を待ちます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _advance() -> void:
	while true:
		var step: Dictionary = _session.next_actor()
		if not step["ok"]:
			_halt(_reason_of(step))
			return
		match step["status"]:
			"offered", "pending":
				var pending: Dictionary = step["pending"]
				# 解決の途中で止まった予約は再実行しません。二重適用を防ぐためです。
				if pending["stage"] != "offered":
					_halt("action_not_finished")
					return
				var ticket: Dictionary = pending["ticket"]
				if _judged_ticket != ticket:
					_judged_ticket = ticket.duplicate(true)
					var rested: String = _rest_if_blocked(ticket)
					if rested == "rested":
						continue
					if rested != "":
						_halt(rested)
						return
				if ticket["actor"]["side"] == "allies":
					_ticket = ticket
					_waiting = true
					_menu = ""
					_show(_commands())
					return
				# 行動選択へは、この戦闘で攻撃しない行動を使い終えたかを印として渡します。
				var enemy_ticket: Dictionary = ticket.duplicate(true)
				enemy_ticket["non_attack_used"] = _enemy_non_attacks.has(str(ticket["actor"]["id"]))
				var skill := str(_enemy_skill.call(_session.snapshot(), enemy_ticket))
				var route := "defend" if skill == "defend" else _listed_route(ticket, skill)
				var enemy_result := _resolve(ticket, skill)
				# 実行できた攻撃しない行動だけを数えます。断られた分と、こうげきへの切替は数えません。
				if (
					enemy_result["ok"]
					and enemy_result.get("executed", false)
					and route != ""
					and EnemyAction.is_non_attack(route)
				):
					_enemy_non_attacks[str(ticket["actor"]["id"])] = true
				# 覚えた特技が断られ、番がまだ残っている時だけ、同じ番でこうげきへ1回だけ切り替えます。
				if not enemy_result["ok"] and _listed_route(ticket, skill) != "" and _offer_open():
					enemy_result = _resolve(ticket, "attack")
				if not enemy_result["ok"]:
					# 敵の拒否は同じ要求を繰り返すだけなので、進行を止めます。
					_halt(_reason_of(enemy_result))
					return
			"between_rounds", "round_finished":
				# 通常終了したラウンドだけ、次の行動順を作る前に終了時の状態ダメージを一回ずつ適用します。
				if step["status"] == "round_finished":
					var ticked: Dictionary = _apply_end_turn_statuses()
					if not ticked["ok"]:
						_halt(_reason_of(ticked))
						return
				var begun: Dictionary = _session.begin_round(_shuffled_participants())
				if not begun["ok"]:
					_halt(_reason_of(begun))
					return
			"stopped":
				_conclude()
				return
			_:
				_halt("unknown_session_status")
				return


# {
#   責務: [_rest_if_blocked: ねむりかまひで動けない番を使い終え、ログに書きます]
#   処理: [
#     1: 番の持ち主の状態を読み、どちらもなければ乱数を引かずに空文字を返します
#     2: ねむりは必ず休み、まひは25%の確率で休みます。ねむりがある時はまひを判定しません
#     3: ねむりは番の終わりに2/3の確率で目を覚まします
#   ]
#   引数: [ticket: 提示中の行動予約（Dictionary）]
#   戻り値: [result: 動ける場合は空文字、休んで番を使い終えた場合は"rested"、失敗は理由（String）]
# }
func _rest_if_blocked(ticket: Dictionary) -> String:
	var actor: Dictionary = ticket["actor"]
	var status: String = _session.blocking_status(actor)
	if status == "":
		return ""
	if status == StatusTurn.PARALYSIS_ID and _chance_roll() >= StatusTurn.PARALYSIS_SKIP_CHANCE:
		return ""
	var wake_roll := _chance_roll() if status == StatusTurn.SLEEP_ID else 0.0
	var actor_name := _name_of(_member(_session.snapshot(), actor["side"], actor["id"]))
	var result: Dictionary = _session.rest_turn(ticket, status, wake_roll)
	if not result["ok"]:
		return _reason_of(result)
	if not result["executed"]:
		return "rested"
	if status == StatusTurn.SLEEP_ID:
		log_lines.append("%sは眠っていて動けない。" % actor_name)
		if result["woke"]:
			log_lines.append("%sは目を覚ました。" % actor_name)
	else:
		log_lines.append("%sはまひして動けない。" % actor_name)
	return "rested"


# {
#   責務: [_apply_end_turn_statuses: 通常終了したラウンドの終了時状態ダメージを味方・敵の順に一回ずつ適用します]
#   処理: [
#     1: 味方を先に、次に敵を、Sessionの並びのまま個体ごとに終了時の適用を依頼する
#     2: 状態を設定していない戦闘は適用が存在しないため、そのまま成功として進める
#     3: それ以外の拒否は理由を返し、呼出元で進行を止める
#     4: 毒のダメージは戦闘ログに書く
#   ]
#   引数: []
#   戻り値: [result: okと、拒否した場合はreasonを持つ辞書]
# }
func _apply_end_turn_statuses() -> Dictionary:
	# Pythonの終端処理と同じく味方を先に、敵を後に並べ、一個体ずつ適用します。
	var teams: Dictionary = _session.snapshot()["teams"]
	for side in ["allies", "enemies"]:
		for member: Variant in teams.get(side, []):
			if not member is Dictionary:
				continue
			var key := {"side": side, "id": str(member["identity"]["id"])}
			var applied: Dictionary = _session.apply_end_turn_status(key)
			if applied["ok"]:
				for entry: Dictionary in applied.get("entries", []):
					if entry["id"] == "poison":
						log_lines.append("%sは毒で%dのダメージ。" % [_name_of(member), int(entry["dealt"])])
				for expired_name: String in applied.get("expired_statuses", []):
					log_lines.append("%sの%sが解けた。" % [_name_of(member), expired_name])
				continue
			# 状態を設定していない戦闘では、適用の対象になる状態が存在しません。
			if applied.get("reason") == "status_not_configured":
				return {"ok": true}
			return applied
	return {"ok": true}


# {
#   責務: [_on_command_selected: 味方が選んだコマンドを一度だけ受け付けます。]
#   処理: [
#     1: 入力待ちでない通知を無視します
#     2: 入力待ちを解除し、ボタンの通知の外で解決するよう予約します
#   ]
#   引数: [index: コマンドの並びの番号]
#   戻り値: [result: なし（void）]
# }
func _on_command_selected(index: int) -> void:
	if not _waiting or index < 0 or index >= _entries().size():
		return
	_waiting = false
	# 解決後の画面更新はボタンを作り直すため、ボタン自身の通知の中では行いません。
	_apply_command.call_deferred(index)


# {
#   責務: [_commands: 今の戦闘で味方へ出すコマンド名の並びを返します]
#   処理: [1: 使える特技がある場合だけ「とくぎ」を、所持品がある場合だけ「どうぐ」を、誘える敵がいる場合だけ「スカウト」を足し、最後に必ず「にげる」を足します]
#   引数: []
#   戻り値: [result: コマンド名の並び（Array）]
# }
func _commands() -> Array:
	var names: Array = COMMANDS.duplicate()
	if not _skills().is_empty():
		names.append(SKILL_COMMAND)
	if _inventory != null:
		names.append(ITEM_COMMAND)
	if not _recruits.is_empty() and _session.can_scout(_recruits):
		names.append(SCOUT_COMMAND)
	names.append(ESCAPE_COMMAND)
	return names


# {
#   責務: [_entries: 今の選択画面の段階に合わせて、画面へ出す項目名の並びを返します]
#   処理: [
#     1: コマンドの段階では _commands を返します
#     2: 道具の段階では、開いた時に読んだ所持品の「名前 x個数」と「もどる」を返します
#     3: 対象の段階では、生存している味方の名前と「もどる」を返します
#     4: 特技の段階では、「名前（MP 消費量）」の並びと「もどる」を返します
#   ]
#   引数: []
#   戻り値: [result: 項目名の並び（Array）]
# }
func _entries() -> Array:
	if _menu == "skill":
		var labels: Array = _skills().map(
			func(entry: Dictionary) -> String: return "%s（MP %d）" % [entry["name"], entry["mp_cost"]]
		)
		labels.append(BACK_COMMAND)
		return labels
	if _menu == "item":
		var item_labels: Array = _menu_items.map(
			func(entry: Dictionary) -> String: return "%s x%d" % [entry["name"], entry["count"]]
		)
		item_labels.append(BACK_COMMAND)
		return item_labels
	if _menu == "target" or _menu == "skill_target":
		var names: Array = []
		for id: String in _menu_targets:
			names.append(_name_of(_member(_session.snapshot(), "allies", id)))
		names.append(BACK_COMMAND)
		return names
	return _commands()


# {
#   責務: [_load_usable_items: 所持数が1以上で、果物か薬として定義がある道具を、定義の順に読みます]
#   処理: [
#     1: 所持品を1回読みます。未保存（not_found）は空の並びのok=true、ほかの読込失敗はok=falseと空の並びを返します
#     2: 果物カタログの定義の順に、所持数が1以上の道具だけを集めます
#   ]
#   引数: []
#   戻り値: [result: {ok: 読込に成功したか（bool）, items: id・name・countを持つDictionaryの並び（Array）}。読込失敗時はitemsが空]
# }
func _load_usable_items() -> Dictionary:
	var usable: Array = []
	if _inventory == null:
		return {"ok": true, "items": usable}
	var loaded: Dictionary = _inventory.load_items()
	if not loaded["ok"]:
		# まだ一度も保存していない（state.jsonが無い）時は、持ち物が空なので読込失敗にしません。
		if loaded["error"] == "not_found":
			return {"ok": true, "items": usable}
		# 壊れた・欠落した持ち物は読込失敗として、「使える道具がない」とは別に扱います。
		return {"ok": false, "items": usable}
	for item_id: String in _fruit_items:
		var count := int(loaded["items"].get(item_id, 0))
		if count >= 1:
			usable.append({"id": item_id, "name": str(_fruit_items[item_id].get("name", item_id)), "count": count})
	return {"ok": true, "items": usable}


# {
#   責務: [_apply_menu: 道具・特技の一覧と対象の一覧で選ばれた項目を処理します]
#   処理: [
#     1: 「もどる」なら一段戻って入力を待ち直します
#     2: 道具の一覧で選んだ道具がまとめたみかんなら確認なしで全体回復を使い、ほかは対象の一覧へ進みます
#     3: 対象の一覧では、選ばれた味方1体へ use_fruit で選んだ道具を使います
#     4: 特技の一覧と特技の対象の一覧は _apply_skill_menu へ回します
#   ]
#   引数: [index: 現在の項目の並びの番号]
#   戻り値: [result: なし（void）]
# }
func _apply_menu(index: int) -> void:
	var entries: Array = _entries()
	# 末尾は常に「もどる」なので、名前ではなく位置で判定します。
	if index == entries.size() - 1:
		# 対象の一覧からは道具か特技の一覧へ、一覧からはコマンドへ戻ります。
		_menu = {"target": "item", "skill_target": "skill"}.get(_menu, "")
		_waiting = true
		_show(_entries())
		return
	if _menu == "skill" or _menu == "skill_target":
		_apply_skill_menu(index)
		return
	if _menu == "item":
		_menu_item = str(_menu_items[index]["id"])
		if _menu_item == BUNDLE_ID:
			# 全体回復は、対象を選ばず確認なしで使います。
			_menu = ""
			_use_item()
			return
		# 単体回復は、使う前に対象の味方を選ばせます。
		_menu_targets = _standing_ally_ids()
		_menu = "target"
		_waiting = true
		_show(_entries())
		return
	var target_id: String = str(_menu_targets[index])
	_menu = ""
	# use_fruit は入力待ちを前提にするため、待ち状態へ戻してから呼びます。
	_waiting = true
	use_fruit(_menu_item, target_id)


# {
#   責務: [_skills: 入力を待っている味方が使える特技の一覧を返します]
#   処理: [1: 現在の行動予約の行動者をSessionへ渡します]
#   引数: []
#   戻り値: [result: 覚えた順の特技の項目（Array）]
# }
func _skills() -> Array:
	return _session.battle_skills(_ticket["actor"])


# {
#   責務: [_apply_skill_menu: 特技の一覧と対象の一覧で選ばれた項目を処理します]
#   処理: [
#     1: 対象の一覧なら、選ばれた味方へ特技を使います
#     2: 特技の一覧では、対象を選ぶ前と乱数を使う前にMPを確認し、不足なら同じ手番の入力へ戻します
#     3: 回復は対象の一覧を開き、それ以外はすぐに使います
#   ]
#   引数: [index: 現在の項目の並びの番号。「もどる」は呼出し元で処理済みです]
#   戻り値: [result: なし（void）]
# }
func _apply_skill_menu(index: int) -> void:
	if _menu == "skill_target":
		_menu = ""
		_use_skill(_menu_skill, str(_menu_targets[index]))
		return
	_menu_skill = _skills()[index]
	var actor: Dictionary = _ticket["actor"]
	# 速度強化の期間の抽選は行動予約に結び付くため、不足の検査は行動処理を呼ぶ前に行います。
	if int(_member(_session.snapshot(), actor["side"], actor["id"])["mp"]) < int(_menu_skill["mp_cost"]):
		_menu = ""
		_wait_again(NO_MP_LINE, "insufficient_mp")
		return
	if _menu_skill["target"] == "ally":
		_menu_targets = _standing_ally_ids()
		_menu = "skill_target"
		_waiting = true
		_show(_entries())
		return
	_menu = ""
	_use_skill(_menu_skill, "")


# {
#   責務: [_use_skill: 特技を一回実行し、結果をログに残して手番を進めます]
#   処理: [
#     1: 振り分け先に合わせた要求を作り、Sessionの入口へ渡します
#     2: 拒否なら理由をログに残し、同じ手番の入力を待ちます
#     3: 実行できたら結果の行を足し、次の行動者へ進めます
#   ]
#   引数: [
#     entry: 特技の項目（Dictionary）
#     target_id: 回復する味方の個体id。回復以外は使いません（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _use_skill(entry: Dictionary, target_id: String) -> void:
	var before: Dictionary = _session.snapshot()
	var speeds: Dictionary = _session.speeds()
	var result := _resolve_skill(_ticket, entry, target_id, before)
	if not result["ok"]:
		var reason := _reason_of(result)
		var line := NO_MP_LINE if reason == "insufficient_mp" else "こうどうできません（%s）" % reason
		_wait_again(line, reason)
		return
	var actor: Dictionary = _ticket["actor"]
	var actor_name := _name_of(_member(before, actor["side"], actor["id"]))
	if not result["executed"]:
		log_lines.append("%sは行動できなかった。" % actor_name)
	elif result.get("missed", false):
		_append_missed_lines(actor_name, entry, result)
	else:
		log_lines.append("%sの%s。%s" % [actor_name, entry["name"], _outcome(entry, result, before, speeds)])
		_append_skill_dialogues(entry, result, before)
		_append_missed_lines(actor_name, entry, result)
	_advance()


# {
#   責務: [_append_missed_lines: 外れた攻撃のログを、Python版と同じく外れた対象の数だけ足します]
#   処理: [1: 対象一覧を持つ結果は外れた対象ごと、単体の結果は外れた場合に一回だけ足します]
#   引数: [
#     actor_name: 行動者の表示名（String）
#     entry: 特技の項目（Dictionary）
#     result: 実行に成功したSessionの結果（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _append_missed_lines(actor_name: String, entry: Dictionary, result: Dictionary) -> void:
	# 単体の結果は対象一覧を持たないため、結果自体を一件として扱います。
	for item: Dictionary in result.get("targets", [result]):
		if item.get("missed", false):
			log_lines.append("%sの%sは外れた。" % [actor_name, entry["name"]])


# {
#   責務: [_resolve_skill: 特技の振り分け先に合わせた要求を作り、Sessionの入口を一回呼びます]
#   処理: [
#     1: 攻撃は相手の先頭を対象にし、こうげきと同じ範囲の乱数を渡します。状態だけの特技は相手の先頭と付与の判定値を渡します
#     2: 回復は指定の個体を対象にし、治療の判定値は1未満に抑えます
#     3: 強化は対象を指定せず、速度強化の期間が範囲の場合だけ範囲内の整数を渡します（攻撃力の強化は乱数を使いません）
#     4: 行動者が暗闇の攻撃には命中の判定値を添えます。命中の判定はSession側が行います
#   ]
#   引数: [
#     ticket: 行動予約（Dictionary）
#     entry: 特技の項目（Dictionary）
#     target_id: 回復する個体のid。味方なら選んだ味方、敵なら行動する敵自身のid（String）
#     state: 行動前のsnapshot（Dictionary）
#   ]
#   戻り値: [result: Sessionの結果（Dictionary）]
# }
func _resolve_skill(ticket: Dictionary, entry: Dictionary, target_id: String, state: Dictionary) -> Dictionary:
	var request := {"ticket": ticket, "skill_id": entry["id"]}
	var side: String = ticket["actor"]["side"]
	if entry["target"] == "enemy":
		request["target"] = _first_opponent(state, side)
	elif entry["target"] == "ally":
		request["target"] = {"side": side, "id": target_id}
	# 暗闇の攻撃だけ、会心や揺らぎより先に命中の判定値を引きます。ブレスは生存する相手ごとに引きます。
	if _session.accuracy_multiplier(ticket["actor"]) < 1.0:
		if entry["route"] == "breath":
			var foe_side := "enemies" if side == "allies" else "allies"
			var rolls: Array = []
			for foe: Dictionary in state["teams"][foe_side]:
				if foe["alive"]:
					rolls.append(_chance_roll())
			request["accuracy_rolls"] = rolls
		elif entry["route"] in ["physical", "status_physical", "magic", "status_magic", "self_damage_magic", "drain_mp"]:
			request["accuracy_roll"] = _chance_roll()
	match entry["route"]:
		"physical", "status_physical":
			request["critical_roll"] = float(_roll.call())
			request["variance"] = _variance()
			if entry["route"] == "physical":
				return _session.resolve_physical_skill(request)
			request["status_roll"] = _chance_roll()
			return _session.resolve_status_physical_skill(request)
		"status":
			request["status_roll"] = _chance_roll()
			return _session.resolve_status_skill(request)
		"magic":
			request["variance"] = _variance()
			return _session.resolve_magic_skill(request)
		"status_magic":
			request["variance"] = _variance()
			request["status_roll"] = _chance_roll()
			return _session.resolve_status_magic_skill(request)
		"breath":
			request["variance"] = _variance()
			return _session.resolve_breath_skill(request)
		"self_damage_magic":
			request["variance"] = _variance()
			return _session.resolve_self_damage_magic_skill(request)
		"drain_mp":
			request["variance"] = _variance()
			return _session.resolve_drain_mp_skill(request)
		"mp_damage":
			return _session.resolve_mp_damage_skill(request)
		"heal":
			return _session.resolve_heal_skill(request)
		"cure_heal":
			request["roll"] = _chance_roll()
			return _session.resolve_cure_heal_skill(request)
		"attack_boost":
			return _session.resolve_attack_boost_skill(request)
		"hide_in_shell":
			return _session.resolve_hide_in_shell_skill(request)
		"draw_attacks":
			return _session.resolve_draw_attacks_skill(request)
		"speed":
			var duration: Dictionary = entry["duration"]
			if duration["mode"] == "range":
				var width := int(duration["maximum"]) - int(duration["minimum"]) + 1
				request["duration_roll"] = int(duration["minimum"]) + clampi(int(float(_roll.call()) * width), 0, width - 1)
			return _session.resolve_speed_skill(request)
	return {"ok": false, "reason": "unsupported_action"}


# {
#   責務: [_variance: ダメージの揺らぎを戦闘の乱数から作ります]
#   処理: [1: 乱数を一回呼び、揺らぎの範囲へ変換します]
#   引数: []
#   戻り値: [result: 揺らぎの倍率（float）]
# }
func _variance() -> float:
	return lerpf(Numbers.VARIANCE_MIN, Numbers.VARIANCE_MAX, float(_roll.call()))


# {
#   責務: [_chance_roll: 状態の付与や治療の判定値を戦闘の乱数から作ります]
#   処理: [1: 乱数を一回呼び、0以上1未満に収めます]
#   引数: []
#   戻り値: [result: 判定値（float）]
# }
func _chance_roll() -> float:
	return clampf(float(_roll.call()), 0.0, ROLL_LIMIT)


# {
#   責務: [_outcome: 実行した特技の結果を日本語の文にします]
#   処理: [
#     1: 攻撃は与えたダメージ、吸収、反動、吸ったMP、状態の付与を示し、状態だけの特技は付いたか効かなかったかを示します
#     2: 回復は回復量と治療した状態を示し、強化は素早さや次の攻撃の変化を示します
#     3: 効果が無い場合は、無いことが分かる文にします
#   ]
#   引数: [
#     entry: 特技の項目（Dictionary）
#     result: 実行に成功したSessionの結果（Dictionary）
#     before: 行動前のsnapshot（Dictionary）
#     speeds: 行動前の速度の状態（Dictionary）
#   ]
#   戻り値: [result: 結果の文（String）]
# }
func _outcome(entry: Dictionary, result: Dictionary, before: Dictionary, speeds: Dictionary) -> String:
	if entry["route"] == "breath":
		var parts: Array = []
		for item: Dictionary in result.get("targets", []):
			# 外れた対象は別の行で伝えるため、効果の文に含めません。
			if item.get("missed", false):
				continue
			var hit_target: Dictionary = item["target"]
			var hit_name := _name_of(_member(before, hit_target["side"], hit_target["id"]))
			var hit_numbers: Dictionary = item["numbers"]
			if hit_numbers.get("resistance_kind", "") == "absorb":
				parts.append("%sは吸収し、HPが%d回復した。" % [hit_name, int(hit_numbers["healed"])])
			else:
				parts.append(_damage_text(hit_name, int(hit_numbers["dealt"])))
		return "".join(parts)
	if entry["route"] == "hide_in_shell":
		return "このターン、ダメージを受けない。"
	if entry["route"] == "status" and entry["target"] == "all":
		var status_parts: Array = []
		for item: Dictionary in result.get("targets", []):
			var st_target: Dictionary = item["target"]
			var st_name := _name_of(_member(before, st_target["side"], st_target["id"]))
			var st_result: Dictionary = item["applied_status"]
			if st_result.get("applied", false):
				status_parts.append("%sは%sになった。" % [st_name, st_result["applied_name"]])
			else:
				status_parts.append("%sには効かなかった。" % st_name)
		return "".join(status_parts)
	var target: Dictionary = result["target"]
	var target_name := _name_of(_member(before, target["side"], target["id"]))
	if entry["route"] == "speed":
		var previous: float = speeds["teams"][target["side"]][target["id"]]["speed_multiplier"]
		if float(result["speed"]["speed_multiplier"]) <= previous:
			return "%sの素早さはこれ以上上がらなかった。" % target_name
		return "%sの素早さが上がった。" % target_name
	if entry["route"] == "attack_boost":
		if float(result["multiplier"]) <= float(result["previous_multiplier"]):
			return "これ以上強くならなかった。"
		return "%sの次の攻撃が強くなった。" % target_name
	if entry["route"] == "draw_attacks":
		return "壁になって攻撃を引きつけた。"
	if entry["target"] == "ally":
		var healed := int(result["healed"])
		var text := "%sのHPが%d回復した。" % [target_name, healed]
		if healed <= 0:
			text = "%sのHPは満タンで、回復しなかった。" % target_name
		if entry["route"] == "cure_heal":
			var cure: Dictionary = result["cure"]
			text += "%sが治った。" % cure["cured_name"] if cure["cured"] else "状態は治らなかった。"
		return text
	if entry["route"] == "mp_damage":
		var mp_loss := int(result["mp_loss"])
		if mp_loss > 0:
			return "%sのMPを%d減らした。" % [target_name, mp_loss]
		return "%sには効かなかった。" % target_name
	if entry["route"] == "status":
		var status: Dictionary = result["applied_status"]
		if status.get("applied", false):
			return "%sは%sになった。" % [target_name, status["applied_name"]]
		return "%sには効かなかった。" % target_name
	if entry["route"] == "status_physical":
		var applied: Dictionary = result["applied_status"]
		var dealt := _damage_text(target_name, int(result["dealt"]))
		if applied.get("applied", false):
			return "%s%sは%sになった。" % [dealt, target_name, applied["applied_name"]]
		return dealt + "状態は変わらなかった。"
	if entry["route"] == "status_magic":
		var magic_numbers: Dictionary = result["numbers"]["magic"]
		if magic_numbers.get("resistance_kind", "") == "absorb":
			return "%sは吸収し、HPが%d回復した。" % [target_name, int(magic_numbers["healed"])]
		var magic_dealt := _damage_text(target_name, int(result["dealt"]))
		var magic_applied: Dictionary = result["applied_status"]
		if magic_applied.get("applied", false):
			return "%s%sは%sになった。" % [magic_dealt, target_name, magic_applied["applied_name"]]
		return magic_dealt + "状態は変わらなかった。"
	var numbers: Dictionary = result["numbers"]
	if numbers.get("resistance_kind", "") == "absorb":
		var absorbed := "%sは吸収し、HPが%d回復した。" % [target_name, int(numbers["healed"])]
		if entry["route"] == "self_damage_magic":
			absorbed += "反動で%dのダメージ。" % int(numbers["self_dealt"])
		return absorbed + ("MPは吸えなかった。" if entry["route"] == "drain_mp" else "")
	var line := _damage_text(target_name, int(numbers["dealt"]))
	if entry["route"] == "self_damage_magic":
		line += "反動で%dのダメージ。" % int(numbers["self_dealt"])
	if entry["route"] == "drain_mp":
		var drained := int(result["drained_mp"])
		line += "MPを%d吸った。" % drained if drained > 0 else "MPは吸えなかった。"
	return line


# {
#   責務: [_damage_text: 与えたダメージの文を作ります]
#   処理: [1: 0以下なら効かなかった文、それ以外はダメージ量の文を返します]
#   引数: [
#     target_name: 対象の表示名（String）
#     dealt: 実際に減らしたHP（int）
#   ]
#   戻り値: [result: ダメージの文（String）]
# }
func _damage_text(target_name: String, dealt: int) -> String:
	if dealt <= 0:
		return "%sには効かなかった。" % target_name
	return "%sに%dのダメージ。" % [target_name, dealt]


# {
#   責務: [_standing_ally_ids: 単体回復の対象にできる、生存している味方の個体idを返します]
#   処理: [1: snapshotの味方から、戦闘に残っている個体のidを並び順に集めます]
#   引数: []
#   戻り値: [result: 個体idの並び（Array）]
# }
func _standing_ally_ids() -> Array:
	var ids: Array = []
	for member: Dictionary in _session.snapshot()["teams"]["allies"]:
		if _standing(member):
			ids.append(str(member["identity"]["id"]))
	return ids


# {
#   責務: [_apply_command: 味方の行動を解決し、成功なら進行し、拒否なら入力を待ち直します。]
#   処理: [
#     1: 一覧の最中ならその処理へ回します。コマンドは番号ではなく並びの名前を引き、とくぎとどうぐは一覧を開き、スカウトと逃走は専用の処理へ分けます
#     2: それ以外は選ばれたスキルを解決します
#     3: 拒否の理由をログに残し、予約が未使用なら同じ手番の入力を待ちます
#   ]
#   引数: [index: コマンドの並びの番号]
#   戻り値: [result: なし（void）]
# }
func _apply_command(index: int) -> void:
	if _menu != "":
		_apply_menu(index)
		return
	var name: String = str(_commands()[index])
	if name == ITEM_COMMAND or name == SKILL_COMMAND:
		# 道具と特技は一覧から選ばせます。使う処理は一覧の選択後に呼びます。
		if name == ITEM_COMMAND:
			# 道具の一覧は開いた時に1回だけ所持品を読み、表示と選択の並びをずらさないようにします。
			var loaded := _load_usable_items()
			_menu_items = loaded["items"]
			# 同じ手番の入力に戻すため、入力待ちを保ったままコマンドを出し直します。
			if not loaded["ok"]:
				# 持ち物が読めない時は、道具がないことにせず読込失敗として知らせます。
				log_lines.append("持ち物を読み込めませんでした。")
				_waiting = true
				_show(_commands())
				return
			if _menu_items.is_empty():
				log_lines.append("使える道具がありません。")
				_waiting = true
				_show(_commands())
				return
		_menu = "item" if name == ITEM_COMMAND else "skill"
		_waiting = true
		_show(_entries())
		return
	if name == SCOUT_COMMAND:
		_try_scout()
		return
	if name == ESCAPE_COMMAND:
		_try_escape()
		return
	var result := _resolve(_ticket, COMMAND_SKILLS[COMMANDS.find(name)])
	if result["ok"]:
		_advance()
		return
	_wait_again("こうどうできません（%s）" % _reason_of(result), _reason_of(result))


# {
#   責務: [set_recruits: 誘える敵を判断する種族の設定を受け取ります。開始前に呼びます]
#   処理: [1: 設定を保持します]
#   引数: [recruits: 種族idからrecruit設定（scoutable・boss）への辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func set_recruits(recruits: Dictionary) -> void:
	_recruits = recruits


# {
#   責務: [_try_scout: 予約の検査後に乱数を一回だけ使い、スカウトの成否に応じて戦闘を止めるか手番を進めます]
#   処理: [
#     1: 何も消費せずに予約と対象を検査し、拒否なら入力を待ち直します
#     2: 乱数を一回呼び、スカウトを解決します。拒否なら入力を待ち直します
#     3: 成功ならログを残して画面を更新し、勝敗なしの成功を通知します（報酬と決着の経路は通しません）
#     4: 失敗ならログを残して次の行動者へ進めます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _try_scout() -> void:
	var checked: Dictionary = _session.inspect_scout({"ticket": _ticket}, _recruits)
	if not checked["ok"]:
		_wait_again("こうどうできません（%s）" % _reason_of(checked), _reason_of(checked))
		return
	var result: Dictionary = _session.resolve_scout({"ticket": _ticket, "roll": float(_roll.call())}, _recruits)
	if not result["ok"] or not result["executed"]:
		var reason := _reason_of(result)
		_wait_again("こうどうできません（%s）" % reason, reason)
		return
	var target_name := _name_of(_member(_session.snapshot(), "enemies", result["target_id"]))
	if result["scouted"]:
		log_lines.append("%sのスカウトに成功した。" % target_name)
		_waiting = false
		_show([])
		battle_scouted.emit()
		return
	log_lines.append("%sは仲間にならなかった。" % target_name)
	_advance()


# {
#   責務: [_try_escape: 予約の検査後に乱数を一回だけ使い、逃走の成否に応じて戦闘を止めるか手番を進めます]
#   処理: [
#     1: 何も消費せずに予約と行動者を検査し、拒否なら入力を待ち直します
#     2: 乱数を一回呼び、逃走を解決します。拒否なら入力を待ち直します
#     3: 成功なら「逃げ切った。」を残して画面を更新し、勝敗なしの逃走を通知します（_advanceと_concludeは呼びません）
#     4: 失敗なら「逃げられなかった。」を残して次の行動者へ進めます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _try_escape() -> void:
	var checked: Dictionary = _session.inspect_escape({"ticket": _ticket})
	if not checked["ok"]:
		_wait_again("こうどうできません（%s）" % _reason_of(checked), _reason_of(checked))
		return
	var result: Dictionary = _session.resolve_escape({"ticket": _ticket, "roll": float(_roll.call())})
	if not result["ok"] or not result["executed"]:
		var reason := _reason_of(result)
		_wait_again("こうどうできません（%s）" % reason, reason)
		return
	if result["escaped"]:
		log_lines.append("逃げ切った。")
		_waiting = false
		_show([])
		battle_escaped.emit()
		return
	log_lines.append("逃げられなかった。")
	_advance()


# {
#   責務: [_use_item: 予約の検査、まとめたみかんの消費、まとめたみかんの割合による生存味方全員の回復の順で道具を使います]
#   処理: [
#     1: 何も消費せずに予約と行動者を検査します
#     2: まとめたみかん（BUNDLE_ID）を一個消費して保存します。持っていなければ回復せずに入力を待ちます
#     3: まとめたみかんの回復割合で回復して手番を進めます。消費後の失敗はまとめたみかんを戻さずログに残します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _use_item() -> void:
	var request := {"ticket": _ticket}
	var checked: Dictionary = _session.inspect_party_item(request)
	if not checked["ok"]:
		_wait_again("こうどうできません（%s）" % _reason_of(checked), _reason_of(checked))
		return
	# 全体回復の道具はまとめたみかんなので、持ち物のみかん（orange）は消費も回復もしません。
	var consumed: Dictionary = _inventory.consume(BUNDLE_ID)
	if not consumed["ok"]:
		var line := "まとめたみかんを持っていない。"
		if consumed["error"] != "insufficient":
			line = "まとめたみかんを使えません（%s）" % str(consumed.get("message", consumed["error"]))
		_wait_again(line, str(consumed["error"]))
		return
	var used: Dictionary = _session.resolve_party_item(request, _bundle_heal_rate())
	if not used["ok"] or not used["executed"]:
		var reason := _reason_of(used)
		var lost := "まとめたみかんは減りましたが、回復できませんでした（%s）" % reason
		if not used["ok"]:
			_wait_again(lost, reason)
			return
		log_lines.append(lost)
	else:
		log_lines.append(BUNDLE_USED_LINE)
	_advance()


# {
#   責務: [set_fruit_catalog: 果物の使用に使う検証済みカタログのitems辞書を設定します]
#   処理: [1: 辞書を複製して保持します]
#   引数: [items: FruitCatalog.validateが返したitems辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func set_fruit_catalog(items: Dictionary) -> void:
	_fruit_items = items.duplicate(true)


# {
#   責務: [set_item_names: 戦利品の文に使う道具・装備の表示名を設定します]
#   処理: [1: 辞書を複製して保持します]
#   引数: [names: 道具IDから表示名への辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func set_item_names(names: Dictionary) -> void:
	_item_names = names.duplicate()


# {
#   責務: [_bundle_heal_rate: まとめたみかんの回復割合を、設定済みのカタログから決めます]
#   処理: [
#     1: カタログにまとめたみかんの定義があれば、そのheal_rateを返します
#     2: カタログが未設定、または定義がなければ、従来のみかんと同じ既定の割合を返します
#   ]
#   引数: []
#   戻り値: [result: 最大HPに掛ける回復割合（float）]
# }
func _bundle_heal_rate() -> float:
	# 本番の戦闘はカタログを設定しないため、未設定でも従来どおり0.2で全体回復させます。
	if not _fruit_items.has(BUNDLE_ID):
		return PartyItem.HEAL_RATE
	return float(_fruit_items[BUNDLE_ID]["heal_rate"])


# {
#   責務: [use_fruit: 予約・行動者・対象の検査、所持品の消費、回復の順で、果物を味方1体へ一個使います]
#   処理: [
#     1: 入力待ちでなければ何もせず拒否します
#     2: 何も消費せずに所持品・果物・予約と行動者・生存する味方の対象を検査します。拒否なら入力を待ち直します
#     3: 果物を一個消費して保存します。失敗した場合は回復せずに入力を待ちます
#     4: 回復と状態の治療をして手番を進めます。治した状態は、対象の名前とともに一つずつログに残します。消費後の失敗は果物を戻さずログに残します
#   ]
#   引数: [
#     item_id: 使う果物のID（String）
#     target_id: 回復する味方の個体id（String）
#   ]
#   戻り値: [result: okと、拒否した場合はreasonを持つ辞書（Dictionary）。消費後に回復できなかった場合はok=trueでexecuted=false]
# }
func use_fruit(item_id: String, target_id: String) -> Dictionary:
	# 入力待ちでない間の二重実行を防ぐため、何も変えずに拒否します。
	if not _waiting:
		return {"ok": false, "reason": "not_waiting"}
	_waiting = false
	# 所持品を減らす前に、使用が受理されるかをすべて検査します。拒否時は同じ手番の入力を待ち直します。
	var checked := _inspect_fruit(item_id, target_id)
	if not checked["ok"]:
		var refused := str(checked["reason"])
		if refused == "no_effect":
			_wait_again("%sは使えません。%s" % [str(_fruit_items[item_id].get("name", item_id)), _full_line(item_id)], refused)
		else:
			_wait_again("こうどうできません（%s）" % refused, refused)
		return checked
	var fruit_name := str(_fruit_items[item_id].get("name", item_id))
	# 検査を通った後に果物を一個消費して保存します。所持不足や保存失敗では回復せずに入力を待ち直します。
	var consumed: Dictionary = _inventory.consume(item_id)
	if not consumed["ok"]:
		var line := "%sを持っていない。" % fruit_name
		if consumed["error"] != "insufficient":
			line = "%sを使えません（%s）" % [fruit_name, str(consumed.get("message", consumed["error"]))]
		_wait_again(line, str(consumed["error"]))
		return {"ok": false, "reason": str(consumed["error"])}
	# 消費の保存後に、Sessionの入口へ好みを反映した単体回復を依頼します。
	var used: Dictionary = _session.resolve_fruit(
		{"ticket": _ticket, "item_id": item_id, "target_id": target_id}, _fruit_items
	)
	# 消費後に回復できなかった場合は、保存済みの消費を戻さず、理由を利用者へ見せます。
	if not used["ok"] or not used["executed"]:
		var reason := _reason_of(used)
		var lost := "%sは減りましたが、回復できませんでした（%s）" % [fruit_name, reason]
		# 予約が使われていない拒否は同じ手番の入力待ちに戻し、予約が消えた場合は手番を進めます。
		if not used["ok"]:
			_wait_again(lost, reason)
			return {"ok": false, "reason": reason}
		log_lines.append(lost)
		_advance()
		return {"ok": true, "executed": false}
	# 実際に回復した量を、対象の名前とともにログへ残して手番を進めます。
	var result_row: Dictionary = used["healed"][0]
	var target_name := _name_of(_member(_session.snapshot(), "allies", target_id))
	var gained := ""
	if int(result_row["healed"]) > 0:
		gained += "HPが%d回復した。" % int(result_row["healed"])
	if int(result_row.get("restored", 0)) > 0:
		gained += "MPが%d回復した。" % int(result_row["restored"])
	log_lines.append("%sを%sに使った。%s" % [fruit_name, target_name, gained])
	for status_name: Variant in result_row.get("cured", []):
		# 状態に表示名が無ければ、IDを日本語名にして書きます。
		log_lines.append("%sの%sが治った。" % [target_name, str(FruitCatalog.STATUS_NAMES.get(str(status_name), str(status_name)))])
	_advance()
	return {"ok": true, "executed": true}


# {
#   責務: [_inspect_fruit: 所持品を消費する前に、果物の使用が受理されるかを検査します]
#   処理: [
#     1: 所持品の有無を確認します
#     2: 果物カタログの有無と、予約と行動者を検査します
#     3: 対象が味方に存在し、戦闘不能でないことを確認します
#   ]
#   引数: [
#     item_id: 果物のID（String）
#     target_id: 回復する味方の個体id（String）
#   ]
#   戻り値: [result: ok=trueか、ok=falseとreasonを持つ辞書（Dictionary）]
# }
func _inspect_fruit(item_id: String, target_id: String) -> Dictionary:
	if _inventory == null:
		return {"ok": false, "reason": "no_inventory"}
	if not _fruit_items.has(item_id):
		return {"ok": false, "reason": "unknown_fruit"}
	var checked: Dictionary = _session.inspect_party_item({"ticket": _ticket})
	if not checked["ok"]:
		return {"ok": false, "reason": _reason_of(checked)}
	var target := _member(_session.snapshot(), "allies", target_id)
	if target.is_empty():
		return {"ok": false, "reason": "invalid_target"}
	# 回復は生死を見ないため、戦闘不能の対象は消費の前に拒否します。
	if not bool(target.get("alive", false)):
		return {"ok": false, "reason": "target_dead"}
	# HPもMPも増えない対象は、所持品を減らす前に拒否します。
	if not _has_effect(target, item_id):
		return {"ok": false, "reason": "no_effect"}
	return {"ok": true}


# {
#   責務: [_full_line: 道具が回復する側だけを書いた、使えない理由の文を返します]
#   処理: [
#     1: 道具にHPの回復割合があり、MPの回復割合もあれば「HPもMPも満タンです。」を返します
#     2: HPの回復だけならHPの、MPの回復だけならMPの満タン文を返します
#     3: HPもMPも回復しない道具（状態を治すだけ）は「治す状態がありません。」を返します
#   ]
#   引数: [item_id: 道具のID（String）]
#   戻り値: [result: 満タンの理由の文（String）]
# }
func _full_line(item_id: String) -> String:
	var heals_hp := float(_fruit_items[item_id].get("heal_rate", 0.0)) > 0.0
	var heals_mp := FruitCatalog.mp_rate_for(_fruit_items, item_id) > 0.0
	if heals_hp and heals_mp:
		return "HPもMPも満タンです。"
	if heals_mp:
		return "MPが満タンです。"
	if heals_hp:
		return "HPが満タンです。"
	return "治す状態がありません。"


# {
#   責務: [_has_effect: 道具を使うと、対象のHP・MPが増えるか、治せる状態があるかを返します]
#   処理: [
#     1: HPは、対象の種族での回復割合が正で現在HPが最大HPより少ない時に増えるとします
#     2: MPは、道具のMP割合が正で現在MPが最大MPより少ない時に増えるとします
#     3: 対象の状態一覧に、道具が治せる状態が解除可能な形で残っていれば効果ありとします
#   ]
#   引数: [
#     target: snapshotの味方1体（Dictionary）
#     item_id: 道具のID（String）
#   ]
#   戻り値: [result: HPかMPが増えるか、治せる状態があるなら真（bool）]
# }
func _has_effect(target: Dictionary, item_id: String) -> bool:
	var species_id := str(target["identity"]["species_id"])
	var hp_rate: Dictionary = FruitCatalog.heal_rate_for(_fruit_items, item_id, species_id)
	var hp_gain: bool = hp_rate["ok"] and float(hp_rate["rate"]) > 0.0 and int(target["hp"]) < int(target["stats"]["hp"])
	var mp_gain: bool = (
		FruitCatalog.mp_rate_for(_fruit_items, item_id) > 0.0 and int(target["mp"]) < int(target["stats"]["mp"])
	)
	if hp_gain or mp_gain:
		return true
	var status: Dictionary = _session.status({"side": "allies", "id": target["identity"]["id"]})
	if not status.get("ok", false):
		return false
	var effects: Array = status["snapshot"]["status_effects"]
	return not FruitCatalog.cure_targets(_fruit_items, item_id, effects).is_empty()


# {
#   責務: [_wait_again: 行動できなかった理由をログに残し、予約が未使用なら同じ手番の入力を待ちます]
#   処理: [1: ログを足し、予約が提示中でなければ戦闘を中断し、提示中なら画面を更新します]
#   引数: [
#     line: 利用者へ見せるログの一行
#     reason: 中断する場合に通知する理由
#   ]
#   戻り値: [result: なし（void）]
# }
func _wait_again(line: String, reason: String) -> void:
	log_lines.append(line)
	var pending: Variant = _session.snapshot()["pending"]
	if pending == null or pending["stage"] != "offered":
		_halt(reason)
		return
	# 拒否の後は、一覧ではなく元のコマンドへ戻します。
	_menu = ""
	_waiting = true
	_show(_commands())


# {
#   責務: [_resolve: 一回の行動をSessionの入口へ渡し、実行した場合はログへ一行足します。]
#   処理: [
#     1: こうげきは対象と乱数を、ぼうぎょは予約とスキルidだけを渡します
#     2: それ以外は敵の覚えた特技として、_resolve_listed_skillへ渡します
#     3: 実行された行動の内容を日本語の一行にします
#   ]
#   引数: [
#     ticket: 現在の行動予約
#     skill: スキルid
#   ]
#   戻り値: [result: Sessionの結果。未対応のスキルはunsupported_actionの拒否]
# }
func _resolve(ticket: Dictionary, skill: String) -> Dictionary:
	var before: Dictionary = _session.snapshot()
	var actor: Dictionary = ticket["actor"]
	var actor_name := _name_of(_member(before, actor["side"], actor["id"]))
	if skill == "defend":
		var defended: Dictionary = _session.resolve_basic_defend({"ticket": ticket, "skill_id": skill})
		if defended["ok"] and defended["executed"]:
			log_lines.append("%sはぼうぎょした。" % actor_name)
		return defended
	if skill != "attack":
		return _resolve_listed_skill(ticket, skill, before)
	var target := _first_opponent(before, actor["side"])
	var request := {"ticket": ticket, "target": target, "skill_id": skill}
	# 暗闇の時だけ、会心より先に命中の判定値を引きます。
	if _session.accuracy_multiplier(actor) < 1.0:
		request["accuracy_roll"] = _chance_roll()
	request["critical_roll"] = float(_roll.call())
	request["variance"] = lerpf(Numbers.VARIANCE_MIN, Numbers.VARIANCE_MAX, float(_roll.call()))
	var attacked: Dictionary = _session.resolve_normal_attack(request)
	if attacked["ok"] and attacked["executed"] and attacked.get("missed", false):
		log_lines.append("%sのこうげきは外れた。" % actor_name)
	elif attacked["ok"] and attacked["executed"]:
		var hurt := _member(before, target["side"], target["id"])
		var dealt := int(attacked["numbers"]["dealt"])
		log_lines.append("%sのこうげき。%sに%dのダメージ。" % [actor_name, _name_of(hurt), dealt])
		_append_battle_dialogue(hurt, _take_hit_event(hurt, dealt, skill, "physical"))
	return attacked


# {
#   責務: [_resolve_listed_skill: 行動者が覚えていて戦闘で実行できる特技を、一回実行しログへ一行足します]
#   処理: [
#     1: 行動者の実行できる特技の一覧から、idが一致する項目を探します。無ければ未対応として拒否します
#     2: 行動前の速度を読み、対象を行動者自身（回復・強化）または相手の先頭（攻撃）にして_resolve_skillへ渡します
#     3: 実行できたら、結果の文をログへ足します。実行されなかった時は行動できなかった旨を足します
#   ]
#   引数: [
#     ticket: 現在の行動予約（Dictionary）
#     skill_id: 特技のid（String）
#     state: 行動前のsnapshot（Dictionary）
#   ]
#   戻り値: [result: Sessionの結果（Dictionary）。一覧に無い特技はunsupported_actionの拒否]
# }
func _resolve_listed_skill(ticket: Dictionary, skill_id: String, state: Dictionary) -> Dictionary:
	var actor: Dictionary = ticket["actor"]
	var entry := {}
	for listed: Dictionary in _session.battle_skills(actor):
		if listed["id"] == skill_id:
			entry = listed
	if entry.is_empty():
		return {"ok": false, "reason": "unsupported_action"}
	var speeds: Dictionary = _session.speeds()
	var result := _resolve_skill(ticket, entry, str(actor["id"]), state)
	if not result["ok"]:
		return result
	var actor_name := _name_of(_member(state, actor["side"], actor["id"]))
	if not result["executed"]:
		log_lines.append("%sは行動できなかった。" % actor_name)
	elif result.get("missed", false):
		_append_missed_lines(actor_name, entry, result)
	else:
		log_lines.append("%sの%s。%s" % [actor_name, entry["name"], _outcome(entry, result, state, speeds)])
		_append_skill_dialogues(entry, result, state)
		_append_missed_lines(actor_name, entry, result)
	return result


# {
#   責務: [_listed_route: 敵の行動が、その敵の覚えた特技の一覧にある場合の振り分け先を読み取ります]
#   処理: [1: 行動者の実行できる特技の一覧を見て、idが一致する項目の振り分け先を返します]
#   引数: [
#     ticket: 現在の行動予約（Dictionary）
#     skill_id: 行動のid（String）
#   ]
#   戻り値: [result: 振り分け先の区分。覚えた特技でなければ空文字（String）]
# }
func _listed_route(ticket: Dictionary, skill_id: String) -> String:
	for listed: Dictionary in _session.battle_skills(ticket["actor"]):
		if listed["id"] == skill_id:
			return str(listed["route"])
	return ""


# {
#   責務: [_offer_open: 行動の予約が提示中のまま残っているかを、読み取りだけで判定します]
#   処理: [1: 予約の段階がofferedなら真を返します。予約が無い時は偽を返します]
#   引数: []
#   戻り値: [result: 提示中の予約が残っていれば真（bool）]
# }
func _offer_open() -> bool:
	var pending: Variant = _session.snapshot()["pending"]
	return pending != null and pending["stage"] == "offered"


# {
#   責務: [_reason_of: 拒否結果から、理由の識別子を取り出します。]
#   処理: [1: reasonを返し、数値計算の拒否のようにreasonがない場合はerrorを返します。]
#   引数: [result: okが偽のSessionの結果]
#   戻り値: [result: 理由の識別子]
# }
func _reason_of(result: Dictionary) -> String:
	return str(result.get("reason", result.get("error", "unknown")))


# {
#   責務: [_first_opponent: こうげきの対象として、相手陣営で最初に生存している個体を選びます。]
#   処理: [1: snapshotの並び順で、生存して逃げていない相手のkeyを返します。]
#   引数: [
#     state: 戦闘Sessionのsnapshot
#     side: 行動する側の陣営
#   ]
#   戻り値: [result: sideとidを持つkey。相手がいない場合はidが空文字]
# }
func _first_opponent(state: Dictionary, side: String) -> Dictionary:
	var other := "enemies" if side == "allies" else "allies"
	if _session != null:
		var wall: Dictionary = _session.draw_attacks_target(other)
		if not wall.is_empty():
			return wall
	for member: Dictionary in state["teams"][other]:
		if _standing(member):
			return {"side": other, "id": member["identity"]["id"]}
	return {"side": other, "id": ""}


# {
#   責務: [_shuffled_participants: 次のラウンドへ渡す、生存している参加者の並びを乱数で作ります。]
#   処理: [1: 生存している参加者の一覧を、受け取った乱数でFisher-Yatesの順に入れ替えます。]
#   引数: []
#   戻り値: [result: sideとidを持つkeyの並び。参加者を取得できない場合は空]
# }
func _shuffled_participants() -> Array:
	var teams: Dictionary = _session.snapshot()["teams"]
	var listed: Dictionary = Order.participants(teams["allies"], teams["enemies"])
	if not listed["ok"]:
		return []
	var members: Array = listed["members"].duplicate(true)
	for index in range(members.size() - 1, 0, -1):
		var other := clampi(int(float(_roll.call()) * (index + 1)), 0, index)
		var held: Variant = members[index]
		members[index] = members[other]
		members[other] = held
	return members


# {
#   責務: [_conclude: Sessionが止まった戦闘の勝者を判定し、結果を表示して決着を通知します。戻る操作は表示のみで、画面は閉じません。]
#   処理: [
#     1: 両陣営とも生存している停止だけ勝者を決めず、それ以外は敵側に生存者がいなければ味方を勝者にします
#     2: 味方の勝利なら、固定の報酬とドロップを所持品へ1回だけ入れます（敗北では入れません）
#     3: 結果の一行を足し、戻るボタンだけを残した画面を表示し、決着を通知します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _conclude() -> void:
	var teams: Dictionary = _session.snapshot()["teams"]
	var allies_stand: bool = teams["allies"].any(_standing)
	var enemies_stand: bool = teams["enemies"].any(_standing)
	if allies_stand and enemies_stand:
		_halt("battle_stopped_without_winner")
		return
	# Pythonの判定順に合わせ、敵側に生存者がいなければ味方の勝利とします（同時全滅も味方の勝利）。
	var winner := "allies" if not enemies_stand else "enemies"
	log_lines.append("勝利しました。" if winner == "allies" else "敗北しました。")
	_winner = winner
	if winner == "allies":
		_grant_rewards()
	# 結果の行を読めるよう、戦闘画面は戻るボタンを残して表示したままにします。
	view.show_result(_session.snapshot(), _session.statuses(), log_lines)
	battle_finished.emit(winner)


# {
#   責務: [set_rewards: 勝利時のドロップ表・固定の報酬・抽選の乱数・所持金の表を差し替えます。開始前に呼びます。]
#   処理: [1: 受け取った表・報酬・乱数・金額を保持します（乱数が空なら戦闘の乱数を使います）]
#   引数: [
#     tables: 種族idからドロップ表（Array）への辞書（Dictionary）
#     fixed: item_idとamountを持つ固定の報酬の並び（Array）
#     roll: 0以上1以下の乱数を返す関数。種を固定した関数でテストできます（Callable）
#     gold: 種族idから所持金（int）への辞書。省略時は空の表で、所持金は入りません（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func set_rewards(tables: Dictionary, fixed: Array, roll: Callable = Callable(), gold: Dictionary = {}) -> void:
	_drop_tables = tables
	_fixed_rewards = fixed
	_drop_roll = roll
	_gold_table = gold


# {
#   責務: [_grant_rewards: 味方の勝利時に、固定の報酬・ドロップ・所持金を所持品へ1回だけ入れ、戦闘ログへ書きます。]
#   処理: [
#     1: 入れ終えている場合と、所持品が渡されていない場合は何もしません
#     2: 倒した敵の種族から入手する道具と所持金を計画します
#     3: gain_rewardsで1回の保存にまとめて入れ、成功したら道具と所持金の行をログへ足します。失敗したら1行だけ書きます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _grant_rewards() -> void:
	if _rewarded or _inventory == null:
		return
	_rewarded = true
	var species: Array = []
	for member: Dictionary in _session.snapshot()["teams"]["enemies"]:
		species.append(member["identity"]["species_id"])
	var roll: Callable = _drop_roll if _drop_roll.is_valid() else _roll
	var gains: Array = Rewards.plan(species, _drop_tables, _fixed_rewards, roll)
	var gold: int = Rewards.gold_total(species, _gold_table)
	var granted: Dictionary = _inventory.gain_rewards(gains, gold)
	if not granted["ok"]:
		log_lines.append("戦利品を受け取れませんでした。")
		return
	for gain: Dictionary in granted["gained"]:
		var fallback: String = str(_fruit_items.get(gain["item_id"], {}).get("name", gain["item_id"]))
		var label: String = str(_item_names.get(gain["item_id"], fallback))
		var amount := int(gain.get("amount", 1))
		if amount > 1:
			log_lines.append("%sを%d個手に入れた。" % [label, amount])
		else:
			log_lines.append("%sを手に入れた。" % label)
	if int(granted["gold_gained"]) > 0:
		log_lines.append("%dゴールドを手に入れた。" % int(granted["gold_gained"]))


# {
#   責務: [_on_return_selected: 決着後の戻るボタンの押下を一度だけ戻る要求として通知します。]
#   処理: [
#     1: 決着していない場合と、二回目以降の押下は無視します
#     2: 勝者を添えて return_requested を通知します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_return_selected() -> void:
	if _winner.is_empty() or _returned:
		return
	_returned = true
	return_requested.emit(_winner)


# {
#   責務: [_halt: 進行できない状態で操作を消し、理由を通知します。]
#   処理: [1: 入力待ちを解除して画面を更新し、停止を通知します。]
#   引数: [reason: 停止の理由]
#   戻り値: [result: なし]
# }
func _halt(reason: String) -> void:
	_waiting = false
	log_lines.append("戦闘を中断しました（%s）" % reason)
	_show([])
	battle_halted.emit(reason)


# {
#   責務: [_show: 現在のsnapshotと状態異常、コマンド、ログを表示部品へ渡します。]
#   処理: [1: Sessionから読み取った内容で画面を一度更新します。]
#   引数: [commands: 表示するコマンド名の並び]
#   戻り値: [result: なし]
# }
func _show(commands: Array) -> void:
	view.show_state(_session.snapshot(), _session.statuses(), commands, log_lines)


# {
#   責務: [_member: snapshotから指定の個体を探します。]
#   処理: [1: 指定陣営でidが一致する個体を返します。]
#   引数: [
#     state: 戦闘Sessionのsnapshot
#     side: allies または enemies
#     id: 個体id
#   ]
#   戻り値: [result: 個体の辞書。見つからない場合は空]
# }
func _member(state: Dictionary, side: String, id: String) -> Dictionary:
	for member: Dictionary in state["teams"][side]:
		if member["identity"]["id"] == id:
			return member
	return {}


# {
#   責務: [_name_of: ログに出す個体の表示名を返します。]
#   処理: [1: identityの名前を返し、個体がない場合は?にします。]
#   引数: [member: 個体の辞書]
#   戻り値: [result: 表示名]
# }
func _name_of(member: Dictionary) -> String:
	return str(member.get("identity", {}).get("name", "?"))


# {
#   責務: [_standing: 個体が戦闘に残っているかを判定します。]
#   処理: [1: 生存していて逃げていない場合に真を返します。]
#   引数: [member: 個体の辞書]
#   戻り値: [result: 残っている場合は真]
# }
func _standing(member: Dictionary) -> bool:
	return bool(member.get("alive", false)) and not bool(member.get("fled", false))
