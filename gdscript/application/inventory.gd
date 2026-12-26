# {
#   責務: [inventory: 名前付きセーブの所持品を検証し、入手と消費を保存へ調停します。ファイル操作はdataのInventoryStoreへ任せます]
#   フィールド: [
#     store: 所持品ストア（InventoryStore）
#     profile_name: セーブ名（String）
#     plain_item_ids: 装備でないと確かめられた道具ID（果物・薬・道具のカタログ）の一覧。空なら、読めない仲間がいる時はどの道具も売れません（Array）
#   ]
# }
# 設計書: docs/GDScript所持品設計.md
extends RefCounted

const Contract = preload("res://engine/inventory_contract.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")
const InventoryStore = preload("res://data/inventory_store.gd")
const ShopContract = preload("res://engine/shop_contract.gd")
const RequestContract = preload("res://engine/request_contract.gd")
const MonsterStore = preload("res://data/monster_store.gd")
const MonsterContract = preload("res://engine/monster_record_contract.gd")
const Ledger = preload("res://engine/equipment_ledger.gd")
var store: RefCounted
var profile_name: String
var plain_item_ids: Array = []


# {
#   責務: [_init: 保存先からInventoryStoreを作り、セーブ名を保持します]
#   処理: [1: 保存先をInventoryStoreへ渡し、セーブ名を保持します。ファイルは読みません]
#   引数: [
#     saves: field_save_store（RefCounted）
#     name: セーブ名（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _init(saves: RefCounted, name: String) -> void:
	store = InventoryStore.new(saves)
	profile_name = name


# {
#   責務: [load_items: セーブを確認して所持品を読み込みます。ファイルは作成も変更もしません]
#   処理: [
#     1: セーブ名を場所へ解決し、state.jsonの存在と形式を確認します
#     2: items/items.jsonを読み、欠落は初期値にせずmissing_itemsで返します
#     3: 所持品文書を検証します
#   ]
#   引数: []
#   戻り値: [result: 成功時はokとitemsとgoldとdocumentとdigest、失敗時はokとerrorとmessage（Dictionary）]
# }
func load_items() -> Dictionary:
	# 所持品はstate.jsonが正しいセーブにだけ属するため、先に状態を確認します。
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	var state: Dictionary = store.read_state(profile["path"])
	if not state["ok"]:
		return state
	var valid: Dictionary = SaveContract.validate_document(state["value"])
	if not valid["ok"]:
		return valid
	# 形式が正しいことが分かってから所持品ファイルを読みます。
	var read: Dictionary = store.read_items(profile["path"])
	if not read["ok"]:
		return read
	var checked: Dictionary = Contract.validate(read["value"])
	if not checked["ok"]:
		return checked
	return {
		"ok": true,
		"items": checked["document"]["items"],
		"gold": Contract.gold_of(checked["document"]),
		"document": checked["document"],
		"digest": read["digest"]
	}


# {
#   責務: [gain: アイテムを入手して保存します]
#   処理: [1: 所持品を読み込み、増やした文書を読込時のdigestを条件に保存します]
#   引数: [
#     item_id: アイテムID（String）
#     amount: 増やす数（Variant）
#   ]
#   戻り値: [result: 成功時はokとcountとitems、失敗時はokとerrorとmessage（Dictionary）]
# }
func gain(item_id: String, amount: Variant = 1) -> Dictionary:
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	return _commit(Contract.gain(loaded["document"], item_id, amount), loaded["digest"])


