# {
#   責務: [field_item_use: フィールドの「使う」で、編成中の仲間の現在HP・MPと最大値を戦闘と同じ計算で求め、果物・薬・まとめたみかんの回復を保存の順番どおりに行います]
#   フィールド: [
#     persistence: セーブのHP・MPを読み書きするfield_persistence（RefCounted）
#     inventory: 所持品を読み書きするInventory（RefCounted）
#     fruit_items: 検証済みの果物カタログのitems辞書（Dictionary）
#     builder: 戦闘と同じ能力値を作るcombatant_builder（RefCounted）
#     pending_resources: フィールドが持つ未保存のHP・MPの更新。無ければnull（RefCounted）
#   ]
# }
# 設計書: docs/GDScript所持品設計.md
extends RefCounted

const Builder = preload("res://application/combatant_builder.gd")
const FruitCatalog = preload("res://engine/fruit_catalog.gd")
const BUNDLE_ID := "orange_bundle"
const PARTY_LIMIT := 4
const UNUSABLE_REASON := "この道具は使えません。"
const EMPTY_FRUIT_REASON := "果物の定義を読めません。"
# 状態異常を治すだけの道具を探索中に使おうとした時の理由です。
const CURE_ONLY_REASON := "戦闘中に使う道具です。"
var persistence: RefCounted
var inventory: RefCounted
var fruit_items: Dictionary = {}
var builder: RefCounted
var pending_resources: RefCounted


# {
#   責務: [_init: 保存・所持品・果物定義と、戦闘と同じ能力値を作る構築処理を受け取ります]
#   処理: [
#     1: 保存先、所持品、果物定義を保持します。果物定義は複製して、呼出し側の変更を受けないようにします
#     2: 能力値の構築処理を、種族定義を読むデータ取得先から作ります
#   ]
#   引数: [
#     repository: 種族定義を読むデータ取得先（RefCounted）
#     target_persistence: セーブのHP・MPを読み書きするfield_persistence（RefCounted）
#     target_inventory: 所持品を読み書きするInventory（RefCounted）
#     items: 検証済みの果物カタログのitems辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _init(repository: RefCounted, target_persistence: RefCounted, target_inventory: RefCounted, items: Dictionary) -> void:
	persistence = target_persistence
	inventory = target_inventory
	fruit_items = items.duplicate(true)
	builder = Builder.new(repository)


# {
#   責務: [can_use_kind: 道具の種類として「使う」の対象か（果物かまとめたみかんか）を返します。所持数は見ません]
#   処理: [
#     1: まとめたみかんなら対象です
#     2: 果物カタログにある道具なら対象です
#   ]
#   引数: [item_id: 道具ID（String）]
#   戻り値: [result: 使う対象の種類なら真（bool）]
# }
func can_use_kind(item_id: String) -> bool:
	return item_id == BUNDLE_ID or fruit_items.has(item_id)


# {
#   責務: [reason_for: 道具を使えない理由を返します。使えるなら空文字にします]
#   処理: [
#     1: 果物でもまとめたみかんでもない道具は、使えない理由を返します
#     2: 状態を治すだけの道具は、戦闘中に使う道具である理由を返します
#     3: 所持数が1未満なら、持っていない理由を返します
#   ]
#   引数: [
#     item_id: 道具ID（String）
#     items: 道具IDごとの所持数（Dictionary）
#   ]
#   戻り値: [result: 使える時は空文字、使えない時は理由（String）]
# }
func reason_for(item_id: String, items: Dictionary) -> String:
	if not can_use_kind(item_id):
		return UNUSABLE_REASON
	# 状態異常は戦闘中だけ存在するため、治すだけの道具は探索中に使えません。
	if FruitCatalog.is_cure_only(fruit_items, item_id):
		return CURE_ONLY_REASON
	if int(items.get(item_id, 0)) < 1:
		return "持っていません。"
	return ""


