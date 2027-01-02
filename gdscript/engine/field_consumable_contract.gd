# {
#   責務: [field_consumable_contract: 探索・フィールド用消耗品6種のカタログ検証・使用可否判定・効果適用・セーブ互換シリアライズを担う純粋ロジック契約。ファイルI/Oや描画は行いません]
#   フィールド: []
# }
extends RefCounted

const CATALOG_PATH := "data/items/field_consumables.json"
const ACTIVE_EFFECTS_KEY := "field_consumable_effects"
const REQUIRED_ITEM_IDS: Array[String] = [
	"return_stone",
	"light_stone",
	"finder_bell",
	"repel_herb",
	"lure_herb",
	"camp_set",
]
const SUPPORTED_EFFECT_TYPES: Array[String] = [
	"return_to_safe_point",
	"light_boost",
	"find_nearest_target",
	"repel_enemies",
	"lure_enemies",
	"party_camp_heal",
]
# 真偽値でなければならない項目。値がある時に bool 以外なら定義を拒否する（bool() で丸めない）
const BOOL_ITEM_KEYS: Array[String] = [
	"field_only",
	"consumes",
	"escape_blocked_forbidden",
	"guarantees_rare",
	"safe_zone_only",
]
# JSONで安全に往復できる整数の上限（2^53-1）。これを超える歩数は整数として扱えない
const MAX_SAFE_INTEGER := 9007199254740991


# {
#   責務: [parse_catalog: 探索・フィールド用消耗品JSON文書を検証・正規化して返します]
#   処理: [
#     1: 文書の形とschema_versionを確認し、版が1でなければ1件も読まず文書全体を失敗にします
#     2: items辞書を確認し、不正な行は警告を記録して読み飛ばします
#     3: 効果種別ごとの必須フィールドを検証して正規化済み辞書を組み立てます
#   ]
#   引数: [document: 読み込んだfield_consumables.json相当の値（Variant）]
#   戻り値: [result: ok・items（正規化済み消耗品辞書）・warnings（警告一覧）（Dictionary）]
# }
static func parse_catalog(document: Variant) -> Dictionary:
	var items := {}
	var warnings: Array[String] = []
	if not document is Dictionary:
		warnings.append("field_consumables文書が辞書ではありません。")
		return {"ok": false, "items": items, "warnings": warnings}
	# 版が1（整数の1、またはJSON由来の1.0）でなければ、中身を読まず文書全体を失敗にする
	if not _is_schema_version_one(document.get("schema_version")):
		warnings.append("schema_versionが1ではありません。")
		return {"ok": false, "items": items, "warnings": warnings}
	var raw_items: Variant = document.get("items")
	if not raw_items is Dictionary:
		warnings.append("items辞書が見つかりません。")
		return {"ok": false, "items": items, "warnings": warnings}
	for item_id: Variant in raw_items:
		if not item_id is String or str(item_id).is_empty():
			warnings.append("空または非文字列の消耗品IDを無視しました。")
			continue
		var normalized := _normalize_item(str(item_id), raw_items[item_id])
		if not normalized["ok"]:
			warnings.append(str(normalized["message"]))
			continue
		items[str(item_id)] = normalized["item"]
	return {"ok": true, "items": items, "warnings": warnings}