# {
#   責務: [gain_once: 一度きりのイベントとして、未取得の場合だけアイテムを入手し、取得済み記録と同じ保存で書きます]
#   処理: [
#     1: 所持品を読み込み、取得済み記録claimed_eventsにclaim_keyがあれば何も書かず取得済みとして返します
#     2: 未取得なら個数を増やし、claim_keyを取得済みに加えた文書を、読込時のdigestを条件に1回で保存します
#     3: 保存に失敗した場合は入手も記録も残しません
#   ]
#   引数: [
#     item_id: アイテムID（String）
#     amount: 増やす数（Variant）
#     claim_key: 取得済みを記録するキー。マップIDとイベントIDから作ります（String）
#   ]
#   戻り値: [result: 成功時はokとcountとitemsとclaimed（初回true、取得済みfalse）、失敗時はokとerrorとmessage（Dictionary）]
# }
func gain_once(item_id: String, amount: Variant, claim_key: String) -> Dictionary:
	if claim_key.is_empty():
		return {"ok": false, "error": "invalid_claim_key", "message": "取得済みの記録キーが空です。"}
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	var document: Dictionary = loaded["document"]
	var claimed: Dictionary = document.get("claimed_events", {})
	if claimed.has(claim_key):
		return {"ok": true, "claimed": false, "count": document["items"].get(item_id, 0), "items": document["items"]}
	var planned := Contract.gain(document, item_id, amount)
	if not planned["ok"]:
		return planned
	# 入手と取得済み記録を同じ文書へ入れ、片方だけが保存される状態を作りません。
	var updated: Dictionary = planned["document"]
	var next_claimed: Dictionary = updated.get("claimed_events", {})
	next_claimed[claim_key] = true
	updated["claimed_events"] = next_claimed
	var committed := _commit(planned, loaded["digest"])
	if committed["ok"]:
		committed["claimed"] = true
	return committed


# {
#   責務: [complete_request: 頼みごとを終えて、道具の減少・報酬・取得済みの記録を1回の保存でまとめて書きます。取得済みなら何も書きません]
#   処理: [
#     1: recordが真でclaim_keyが空なら拒否します
#     2: 所持品を読み込み、recordが真でclaimed_eventsにclaim_keyがあれば何も書かず取得済みとして返します
#     3: 未取得なら、RequestContract.completeで道具・報酬・記録を計算します。拒否なら何も書きません
#     4: 計算できたら、読込時のdigestを条件に1回だけ保存します。保存に失敗すれば何も変わりません
#   ]
#   引数: [
#     request: RequestContract.parseの成功結果（needs・items・goldを持つDictionary）
#     claim_key: 取得済みを記録するキー。「マップID/イベントID」（String）
#     record: 取得済みの確認と記録をするか。何度でも動く仕掛けはfalseにします（bool）
#   ]
#   戻り値: [result: 成功時はokとclaimed（初回true、取得済みfalse）・gained・gold_gained・gold・items、失敗時はokとerrorとmessage（Dictionary）]
# }
func complete_request(request: Dictionary, claim_key: String, record: bool = true) -> Dictionary:
	if record and claim_key.is_empty():
		return {"ok": false, "error": "invalid_claim_key", "message": "取得済みの記録キーが空です。"}
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	var document: Dictionary = loaded["document"]
	var claimed: Dictionary = document.get("claimed_events", {})
	if record and claimed.has(claim_key):
		return {
			"ok": true,
			"claimed": false,
			"gained": [],
			"gold_gained": 0,
			"gold": Contract.gold_of(document),
			"items": document["items"]
		}
	var planned := RequestContract.complete(document, request, claim_key, record)
	if not planned["ok"]:
		return planned
	# 道具の減少と報酬と取得済みの記録を、同じ文書として1回で保存します。
	var written := save_document(planned["document"], loaded["digest"])
	if not written["ok"]:
		return written
	return {
		"ok": true,
		"claimed": true,
		"gained": planned["gained"],
		"gold_gained": planned["gold_gained"],
		"gold": Contract.gold_of(planned["document"]),
		"items": planned["document"]["items"]
	}


# {
#   責務: [buy: 店の道具を1個買い、所持金の減少と道具の増加を1回の保存で反映します。拒否された時は何も書きません]
#   処理: [
#     1: 所持品を読み込みます
#     2: ShopContract.buyで所持金と道具を同時に計算し、拒否なら理由を返します
#     3: 計算できたら、読込時のdigestを条件に1回だけ保存します
#   ]
#   引数: [
#     shop: 店（shop_contract.shop_ofの{name, items}）（Dictionary）
#     item_id: 買う道具ID（String）
#   ]
#   戻り値: [result: 成功時はokとcountとgoldとitemsとprice、失敗時はokとerrorとmessage（Dictionary）]
# }
func buy(shop: Dictionary, item_id: String) -> Dictionary:
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	return _trade(ShopContract.buy(loaded["document"], shop, item_id), loaded["digest"])