# {
#   責務: [members: 編成中の仲間（先頭4体）の名前・現在HP・最大HP・現在MP・最大MPを、戦闘と同じ計算で求めます]
#   処理: [
#     1: 未保存のHP・MPの更新があれば1回だけ書き直し、書けなければ古い保存値を使わないように理由を返します
#     2: 所有個体一覧を読み直し、読めなければ理由を返します
#     3: 個体ごとに戦闘用の構築処理で最大HP・最大MPを求め、保存値がなければ満タンにします
#     4: 保存値の元の内容（なければnull）を、後で戻せるように残します
#   ]
#   引数: []
#   戻り値: [result: 成功時はokとmembers（id・name・species_id・hp・max_hp・mp・max_mp・saved・skill_ids）、失敗時はokとmessage（Dictionary）]
# }
func members() -> Dictionary:
	if pending_resources != null:
		var flushed: Dictionary = pending_resources.flush(persistence)
		if not flushed["ok"] and flushed.get("error") != "not_found":
			return _failure("仲間のHP・MPを保存できていません: " + str(flushed["message"]))
	var loaded: Dictionary = persistence.read_owned_roster()
	if not loaded["ok"]:
		return _failure("仲間を読めません: " + str(loaded.get("message", "")))
	var resources: Dictionary = loaded["party_resources"]
	var rows: Array = []
	for entry: Dictionary in loaded["party"].slice(0, PARTY_LIMIT):
		var record: Variant = entry.get("record")
		if not record is Dictionary:
			continue
		var built: Dictionary = builder.build(record)
		if not built["ok"]:
			return _failure("仲間の能力を読めません: " + str(entry.get("id", "")))
		var snapshot: Dictionary = built["snapshot"]
		var id: String = snapshot["identity"]["id"]
		var max_hp := int(snapshot["stats"]["hp"])
		var max_mp := int(snapshot["stats"]["mp"])
		# 保存値がない仲間は満タンです。保存値があれば、最大値を超えないように収めます。
		var saved: Variant = resources.get(id)
		var hp := max_hp
		var mp := max_mp
		var original: Variant = null
		if saved is Dictionary:
			hp = clampi(int(saved["hp"]), 0, max_hp)
			mp = clampi(int(saved["mp"]), 0, max_mp)
			original = saved.duplicate(true)
		(
			rows
			. append(
				{
					"id": id,
					"name": str(record["monster"]["name"]),
					"species_id": str(record["monster"]["species_id"]),
					"hp": hp,
					"max_hp": max_hp,
					"mp": mp,
					"max_mp": max_mp,
					"saved": original,
					"skill_ids": built["skill_ids"].duplicate(),
				}
			)
		)
	return {"ok": true, "members": rows}


# {
#   責務: [use_on: 編成中の仲間1体に、果物またはまとめたみかんを使います]
#   処理: [1: 対象を1体に絞って_useへ渡します]
#   引数: [
#     item_id: 道具ID（String）
#     target_id: 仲間の個体ID（String）
#   ]
#   戻り値: [result: 成功時はokとmessageとremainingとhealed、失敗時はokとmessage（Dictionary）]
# }
func use_on(item_id: String, target_id: String) -> Dictionary:
	return _use(item_id, target_id, false)


# {
#   責務: [use_all: 編成中の全員に、まとめたみかんを使います]
#   処理: [1: 全員を対象にして_useへ渡します]
#   引数: [item_id: 道具ID（String）]
#   戻り値: [result: 成功時はokとmessageとremainingとhealed、失敗時はokとmessage（Dictionary）]
# }
func use_all(item_id: String) -> Dictionary:
	return _use(item_id, "", true)