# {
#   責務: [_normalize_item: 1件の探索・フィールド用消耗品定義を検証・正規化します]
#   処理: [1: 共通属性と効果種別固有のパラメータを検証して正規化辞書を返します]
#   引数: [
#     item_id: 消耗品ID（String）
#     entry: 定義候補（Variant）
#   ]
#   戻り値: [result: ok=trueとitem、またはok=falseとmessage（Dictionary）]
# }
static func _normalize_item(item_id: String, entry: Variant) -> Dictionary:
	if not entry is Dictionary:
		return {"ok": false, "message": "消耗品定義が辞書ではありません: " + item_id}
	# 真偽値の項目が値を持つのにboolでない定義は、丸めずに拒否する
	for bool_key: String in BOOL_ITEM_KEYS:
		if entry.has(bool_key) and not entry[bool_key] is bool:
			return {"ok": false, "message": "真偽値の項目が不正です: " + item_id + "." + bool_key}
	var effect_type: Variant = entry.get("effect_type")
	if not effect_type is String or not SUPPORTED_EFFECT_TYPES.has(str(effect_type)):
		return {"ok": false, "message": "effect_typeが不正です: " + item_id}
	var item := {
		"id": item_id,
		"name": str(entry.get("name", item_id)),
		"category": str(entry.get("category", "field_consumable")),
		"effect_type": str(effect_type),
		"field_only": bool(entry.get("field_only", true)),
		"consumes": bool(entry.get("consumes", true)),
		"description": str(entry.get("description", "")),
		"price": max(0, int(entry.get("price", 0))) if _is_number(entry.get("price", 0)) else 0,
	}
	match str(effect_type):
		"return_to_safe_point":
			item["escape_blocked_forbidden"] = bool(entry.get("escape_blocked_forbidden", true))
		"light_boost":
			var vision_mult: Variant = entry.get("vision_multiplier", 1.5)
			var steps: Variant = entry.get("duration_steps", 0)
			var seconds: Variant = entry.get("duration_seconds", 0.0)
			if not _positive_number(vision_mult):
				return {"ok": false, "message": "vision_multiplierが不正です: " + item_id}
			if not _positive_integer(steps):
				return {"ok": false, "message": "duration_stepsが不正です: " + item_id}
			if not _non_negative_number(seconds):
				return {"ok": false, "message": "duration_secondsが不正です: " + item_id}
			item["vision_multiplier"] = float(vision_mult)
			item["duration_steps"] = int(steps)
			item["duration_seconds"] = float(seconds)
		"find_nearest_target":
			var raw_types: Variant = entry.get("target_types", ["chest", "gather_point"])
			var target_types: Array[String] = []
			if raw_types is Array:
				for t: Variant in raw_types:
					if t is String and not str(t).is_empty():
						target_types.append(str(t))
			if target_types.is_empty():
				return {"ok": false, "message": "target_typesが不正です: " + item_id}
			var max_radius: Variant = entry.get("max_radius", 20.0)
			if not _positive_number(max_radius):
				return {"ok": false, "message": "max_radiusが不正です: " + item_id}
			item["target_types"] = target_types
			item["max_radius"] = float(max_radius)
		"repel_enemies", "lure_enemies":
			var chase_mult: Variant = entry.get("chase_range_multiplier", 1.0)
			var encounter_mult: Variant = entry.get("encounter_rate_multiplier", 1.0)
			var effect_steps: Variant = entry.get("duration_steps", 0)
			if not _positive_number(chase_mult):
				return {"ok": false, "message": "chase_range_multiplierが不正です: " + item_id}
			if not _positive_number(encounter_mult):
				return {"ok": false, "message": "encounter_rate_multiplierが不正です: " + item_id}
			if not _positive_integer(effect_steps):
				return {"ok": false, "message": "duration_stepsが不正です: " + item_id}
			item["chase_range_multiplier"] = float(chase_mult)
			item["encounter_rate_multiplier"] = float(encounter_mult)
			item["duration_steps"] = int(effect_steps)
			if str(effect_type) == "lure_enemies":
				# 呼び寄せ草はレア敵の出現を保証しない
				item["guarantees_rare"] = bool(entry.get("guarantees_rare", false))
		"party_camp_heal":
			var hp_rate: Variant = entry.get("hp_rate", 1.0)
			var mp_rate: Variant = entry.get("mp_rate", 1.0)
			var revive_rate: Variant = entry.get("revive_rate", 0.0)
			# 回復率は0.0〜1.0の範囲に限る（範囲外は回復量が意図しない値になるため拒否）
			if not _is_unit_rate(hp_rate) or not _is_unit_rate(mp_rate) or not _is_unit_rate(revive_rate):
				return {"ok": false, "message": "回復率が不正です: " + item_id}
			item["safe_zone_only"] = bool(entry.get("safe_zone_only", true))
			item["hp_rate"] = float(hp_rate)
			item["mp_rate"] = float(mp_rate)
			item["revive_rate"] = float(revive_rate)
	return {"ok": true, "item": item}


# {
#   責務: [can_use: 現在の状況と所持数から消耗品が使用可能かどうかを判定します]
#   処理: [
#     1: 不正ID・所持不足・戦闘中制限を順に確認します
#     2: 脱出禁止領域での帰り石や非安全地帯での野営セットを拒否します
#   ]
#   引数: [
#     item_id: 消耗品ID（String）
#     catalog: 正規化済み消耗品辞書（Dictionary）
#     inventory: 所持数辞書（Dictionary）
#     context: 現在状況（Dictionary）
#   ]
#   戻り値: [result: ok・error・reason（Dictionary）]
# }
static func can_use(item_id: String, catalog: Dictionary, inventory: Dictionary, context: Dictionary = {}) -> Dictionary:
	# 使用可否の判定はここで行い、帰還先の有無も含めて拒否理由を決める
	if item_id.is_empty() or not catalog.has(item_id):
		return {"ok": false, "error": "unknown_item", "reason": "不明な消耗品IDです: " + item_id}
	var item: Dictionary = catalog[item_id]
	var owned := _item_count(inventory, item_id)
	if owned <= 0:
		return {"ok": false, "error": "insufficient_item", "reason": "所持数が足りません: " + item_id}
	if bool(item.get("field_only", true)) and bool(context.get("in_battle", false)):
		return {"ok": false, "error": "not_usable_in_battle", "reason": "戦闘中は使用できません: " + item_id}
	var effect_type := str(item.get("effect_type", ""))
	if effect_type == "return_to_safe_point" and bool(item.get("escape_blocked_forbidden", true)):
		if bool(context.get("escape_blocked", false)):
			return {"ok": false, "error": "escape_blocked", "reason": "この領域では帰還できません。"}
	# 帰還先が登録済み教会にも安全拠点にも無い時は、架空の行き先を作らず拒否する（脱出禁止の判定の後に行う）
	if effect_type == "return_to_safe_point" and not bool(_resolve_return_destination(context)["ok"]):
		return {"ok": false, "error": "no_return_destination", "reason": "帰還先がありません。"}
	if effect_type == "party_camp_heal" and bool(item.get("safe_zone_only", true)):
		if not bool(context.get("safe_zone", false)):
			return {"ok": false, "error": "not_safe_zone", "reason": "安全地帯でのみ使用できます。"}
	return {"ok": true, "error": "", "reason": ""}