# {
#   責務: [sell: 店で道具を1個売り、道具の減少と所持金の増加を1回の保存で反映します。拒否された時は何も書きません]
#   処理: [
#     1: 所持品を読み込みます
#     2: 装備中の分は売らないよう、付けている仲間の数を確かめます
#     3: ShopContract.sellで道具と所持金を同時に計算し、拒否なら理由を返します
#     4: 計算できたら、読込時のdigestを条件に1回だけ保存します
#   ]
#   引数: [
#     shop: 店（shop_contract.shop_ofの{name, items}）（Dictionary）
#     item_id: 売る道具ID（String）
#   ]
#   戻り値: [result: 成功時はokとcountとgoldとitemsとprice、失敗時はokとerrorとmessage（Dictionary）]
# }
func sell(shop: Dictionary, item_id: String) -> Dictionary:
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	var equipped := _equipped_block(item_id, int(loaded["items"].get(item_id, 0)))
	if not equipped["ok"]:
		return equipped
	return _trade(ShopContract.sell(loaded["document"], shop, item_id), loaded["digest"])


# {
#   責務: [worn_counts: 控えを含む保存済みの全個体から、装備IDごとに付けている仲間の数を数えます]
#   処理: [
#     1: セーブ名を場所へ解決し、個体フォルダを走査します
#     2: 読めない個体と形式が不正な個体はunreadableへ理由を残し、残りを数えます
#   ]
#   引数: []
#   戻り値: [result: 成功時はok・worn・unreadable、失敗時はok・error・message（Dictionary）]
# }
func worn_counts() -> Dictionary:
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	var documents: Dictionary = MonsterStore.new(profile["path"]).scan_documents()
	if not documents["ok"]:
		return documents
	var unreadable: Array = documents["warnings"].duplicate()
	var monsters: Array = []
	for entry: Dictionary in documents["entries"]:
		var valid: Dictionary = MonsterContract.validate_record(entry["monster"], entry["ai"], entry["folder_id"])
		if valid["ok"]:
			monsters.append(entry["monster"])
		else:
			unreadable.append(entry["folder_id"] + ": " + valid["message"])
	return {"ok": true, "worn": Ledger.worn_counts(monsters), "unreadable": unreadable}


# {
#   責務: [_equipped_block: 装備中の分を売らないための拒否を判定します]
#   処理: [
#     1: 装備中の数を読めなければ拒否します
#     2: 読めない個体があり、道具が装備でないと確かめられていなければ、数え漏れを避けて拒否します
#     3: 付けている仲間がいて空きが無ければ拒否します
#   ]
#   引数: [
#     item_id: 売る道具ID（String）
#     owned: 所持数（int）
#   ]
#   戻り値: [result: 売ってよければok、拒否ならok・error・message（Dictionary）]
# }
func _equipped_block(item_id: String, owned: int) -> Dictionary:
	var counted := worn_counts()
	if not counted["ok"]:
		return counted
	# 定義から消えた装備IDを装備でないとみなさないよう、確かめられた道具（カタログのID）以外は断ります。
	if not counted["unreadable"].is_empty() and item_id not in plain_item_ids:
		return {
			"ok": false, "error": "unreadable_monster", "message": "読めない仲間がいるため、装備中か確かめられません: " + str(counted["unreadable"][0])
		}
	var reason := Ledger.sale_reason(owned, int(counted["worn"].get(item_id, 0)))
	if not reason.is_empty():
		return {"ok": false, "error": "equipped", "message": reason}
	return {"ok": true}


# {
#   責務: [_trade: 店の取引の計算結果を保存し、呼出し側向けの結果にまとめます]
#   処理: [
#     1: 計算が失敗ならそのまま返します
#     2: 成功していれば、読込時のdigestを条件に保存します。保存に失敗すれば何も変えていません
#     3: 保存後の個数・所持金・所持品を返します
#   ]
#   引数: [
#     planned: ShopContractの結果（Dictionary）
#     digest: 読込時のdigest（String）
#   ]
#   戻り値: [result: 成功時はokとcountとgoldとitemsとprice、失敗時はokとerrorとmessage（Dictionary）]
# }
func _trade(planned: Dictionary, digest: String) -> Dictionary:
	if not planned["ok"]:
		return planned
	var written := save_document(planned["document"], digest)
	if not written["ok"]:
		return written
	return {
		"ok": true,
		"count": planned["count"],
		"gold": planned["gold"],
		"items": planned["document"]["items"],
		"price": planned["price"]
	}