# {
#   責務: [_use: 道具を使えるかを確かめ、HPの保存、道具の消費の順に行い、消費が失敗したらHPを元の保存値へ戻します]
#   処理: [
#     1: 治すだけの道具は、何も変えずに「戦闘中に使う道具です。」で拒否します。所持品を読み、道具の使える理由と果物の定義を確かめます
#     2: 仲間を読み、戦闘不能（HP0）の仲間を対象から除きます（1体指定なら拒否します）。対象ごとにHPとMPの回復量を求め、増えない対象は除きます。対象が無ければ何も書かずに拒否します
#     3: 回復するHPとMPを、保存値の元の内容（なければnull）と一緒に保存します。失敗したら何も減らさずに拒否します
#     4: 道具を1個減らします。失敗したら、元の保存値へHPを戻します。戻せなければ、回復したまま残ったことを理由に書きます
#   ]
#   引数: [
#     item_id: 道具ID（String）
#     target_id: 1体に使う時の個体ID（String）。全員の時は使いません
#     everyone: 全員に使うかどうか（bool）
#   ]
#   戻り値: [result: 成功時はokとmessageとremainingとhealed、失敗時はokとmessage（Dictionary）]
# }
func _use(item_id: String, target_id: String, everyone: bool) -> Dictionary:
	if fruit_items.is_empty():
		return _failure(EMPTY_FRUIT_REASON)
	# 治すだけの道具は、探索中に使うと何も変えずに拒否します。数も減らしません。
	if FruitCatalog.is_cure_only(fruit_items, item_id):
		return _failure(CURE_ONLY_REASON)
	var loaded: Dictionary = inventory.load_items()
	if not loaded["ok"]:
		return _failure("所持品を読めません: " + str(loaded.get("message", "")))
	var items: Dictionary = loaded["items"]
	var reason := reason_for(item_id, items)
	if not reason.is_empty():
		return _failure(reason)
	var roster: Dictionary = members()
	if not roster["ok"]:
		return roster
	var targets: Array = []
	for member: Dictionary in roster["members"]:
		if everyone or member["id"] == target_id:
			targets.append(member)
	if targets.is_empty():
		return _failure("対象の仲間が見つかりません。")
	# 倒れた仲間を起こせるのは宿屋などだけなので、HPだけでなくMPの回復も行いません。
	var standing: Array = targets.filter(func(member: Dictionary) -> bool: return member["hp"] > 0)
	var fallen := targets.size() - standing.size()
	if standing.is_empty():
		var who: String = "仲間は全員" if everyone else "%sは" % targets[0]["name"]
		return _failure("%s倒れています。宿屋で休むと元気になります。" % who)
	targets = standing
	# 戦闘と同じ計算で回復量を求め、最大HPを超えないように、満タンの対象は除きます。
	var plans: Array = []
	var mp_rate := FruitCatalog.mp_rate_for(fruit_items, item_id)
	for member: Dictionary in targets:
		var found: Dictionary = FruitCatalog.heal_rate_for(fruit_items, item_id, member["species_id"])
		if not found["ok"]:
			return _failure(EMPTY_FRUIT_REASON)
		# 割合が0の側は回復しません。heal_amountは最低1にするため、0の割合は先に除きます。
		var hp_amount := 0
		if float(found["rate"]) > 0.0:
			hp_amount = FruitCatalog.heal_amount(member["max_hp"], float(found["rate"]))
		var mp_amount := 0
		if mp_rate > 0.0:
			mp_amount = FruitCatalog.heal_amount(member["max_mp"], mp_rate)
		var healed := maxi(0, mini(member["max_hp"] - member["hp"], hp_amount))
		var restored := maxi(0, mini(member["max_mp"] - member["mp"], mp_amount))
		if healed <= 0 and restored <= 0:
			continue
		plans.append({"member": member, "healed": healed, "restored": restored})
	if plans.is_empty():
		if not everyone:
			return _failure("%sは満タンです。" % targets[0]["name"])
		return _failure("倒れていない仲間は満タンです。" if fallen > 0 else "全員が満タンです。")
	# 保存の更新と、失敗した時に戻すための元の保存値を、同じ対象の並びから作ります。
	var updates: Dictionary = {}
	var restore: Dictionary = {}
	var healed_rows: Array = []
	for plan: Dictionary in plans:
		var member: Dictionary = plan["member"]
		var id: String = member["id"]
		updates[id] = {"hp": int(member["hp"]) + int(plan["healed"]), "mp": int(member["mp"]) + int(plan["restored"])}
		restore[id] = member["saved"]
		healed_rows.append({"id": id, "healed": int(plan["healed"]), "restored": int(plan["restored"])})
	# HPを先に保存します。ここで失敗すれば、道具はまだ減っていません。
	var saved: Dictionary = persistence.save_party_resources(updates)
	if not saved["ok"]:
		return _failure("HPを保存できませんでした: " + str(saved.get("message", "")))
	# 道具の消費に失敗したら、保存したHPを元の保存値へ戻します。
	var consumed: Dictionary = inventory.consume(item_id, 1)
	if not consumed["ok"]:
		var back: Dictionary = persistence.save_party_resources(restore)
		if back["ok"]:
			return _failure("道具を減らせませんでした。HPは元に戻しました（%s）" % str(consumed.get("message", "")))
		return _failure("回復したが、道具を減らせなかった。HPも元に戻せませんでした（%s）" % str(consumed.get("message", "")))
	var remaining := int(consumed["count"])
	var message := ""
	if everyone:
		var who := "倒れていない仲間" if fallen > 0 else "全員"
		message = "%sのHPを回復しました。残り%d個です。" % [who, remaining]
	else:
		var plan: Dictionary = plans[0]
		var gained := ""
		if int(plan["healed"]) > 0:
			gained += "HPが%d回復" % int(plan["healed"])
		if int(plan["restored"]) > 0:
			gained += "%sMPが%d回復" % ["、" if not gained.is_empty() else "", int(plan["restored"])]
		message = "%sの%sしました。残り%d個です。" % [plan["member"]["name"], gained, remaining]
	return {"ok": true, "message": message, "remaining": remaining, "healed": healed_rows}


# {
#   責務: [_failure: 使えなかった理由を、画面へ出せる辞書にします]
#   処理: [1: ok=falseとmessageを返します]
#   引数: [message: 利用者へ出す理由（String）]
#   戻り値: [result: ok=falseとmessageを持つ辞書（Dictionary）]
# }
func _failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
