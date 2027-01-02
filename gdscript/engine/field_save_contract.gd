# {
#   責務: [field_save_contract: Pure field save validation/serialization, preserving unrelated state keys.]
#   フィールド: []
# }
extends RefCounted
## Pure field save validation/serialization, preserving unrelated state keys.

const Rules = preload("res://engine/field_engine.gd")
const Migration = preload("res://engine/save_migration.gd")
const FarmingContract = preload("res://engine/farming_contract.gd")
# 戦闘後の味方の現在HP・MPを個体idごとに持つセーブ内のキー。無い場合は能力値の全快として読みます。
const RESOURCES_KEY := "party_resources"
# 花壇・畑の栽培状態を持つ任意キー。無い場合は空辞書として読み、既存セーブと後方互換を保ちます。
const FARMING_KEY := FarmingContract.PLOTS_KEY
# 入り直しても消えたままにする固定モブのキー（地図ID:モブID）を並べる任意キー。無い場合は空として読みます。
const DESPAWNED_KEY := "despawned_fixed_mobs"
const DEFAULT_STATE := {
	"schema_version": Migration.CURRENT,
	"map_id": "starting_town",
	"player": {"x": 18, "y": 14},
	"revive_point": {"map_id": "starting_town", "x": 18, "y": 11, "name": "はじまりの街の教会"},
	"current_party": [],
	"flags": {"story_complete": false, "ghost_entrance_open": false, Migration.STORY_MAIN_COMPLETE: false},
}


# {
#   責務: [validate_document: 文書を妥当性を検査する。版は版1から今の版（2）までを受け付け、今より新しい版は理由を変えて拒否します]
#   処理: [
#     1: 版の範囲を検査します（SaveMigration.check_versionに任せます）
#     2: 地図・座標・向きの形を検査します
#   ]
#   引数: [state: 状態（Dictionary）]
#   戻り値: [result: 文書を妥当性を検査するための結果（Dictionary）]
# }
static func validate_document(state: Dictionary) -> Dictionary:
	# 読める版の範囲（OLDEST〜CURRENT）は、保存の版の検査と同じ判定に任せます。新しい版は理由を変えて拒否します。
	var checked := Migration.check_version(state)
	if not checked["ok"]:
		return checked
	if not state.get("map_id") is String or str(state["map_id"]).is_empty() or not state.get("player") is Dictionary:
		return {"ok": false, "error": "invalid_position", "message": "マップ・座標データが不正です。"}
	var player: Dictionary = state["player"]
	if not _integer(player.get("x")) or not _integer(player.get("y")):
		return {"ok": false, "error": "invalid_position", "message": "座標は整数で指定してください。"}
	if player.get("direction", "front") not in Rules.DIRECTIONS:
		return {"ok": false, "error": "invalid_direction", "message": "向きのデータが不正です。"}
	return {"ok": true}


# {
#   責務: [_integer: フィールド・保存・契約のintegerを求める]
#   処理: [1: フィールド・保存・契約のintegerを求める]
#   引数: [value: 値（Variant）]
#   戻り値: [result: フィールド・保存・契約のintegerを求めるための結果（bool）]
# }
static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value))


# {
#   責務: [validate_location: セーブ座標が現在のマップと占有契約で復元可能か検証する]
#   処理: [
#     1: セーブ文書の形式を検証する
#     2: 移動量0で地形・イベント・明示された現在キャラの占有を照合する
#   ]
#   引数: [
#     state: セーブ状態
#     world: 対象マップの定義
#     blocks: ブロック定義
#     characters: 現在占有。初期NPC座標を現在占有とみなさない
#   ]
#   戻り値: [result: okまたはblocked_position等の理由付き拒否。読込では、blocked_positionの時だけ呼出し側（field_persistence）が近くのマスへ移します]
# }
static func validate_location(
	state: Dictionary,
	world: Dictionary,
	blocks: Dictionary,
	characters: Array = [],
) -> Dictionary:
	var document := validate_document(state)
	if not document["ok"]:
		return document
	var player: Dictionary = state["player"]
	# Source NPC spawn coordinates are not current occupancy. Loading reserves the
	# player first, then resets/relocates NPCs. Saving supplies live logical actors.
	var rules = Rules.new(world, blocks)
	var move: Dictionary = (
		rules
		. resolve_player_move(
			int(player["x"]),
			int(player["y"]),
			0,
			0,
			str(player.get("direction", "front")),
			characters,
			[],
		)
	)
	if move["kind"] != "moved":
		return {"ok": false, "error": "blocked_position", "message": "復元座標へ移動できません: " + move["reason"]}
	return {"ok": true}


# {
#   責務: [party_resources: セーブ状態から、検証に通る味方の現在HP・MPだけを個体idごとに取り出します]
#   処理: [
#     1: party_resourcesが辞書でなければ空を返します（旧セーブはここで全快扱いになります）
#     2: 値がhp・mpを持つ非負整数の辞書の項目だけを複製して返し、不正な項目は捨てます
#   ]
#   引数: [state: セーブ状態（Dictionary）]
#   戻り値: [result: 個体idから{hp, mp}への辞書（Dictionary）]
# }
static func party_resources(state: Dictionary) -> Dictionary:
	var stored: Variant = state.get(RESOURCES_KEY)
	var resources: Dictionary = {}
	if not stored is Dictionary:
		return resources
	for id: Variant in stored:
		var entry: Variant = stored[id]
		if not id is String or not entry is Dictionary:
			continue
		var hp: Variant = entry.get("hp")
		var mp: Variant = entry.get("mp")
		if _integer(hp) and _integer(mp) and float(hp) >= 0 and float(mp) >= 0:
			resources[id] = {"hp": int(hp), "mp": int(mp)}
	return resources