# {
#   責務: [use_item: 使用可否を検証したうえで所持数を消費し、効果適用結果を純粋に返します]
#   処理: [
#     1: can_useで拒否された場合は元の状態を維持したままエラー結果を返します
#     2: 所持数を1消費（上限なし）し、効果種別に応じた結果辞書を構築します
#   ]
#   引数: [
#     item_id: 消耗品ID（String）
#     catalog: 正規化済み消耗品辞書（Dictionary）
#     inventory: 所持数辞書（Dictionary）
#     context: 現在状況（Dictionary）
#     party: パーティメンバー配列（Array）
#     active_effects: 有効なフィールド効果辞書（Dictionary）
#   ]
#   戻り値: [result: ok・item_id・consumed・inventory・party・active_effects・effect・error・reason（Dictionary）]
# }
static func use_item(
	item_id: String,
	catalog: Dictionary,
	inventory: Dictionary,
	context: Dictionary = {},
	party: Array = [],
	active_effects: Dictionary = {}
) -> Dictionary:
	var check := can_use(item_id, catalog, inventory, context)
	if not bool(check["ok"]):
		return {
			"ok": false,
			"item_id": item_id,
			"consumed": 0,
			"inventory": inventory.duplicate(true),
			"party": party.duplicate(true),
			"active_effects": active_effects.duplicate(true),
			"effect": {},
			"error": str(check["error"]),
			"reason": str(check["reason"]),
		}
	var item: Dictionary = catalog[item_id]
	var next_inventory := inventory.duplicate(true)
	var consumed := 0
	if bool(item.get("consumes", true)):
		var next_count := _item_count(next_inventory, item_id) - 1
		consumed = 1
		if next_count > 0:
			next_inventory[item_id] = next_count
		else:
			next_inventory.erase(item_id)
	var next_party := party.duplicate(true)
	var next_effects := deserialize_effects(active_effects)
	var effect_result := _apply_effect(item, context, next_party, next_effects)
	return {
		"ok": true,
		"item_id": item_id,
		"consumed": consumed,
		"inventory": next_inventory,
		"party": next_party,
		"active_effects": next_effects,
		"effect": effect_result,
		"error": "",
		"reason": "",
	}