# {
#   責務: [consume: アイテムを消費して保存します。不足時は何も書きません]
#   処理: [1: 所持品を読み込み、減らした文書を読込時のdigestを条件に保存します]
#   引数: [
#     item_id: アイテムID（String）
#     amount: 減らす数（Variant）
#   ]
#   戻り値: [result: 成功時はokとcountとitems、失敗時はokとerrorとmessage（Dictionary）]
# }
func consume(item_id: String, amount: Variant = 1) -> Dictionary:
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	return _commit(Contract.consume(loaded["document"], item_id, amount), loaded["digest"])


# {
#   責務: [save_document: 検証した所持品文書を、読込後に外部で変更されていない場合だけ置き換えます]
#   処理: [
#     1: 文書を検証します
#     2: セーブ名を場所へ解決します
#     3: ストアへ、読込時のdigestを条件に置換を依頼します
#   ]
#   引数: [
#     document: 保存する所持品文書（Dictionary）
#     expected_digest: 読込時のdigest（String）
#   ]
#   戻り値: [result: 成功時はokとpath、失敗時はokとerrorとmessage（Dictionary）]
# }
func save_document(document: Dictionary, expected_digest: String) -> Dictionary:
	# 壊れた文書を書かないよう、場所を解決する前に検証します。
	var checked: Dictionary = Contract.validate(document)
	if not checked["ok"]:
		return checked
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	return store.replace_items(profile["path"], checked["document"], expected_digest)


# {
#   責務: [_commit: 増減の計画を保存し、呼出し側向けの結果にまとめます]
#   処理: [
#     1: 計画が失敗ならそのまま返します
#     2: 成功していれば、読込時のdigestを条件に保存します
#     3: 保存後の所持数とアイテムを返します
#   ]
#   引数: [
#     planned: inventory_contractの結果（Dictionary）
#     digest: 読込時のdigest（String）
#   ]
#   戻り値: [result: 成功時はokとcountとitems、失敗時はokとerrorとmessage（Dictionary）]
# }
func _commit(planned: Dictionary, digest: String) -> Dictionary:
	if not planned["ok"]:
		return planned
	var written := save_document(planned["document"], digest)
	if not written["ok"]:
		return written
	return {"ok": true, "count": planned["count"], "items": planned["document"]["items"]}


# {
#   責務: [gain_rewards: 戦闘の勝利の戦利品（道具と所持金）を、1回の保存でまとめて入れます。何も増えない時は書きません]
#   処理: [
#     1: 所持品を1回読み込みます
#     2: 道具を1件ずつContract.gainへ順に適用し、契約で拒否された1件だけ飛ばします
#     3: 所持金が1以上なら、add_goldで上限までを加えます。失敗したら何も書きません
#     4: 増えたものが無ければ書かずに成功を返します。あれば読込時のdigestを条件に1回だけ保存します
#   ]
#   引数: [
#     gains: item_idとamountを持つ辞書の並び（Array）
#     gold: 入手する所持金（int）
#   ]
#   戻り値: [result: 成功時はokとgained（反映した道具の並び）とgold_gained（実際に増えた所持金）とgold（保存後の所持金）、失敗時はokとerrorとmessage（Dictionary）]
# }
func gain_rewards(gains: Array, gold: int) -> Dictionary:
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	var document: Dictionary = loaded["document"]
	var gained: Array = []
	for gain: Variant in gains:
		if not gain is Dictionary:
			continue
		# 1件が契約で拒否されても、ほかの道具は入れます。
		var planned: Dictionary = Contract.gain(document, str(gain.get("item_id", "")), gain.get("amount", 0))
		if not planned["ok"]:
			continue
		document = planned["document"]
		gained.append({"item_id": str(gain["item_id"]), "amount": int(gain["amount"])})
	var before := Contract.gold_of(document)
	if gold > 0:
		var with_gold: Dictionary = Contract.add_gold(document, gold)
		if not with_gold["ok"]:
			return with_gold
		document = with_gold["document"]
	var gold_gained := Contract.gold_of(document) - before
	# 増えるものが無い時は書きません。書込みが要らないことを成功として返します。
	if gained.is_empty() and gold_gained == 0:
		return {"ok": true, "gained": [], "gold_gained": 0, "gold": before}
	var written := save_document(document, loaded["digest"])
	if not written["ok"]:
		return written
	return {"ok": true, "gained": gained, "gold_gained": gold_gained, "gold": Contract.gold_of(document)}