# {
#   責務: [battle_updates: 戦闘の終わりの味方の状態から、セーブへ反映する現在HP・MPの更新を作ります]
#   処理: [
#     1: 敗北では、教会復活が未移植のため、参加した味方の保存値を消して全快に戻す更新（null）にします
#     2: 勝利と逃走では、各味方の現在HPと現在MPをそのまま保存する更新にします（戦闘不能はHP0のまま持ち越します）
#   ]
#   引数: [
#     allies: 戦闘終了時の味方のsnapshot（identity・hp・mpを持つ辞書）の配列（Array）
#     winner: 勝者（allies/enemies）。逃走など勝敗なしは空文字（String）
#   ]
#   戻り値: [result: 個体idから{hp, mp}またはnull（保存値の削除）への辞書（Dictionary）]
# }
static func battle_updates(allies: Array, winner: String) -> Dictionary:
	var updates: Dictionary = {}
	for member: Dictionary in allies:
		var id: String = member["identity"]["id"]
		if winner == "enemies":
			updates[id] = null
		else:
			updates[id] = {"hp": maxi(0, int(member["hp"])), "mp": maxi(0, int(member["mp"]))}
	return updates


# {
#   責務: [heal_updates: 回復施設で、セーブ済みの全味方を全快へ戻す更新を作ります]
#   処理: [
#     1: セーブ状態の検証済み保存値（party_resources）の個体idを全て取り出します
#     2: 各個体を保存値の削除（null）にします。保存値の無い味方は元々全快なので含めません
#   ]
#   引数: [state: セーブ状態（Dictionary）]
#   戻り値: [result: 個体idからnull（保存値の削除）への辞書。保存値が無ければ空（Dictionary）]
# }
static func heal_updates(state: Dictionary) -> Dictionary:
	var updates: Dictionary = {}
	for id: String in party_resources(state):
		updates[id] = null
	return updates


# {
#   責務: [apply_resources: セーブ状態の現在HP・MPへ更新を反映した新しい状態を返し、他の項目は保持します]
#   処理: [
#     1: 元の状態を複製し、既存の検証済み保存値へ更新を重ねます
#     2: 更新値がnullの個体は保存値を削除します
#   ]
#   引数: [
#     base: 元のセーブ状態（Dictionary）
#     updates: 個体idから{hp, mp}またはnullへの辞書（Dictionary）
#   ]
#   戻り値: [result: party_resourcesを更新した、元と独立した状態（Dictionary）]
# }
static func apply_resources(base: Dictionary, updates: Dictionary) -> Dictionary:
	var state := base.duplicate(true)
	var resources := party_resources(state)
	for id: String in updates:
		if updates[id] == null:
			resources.erase(id)
		else:
			resources[id] = {"hp": int(updates[id]["hp"]), "mp": int(updates[id]["mp"])}
	state[RESOURCES_KEY] = resources
	return state


# {
#   責務: [farming_plots: セーブ状態から検証済みの栽培区画状態を取り出します。未設定時は空辞書を返します]
#   処理: [1: FarmingContract.plots_ofへ委譲し、旧セーブとの後方互換を保ちます]
#   引数: [state: セーブ状態（Dictionary）]
#   戻り値: [result: 区画IDごとの栽培状態辞書（Dictionary）]
# }
static func farming_plots(state: Dictionary) -> Dictionary:
	return FarmingContract.plots_of(state)


# {
#   責務: [apply_farming_plots: セーブ状態の栽培区画状態を更新した新しい状態を返し、他の項目は保持します]
#   処理: [1: FarmingContract.apply_plotsへ委譲し、元状態と独立した写しを返します]
#   引数: [
#     base: 元のセーブ状態（Dictionary）
#     plots: 保存する区画状態辞書（Dictionary）
#   ]
#   戻り値: [result: farming_plotsを更新した新しいセーブ状態（Dictionary）]
# }
static func apply_farming_plots(base: Dictionary, plots: Dictionary) -> Dictionary:
	return FarmingContract.apply_plots(base, plots)


# {
#   責務: [apply_despawned: 消滅した固定モブのキーを、既存のセーブ状態へ一度だけ加えた新しい状態を返します]
#   処理: [
#     1: 空でないキーだけを対象にし、すでに同じキーがあれば何も足しません
#     2: 状態の写しを作り、既存の一覧の順を保ったまま末尾へ足します
#   ]
#   引数: [
#     base: 今のセーブ状態（Dictionary）
#     key: 消滅した固定モブのキー（地図ID:モブID）（String）
#   ]
#   戻り値: [result: 消滅を反映した新しいセーブ状態（Dictionary）]
# }
static func apply_despawned(base: Dictionary, key: String) -> Dictionary:
	var state := base.duplicate(true)
	var existing: Variant = state.get(DESPAWNED_KEY, [])
	var listed: Array = existing.duplicate() if existing is Array else []
	if not key.is_empty() and not listed.has(key):
		listed.append(key)
	state[DESPAWNED_KEY] = listed
	return state


# {
#   責務: [capture: フィールド・保存・契約のcaptureを求める]
#   処理: [1: フィールド・保存・契約のcaptureを求める]
#   引数: [
#     base: base（Dictionary）
#     map_id: マップ・識別子（String）
#     x: X座標（int）
#     y: Y座標（int）
#     direction: direction（String）
#   ]
#   戻り値: [result: フィールド・保存・契約のcaptureを求めるための結果（Dictionary）]
# }
static func capture(base: Dictionary, map_id: String, x: int, y: int, direction: String) -> Dictionary:
	var state := base.duplicate(true)
	state["map_id"] = map_id
	var player: Dictionary = state.get("player", {}).duplicate(true)
	player.merge({"x": x, "y": y, "direction": direction}, true)
	state["player"] = player
	return state