# {
#   責務: [_apply_effect: 効果種別ごとの純粋な効果適用と状態更新を行います]
#   処理: [1: 帰還・明かり・探索通知・虫よけ・呼び寄せ・野営回復の各分岐を実行します]
#   引数: [
#     item: 正規化済み消耗品定義（Dictionary）
#     context: 現在状況（Dictionary）
#     next_party: 更新対象のパーティ配列コピー（Array）
#     next_effects: 更新対象の有効効果辞書コピー（Dictionary）
#   ]
#   戻り値: [result: 効果結果辞書（Dictionary）]
# }
static func _apply_effect(item: Dictionary, context: Dictionary, next_party: Array, next_effects: Dictionary) -> Dictionary:
	var effect_type := str(item.get("effect_type", ""))
	match effect_type:
		"return_to_safe_point":
			# 行き先は can_use と同じ解決関数で決める（無い時は can_use が先に拒否している）
			var route := _resolve_return_destination(context)
			return {
				"type": effect_type,
				"destination_kind": str(route["kind"]),
				"destination": route["destination"],
			}
		"light_boost":
			var vision_mult := float(item.get("vision_multiplier", 1.5))
			var steps := int(item.get("duration_steps", 0))
			var seconds := float(item.get("duration_seconds", 0.0))
			next_effects["light"] = {
				"vision_multiplier": vision_mult,
				"remaining_steps": steps,
				"remaining_seconds": seconds,
			}
			return {
				"type": effect_type,
				"vision_multiplier": vision_mult,
				"duration_steps": steps,
				"duration_seconds": seconds,
			}
		"find_nearest_target":
			return _find_nearest_target(item, context)
		"repel_enemies":
			var chase_mult := float(item.get("chase_range_multiplier", 1.0))
			var enc_mult := float(item.get("encounter_rate_multiplier", 1.0))
			var repel_steps := int(item.get("duration_steps", 0))
			# 相反する呼び寄せ効果は解除する
			next_effects.erase("lure")
			next_effects["repel"] = {
				"chase_range_multiplier": chase_mult,
				"encounter_rate_multiplier": enc_mult,
				"remaining_steps": repel_steps,
			}
			return {
				"type": effect_type,
				"chase_range_multiplier": chase_mult,
				"encounter_rate_multiplier": enc_mult,
				"duration_steps": repel_steps,
			}
		"lure_enemies":
			var lure_chase := float(item.get("chase_range_multiplier", 1.0))
			var lure_enc := float(item.get("encounter_rate_multiplier", 1.0))
			var lure_steps := int(item.get("duration_steps", 0))
			var guarantees_rare := bool(item.get("guarantees_rare", false))
			# 相反する虫よけ効果は解除する
			next_effects.erase("repel")
			next_effects["lure"] = {
				"chase_range_multiplier": lure_chase,
				"encounter_rate_multiplier": lure_enc,
				"remaining_steps": lure_steps,
				"guarantees_rare": guarantees_rare,
			}
			return {
				"type": effect_type,
				"chase_range_multiplier": lure_chase,
				"encounter_rate_multiplier": lure_enc,
				"duration_steps": lure_steps,
				"guarantees_rare": guarantees_rare,
			}
		"party_camp_heal":
			return _apply_camp_heal(item, next_party)
	return {"type": effect_type}


# {
#   責務: [_resolve_return_destination: 帰り石の行き先を登録済み教会、安全拠点の順に決めます]
#   処理: [
#     1: registered_churchが有効な行き先ならそれを採用します
#     2: 無効ならsafe_hubが有効な行き先ならそれを採用します
#     3: どちらも無ければ行き先なしとして返します（架空の拠点は作りません）
#   ]
#   引数: [context: 現在状況。registered_church・safe_hubを含む場合がある（Dictionary）]
#   戻り値: [result: ok・kind（church / safe_hub / 空）・destination（map_id・x・yの複製。無ければ空）（Dictionary）]
# }
static func _resolve_return_destination(context: Dictionary) -> Dictionary:
	# 登録済み教会を最優先する
	var church: Variant = context.get("registered_church")
	if _is_valid_destination(church):
		return {"ok": true, "kind": "church", "destination": _copy_destination(church)}
	# 教会が無効なら安全拠点を使う
	var hub: Variant = context.get("safe_hub")
	if _is_valid_destination(hub):
		return {"ok": true, "kind": "safe_hub", "destination": _copy_destination(hub)}
	return {"ok": false, "kind": "", "destination": {}}


# {
#   責務: [_is_valid_destination: 行き先が有効か判定します]
#   処理: [1: 辞書で、map_idが空でないStringかつxとyが有限の数値なら有効とします]
#   引数: [value: 判定対象の行き先候補（Variant）]
#   戻り値: [result: 有効な行き先ならtrue（bool）]
# }
static func _is_valid_destination(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var map_id: Variant = value.get("map_id")
	if not map_id is String or str(map_id).is_empty():
		return false
	return _is_number(value.get("x")) and _is_number(value.get("y"))


# {
#   責務: [_copy_destination: 有効な行き先からmap_id・x・yだけを取り出した複製を作ります]
#   処理: [1: 余分なキーを除き、xとyを小数に揃えて返します]
#   引数: [value: 有効と判定済みの行き先（Dictionary）]
#   戻り値: [result: map_id・x・yの辞書（Dictionary）]
# }
static func _copy_destination(value: Dictionary) -> Dictionary:
	return {
		"map_id": str(value.get("map_id")),
		"x": float(value.get("x")),
		"y": float(value.get("y")),
	}


# {
#   責務: [_find_nearest_target: 未取得の対象から最寄りの宝箱または採取ポイントを探索します]
#   処理: [
#     1: collectedがtrueの対象やtarget_types外・max_radius外を除外します
#     2: ユークリッド距離が最小の対象のID・種別・距離・方向を返します
#   ]
#   引数: [
#     item: finder_bell定義辞書（Dictionary）
#     context: player_posとtargetsを含む状況辞書（Dictionary）
#   ]
#   戻り値: [result: 探索通知結果辞書（Dictionary）]
# }
static func _find_nearest_target(item: Dictionary, context: Dictionary) -> Dictionary:
	var target_types: Array = item.get("target_types", ["chest", "gather_point"])
	var max_radius := float(item.get("max_radius", 20.0))
	var pos_raw: Variant = context.get("player_pos", {"x": 0.0, "y": 0.0})
	var px := float(pos_raw.get("x", 0.0)) if pos_raw is Dictionary else 0.0
	var py := float(pos_raw.get("y", 0.0)) if pos_raw is Dictionary else 0.0
	var raw_targets: Variant = context.get("targets", [])
	var best: Dictionary = {}
	var best_dist := INF
	if raw_targets is Array:
		for t: Variant in raw_targets:
			if not t is Dictionary:
				continue
			if bool(t.get("collected", false)):
				continue
			var t_type := str(t.get("type", ""))
			if not target_types.has(t_type):
				continue
			var tx := float(t.get("x", 0.0))
			var ty := float(t.get("y", 0.0))
			var dx := tx - px
			var dy := ty - py
			var dist := sqrt(dx * dx + dy * dy)
			if dist > max_radius:
				continue
			if dist < best_dist:
				best_dist = dist
				best = {
					"id": str(t.get("id", "")),
					"type": t_type,
					"distance": dist,
					"dx": dx,
					"dy": dy,
					"direction": _direction_name(dx, dy),
				}
	if best.is_empty():
		return {
			"type": "find_nearest_target",
			"found": false,
			"target": {},
			"message": "近くに反応はありません。",
		}
	return {
		"type": "find_nearest_target",
		"found": true,
		"target": best,
		"message": "%sの方向に反応（距離 %.1f）" % [str(best["direction"]), float(best["distance"])],
	}


# {
#   責務: [_apply_camp_heal: パーティ全員のHP/MPを回復します（戦闘不能者はrevive_rate=0ならそのまま維持）]
#   処理: [1: 各メンバーのhp/mpを割合で回復してmax_hp/max_mpでクランプし、回復一覧を返します]
#   引数: [
#     item: camp_set定義辞書（Dictionary）
#     next_party: 更新対象のパーティ配列（Array）
#   ]
#   戻り値: [result: 野営回復結果辞書（Dictionary）]
# }
static func _apply_camp_heal(item: Dictionary, next_party: Array) -> Dictionary:
	var hp_rate := float(item.get("hp_rate", 1.0))
	var mp_rate := float(item.get("mp_rate", 1.0))
	var revive_rate := float(item.get("revive_rate", 0.0))
	var healed_members: Array[Dictionary] = []
	for i in range(next_party.size()):
		if not next_party[i] is Dictionary:
			continue
		var member: Dictionary = next_party[i]
		var max_hp := maxi(0, int(member.get("max_hp", 0)))
		var max_mp := maxi(0, int(member.get("max_mp", 0)))
		var before_hp := clampi(int(member.get("hp", 0)), 0, max_hp)
		var before_mp := clampi(int(member.get("mp", 0)), 0, max_mp)
		var after_hp := before_hp
		var after_mp := before_mp
		if before_hp <= 0:
			if revive_rate > 0.0 and max_hp > 0:
				after_hp = clampi(int(round(max_hp * revive_rate)), 1, max_hp)
		else:
			if max_hp > 0 and hp_rate > 0.0:
				after_hp = clampi(before_hp + int(round(max_hp * hp_rate)), 0, max_hp)
		if max_mp > 0 and mp_rate > 0.0 and after_hp > 0:
			after_mp = clampi(before_mp + int(round(max_mp * mp_rate)), 0, max_mp)
		member["hp"] = after_hp
		member["mp"] = after_mp
		(
			healed_members
			. append(
				{
					"id": str(member.get("id", str(i))),
					"hp_healed": after_hp - before_hp,
					"mp_healed": after_mp - before_mp,
					"hp": after_hp,
					"mp": after_mp,
				}
			)
		)
	return {
		"type": "party_camp_heal",
		"healed_members": healed_members,
	}


# {
#   責務: [advance_steps: 歩数経過に伴って有効なフィールド効果の残り歩数を減算します]
#   処理: [1: 各効果のremaining_stepsからstepsを減らし、0以下になった効果を削除します]
#   引数: [
#     active_effects: 現在の有効効果辞書（Dictionary）
#     steps: 経過歩数（int）
#   ]
#   戻り値: [result: 更新後の有効効果辞書（Dictionary）]
# }
static func advance_steps(active_effects: Dictionary, steps: int = 1) -> Dictionary:
	var next := deserialize_effects(active_effects)
	if steps <= 0:
		return next
	var to_remove: Array[String] = []
	for key: Variant in next:
		var entry: Dictionary = next[key]
		var remaining := int(entry.get("remaining_steps", 0)) - steps
		if remaining <= 0:
			to_remove.append(str(key))
		else:
			entry["remaining_steps"] = remaining
	for key: String in to_remove:
		next.erase(key)
	return next


# {
#   責務: [advance_seconds: 経過秒に伴って時間制限のある有効効果（明かり石）の残り秒数を減算します]
#   処理: [
#     1: 生の辞書を検査し、secondsが有限の正数でなければ時間を進めずに返します
#     2: remaining_secondsが0より大きい効果だけを減らし、0以下になった効果を削除します（0.0は時間制限なし）
#     3: 歩数（advance_steps）と秒のうち先に尽きた方で効果が切れます。両方の減算を順に行うことで表現します
#   ]
#   引数: [
#     active_effects: 現在の有効効果辞書（Dictionary）
#     seconds: 経過秒（float）
#   ]
#   戻り値: [result: 更新後の有効効果辞書（Dictionary）]
# }
static func advance_seconds(active_effects: Dictionary, seconds: float) -> Dictionary:
	var next := deserialize_effects(active_effects)
	# 有限の正数でない経過時間では何も変えない（NAN・無限大・0・負数を含む）
	if not _positive_number(seconds):
		return next
	var to_remove: Array[String] = []
	for key: Variant in next:
		var entry: Dictionary = next[key]
		if not entry.has("remaining_seconds"):
			continue
		var limit := float(entry["remaining_seconds"])
		# 0.0は時間の制限なしを表すので減らさない
		if limit <= 0.0:
			continue
		var remaining := limit - seconds
		if remaining <= 0.0:
			to_remove.append(str(key))
		else:
			entry["remaining_seconds"] = remaining
	for key: String in to_remove:
		next.erase(key)
	return next


# {
#   責務: [get_vision_multiplier: 現在有効な明かり石効果による視界倍率を返します]
#   処理: [
#     1: 生の辞書をdeserialize_effectsで検査し、壊れた値を除いた結果を使います
#     2: light効果が残っていればそのvision_multiplier、なければ1.0を返します
#   ]
#   引数: [active_effects: 有効効果辞書（Dictionary）]
#   戻り値: [result: 視界倍率（float）]
# }
static func get_vision_multiplier(active_effects: Dictionary) -> float:
	# 保存データ由来の壊れた値で実行時エラーや不正な倍率を出さないよう、検査済みの値だけを読む
	var effects := deserialize_effects(active_effects)
	if effects.has("light"):
		return float(effects["light"]["vision_multiplier"])
	return 1.0


# {
#   責務: [get_enemy_ai_modifiers: 現在有効な虫よけ草・呼び寄せ草による索敵・遭遇率倍率を返します]
#   処理: [
#     1: 生の辞書をdeserialize_effectsで検査し、壊れた値を除いた結果を使います
#     2: repelが残っていればそれを、無ければlureが残っていればそれを、いずれもなければ1.0を返します（repelが優先）
#   ]
#   引数: [active_effects: 有効効果辞書（Dictionary）]
#   戻り値: [result: chase_range_multiplier・encounter_rate_multiplier・source（Dictionary）]
# }
static func get_enemy_ai_modifiers(active_effects: Dictionary) -> Dictionary:
	# 検査済みの効果だけを読み、repelをlureより優先する
	var effects := deserialize_effects(active_effects)
	if effects.has("repel"):
		var repel: Dictionary = effects["repel"]
		return {
			"chase_range_multiplier": float(repel["chase_range_multiplier"]),
			"encounter_rate_multiplier": float(repel["encounter_rate_multiplier"]),
			"source": "repel",
		}
	if effects.has("lure"):
		var lure: Dictionary = effects["lure"]
		return {
			"chase_range_multiplier": float(lure["chase_range_multiplier"]),
			"encounter_rate_multiplier": float(lure["encounter_rate_multiplier"]),
			"source": "lure",
		}
	return {
		"chase_range_multiplier": 1.0,
		"encounter_rate_multiplier": 1.0,
		"source": "none",
	}


# {
#   責務: [serialize_effects: 有効なフィールド効果をJSON保存可能な辞書に正規化します]
#   処理: [1: deserialize_effectsと同じ規則でクリーンなコピーを返します]
#   引数: [active_effects: 有効効果辞書（Dictionary）]
#   戻り値: [result: 保存用辞書（Dictionary）]
# }
static func serialize_effects(active_effects: Dictionary) -> Dictionary:
	return deserialize_effects(active_effects)


# {
#   責務: [deserialize_effects: セーブデータから有効なフィールド効果を安全に復元します]
#   処理: [
#     1: light・repel・lureの各効果を型・有限性・範囲の検査付きで復元し、不正な効果はその効果だけ取り除きます
#     2: repelとlureが両方有効なら、get_enemy_ai_modifiersの優先順に合わせてrepelだけを残します
#   ]
#   引数: [raw: 保存されていた値（Variant）]
#   戻り値: [result: 正規化済み有効効果辞書（Dictionary）]
# }
static func deserialize_effects(raw: Variant) -> Dictionary:
	var result := {}
	if not raw is Dictionary:
		return result
	var light := _normalize_light_entry(raw.get("light"))
	if not light.is_empty():
		result["light"] = light
	var repel := _normalize_repel_entry(raw.get("repel"))
	if not repel.is_empty():
		result["repel"] = repel
	# repelが有効な時はlureを捨てる（get_enemy_ai_modifiersはrepelを優先するため、保存データもそれに合わせる）
	if repel.is_empty():
		var lure := _normalize_lure_entry(raw.get("lure"))
		if not lure.is_empty():
			result["lure"] = lure
	return result


# {
#   責務: [_normalize_light_entry: 明かり効果1件を検査して復元用の辞書にします]
#   処理: [
#     1: remaining_stepsは正の整数、vision_multiplierは正の有限数であることを確認します
#     2: remaining_secondsは欠けていれば0.0（時間制限なし）、あれば0以上の有限数であることを確認します
#     3: 1つでも外れたら空辞書を返し、その効果だけ取り除かれるようにします
#   ]
#   引数: [entry: 保存されていた明かり効果（Variant）]
#   戻り値: [result: 検査済みの明かり効果（空なら無効）（Dictionary）]
# }
static func _normalize_light_entry(entry: Variant) -> Dictionary:
	if not entry is Dictionary:
		return {}
	if not _positive_integer(entry.get("remaining_steps")):
		return {}
	if not _positive_number(entry.get("vision_multiplier")):
		return {}
	# 欠けた残り秒数は時間制限なしの0.0とする。あるのに不正なら効果を捨てる
	var seconds: Variant = 0.0
	if entry.has("remaining_seconds"):
		seconds = entry["remaining_seconds"]
		if not _non_negative_number(seconds):
			return {}
	return {
		"vision_multiplier": float(entry["vision_multiplier"]),
		"remaining_steps": int(entry["remaining_steps"]),
		"remaining_seconds": float(seconds),
	}


# {
#   責務: [_normalize_repel_entry: 虫よけ効果1件を検査して復元用の辞書にします]
#   処理: [
#     1: remaining_stepsは正の整数、2つの倍率は正の有限数であることを確認します
#     2: 欠けた倍率や歩数は効果ごと無効にします（既定値で補わない）
#   ]
#   引数: [entry: 保存されていた虫よけ効果（Variant）]
#   戻り値: [result: 検査済みの虫よけ効果（空なら無効）（Dictionary）]
# }
static func _normalize_repel_entry(entry: Variant) -> Dictionary:
	if not entry is Dictionary:
		return {}
	if not _positive_integer(entry.get("remaining_steps")):
		return {}
	if not _positive_number(entry.get("chase_range_multiplier")):
		return {}
	if not _positive_number(entry.get("encounter_rate_multiplier")):
		return {}
	return {
		"chase_range_multiplier": float(entry["chase_range_multiplier"]),
		"encounter_rate_multiplier": float(entry["encounter_rate_multiplier"]),
		"remaining_steps": int(entry["remaining_steps"]),
	}


# {
#   責務: [_normalize_lure_entry: 呼び寄せ効果1件を検査して復元用の辞書にします]
#   処理: [
#     1: remaining_stepsは正の整数、2つの倍率は正の有限数であることを確認します
#     2: guarantees_rareは欠けていればfalse、あればboolであることを確認します
#   ]
#   引数: [entry: 保存されていた呼び寄せ効果（Variant）]
#   戻り値: [result: 検査済みの呼び寄せ効果（空なら無効）（Dictionary）]
# }
static func _normalize_lure_entry(entry: Variant) -> Dictionary:
	if not entry is Dictionary:
		return {}
	if not _positive_integer(entry.get("remaining_steps")):
		return {}
	if not _positive_number(entry.get("chase_range_multiplier")):
		return {}
	if not _positive_number(entry.get("encounter_rate_multiplier")):
		return {}
	# レア保証は欠けていればfalse。あるのにboolでなければ効果ごと拒否する
	var guarantees: Variant = false
	if entry.has("guarantees_rare"):
		guarantees = entry["guarantees_rare"]
		if not guarantees is bool:
			return {}
	return {
		"chase_range_multiplier": float(entry["chase_range_multiplier"]),
		"encounter_rate_multiplier": float(entry["encounter_rate_multiplier"]),
		"remaining_steps": int(entry["remaining_steps"]),
		"guarantees_rare": bool(guarantees),
	}


# {
#   責務: [normalize_inventory: 所持数辞書をセーブ/ロード互換の正の整数辞書に正規化します（上限なし）]
#   処理: [1: 非文字列キーや0以下の数量を除外し、正の整数をそのまま保持します]
#   引数: [raw_inventory: 所持数データ候補（Variant）]
#   戻り値: [result: 正規化済み所持数辞書（Dictionary）]
# }
static func normalize_inventory(raw_inventory: Variant) -> Dictionary:
	var normalized := {}
	if not raw_inventory is Dictionary:
		return normalized
	for key: Variant in raw_inventory:
		if not key is String or str(key).is_empty():
			continue
		var val: Variant = raw_inventory[key]
		if _positive_integer(val):
			normalized[str(key)] = int(val)
	return normalized


# {
#   責務: [_item_count: 所持数辞書から安全に数量を取得します]
#   処理: [1: 数値かつ正の場合のみintとして返し、それ以外は0を返します]
#   引数: [
#     inventory: 所持数辞書（Dictionary）
#     item_id: 消耗品ID（String）
#   ]
#   戻り値: [result: 所持数（int）]
# }
static func _item_count(inventory: Dictionary, item_id: String) -> int:
	var val: Variant = inventory.get(item_id, 0)
	if _positive_integer(val):
		return int(val)
	return 0


# {
#   責務: [_direction_name: 差分ベクトルを日本語の8方向名に変換します]
#   処理: [1: 角度を8分割して東・南東・南・南西・西・北西・北・北東の文字列を返します]
#   引数: [
#     dx: X方向差分（float）
#     dy: Y方向差分（float）
#   ]
#   戻り値: [result: 方向名（String）]
# }
static func _direction_name(dx: float, dy: float) -> String:
	if is_zero_approx(dx) and is_zero_approx(dy):
		return "足元"
	var angle := atan2(dy, dx)
	var sector := int(round(angle / (PI / 4.0)))
	match posmod(sector, 8):
		0:
			return "東"
		1:
			return "南東"
		2:
			return "南"
		3:
			return "南西"
		4:
			return "西"
		5:
			return "北西"
		6:
			return "北"
		7:
			return "北東"
	return "近く"


# {
#   責務: [_is_number: 値が有限な数値（intまたはfloat）かどうか判定します]
#   処理: [1: boolを除外し、intまたは有限floatの場合のみtrueを返します]
#   引数: [value: 判定対象の値（Variant）]
#   戻り値: [result: 有限な数値か（bool）]
# }
static func _is_number(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		return not is_nan(value) and not is_inf(value)
	return false


# {
#   責務: [_positive_number: 値が正の有限数値か判定します]
#   処理: [1: _is_numberかつ0より大きいことを確認します]
#   引数: [value: 判定対象の値（Variant）]
#   戻り値: [result: 正の有限数値か（bool）]
# }
static func _positive_number(value: Variant) -> bool:
	return _is_number(value) and float(value) > 0.0


# {
#   責務: [_non_negative_number: 値が0以上の有限数値か判定します]
#   処理: [1: _is_numberかつ0以上であることを確認します]
#   引数: [value: 判定対象の値（Variant）]
#   戻り値: [result: 0以上の有限数値か（bool）]
# }
static func _non_negative_number(value: Variant) -> bool:
	return _is_number(value) and float(value) >= 0.0


# {
#   責務: [_positive_integer: 値が正の整数（または整数値float）か判定します]
#   処理: [1: 数値で0より大きく、小数部がなく、JSONで安全に扱える上限以下であることを確認します]
#   引数: [value: 判定対象の値（Variant）]
#   戻り値: [result: 正の整数か（bool）]
# }
static func _positive_integer(value: Variant) -> bool:
	if value is int:
		return value > 0 and value <= MAX_SAFE_INTEGER
	if value is float and not is_nan(value) and not is_inf(value):
		return value > 0.0 and value <= float(MAX_SAFE_INTEGER) and is_equal_approx(value, floor(value))
	return false


# {
#   責務: [_is_unit_rate: 値が0.0以上1.0以下の有限数値（回復率）か判定します]
#   処理: [1: _is_numberかつ0.0以上1.0以下であることを確認します]
#   引数: [value: 判定対象の値（Variant）]
#   戻り値: [result: 回復率として有効ならtrue（bool）]
# }
static func _is_unit_rate(value: Variant) -> bool:
	return _is_number(value) and float(value) >= 0.0 and float(value) <= 1.0


# {
#   責務: [_is_schema_version_one: 文書の版が1（整数の1、またはJSON由来の1.0）か判定します]
#   処理: [
#     1: intは1と等しいかだけを確認します
#     2: floatは有限であることを確かめてから1.0と等しいかを確認します
#     3: null（欠落）・真偽値・文字列などは版として認めず拒否します
#   ]
#   引数: [value: 文書のschema_version（Variant）]
#   戻り値: [result: 版が1ならtrue（bool）]
# }
static func _is_schema_version_one(value: Variant) -> bool:
	# 真偽値はGDScriptでint・floatのどちらでもないため、下の判定で拒否される。trueを1とみなさないための前提。
	if value is int:
		return value == 1
	if value is float:
		return is_finite(value) and value == 1.0
	return false
