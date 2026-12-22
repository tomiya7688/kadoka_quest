# {
#   責務: [save_check_contract: セーブの整合性検査で、読み込み済みの値から問題の一覧を作り、並べ替えと件数の集計を行う純粋な契約です。ファイルには触りません]
#   フィールド: []
# }
extends RefCounted
## セーブ整合性検査の純粋な契約。ファイルの読込・作成・変更・削除は行いません。

const Field = preload("res://engine/field_save_contract.gd")
const Inventory = preload("res://engine/inventory_contract.gd")
const Monster = preload("res://engine/monster_record_contract.gd")

const KIND_MISSING := "missing"
const KIND_CORRUPT := "corrupt"
const KIND_BROKEN_REFERENCE := "broken_reference"
const SEVERITY_ERROR := "error"
const SEVERITY_WARNING := "warning"
const STATE_PATH := "state.json"
const ITEMS_PATH := "items/items.json"
const MONSTERS_DIR := "monsters"
# 手持ちの枠数の上限です。party_selection.gd の start が受け付ける4枠と同じ値にします。
const MAX_PARTY_SLOTS := 4


# {
#   責務: [issue: 1件の問題を、検査結果の共通形式の辞書にします]
#   処理: [1: kind・severity・path・detailをそのまま持つ辞書を作ります]
#   引数: [
#     kind: 問題の種類（String）
#     severity: 重さ（String）
#     path: セーブのフォルダからの相対パス（String）
#     detail: 人が読む説明（String）
#   ]
#   戻り値: [result: kind・severity・path・detailを持つ辞書（Dictionary）]
# }
static func issue(kind: String, severity: String, path: String, detail: String) -> Dictionary:
	return {"kind": kind, "severity": severity, "path": path, "detail": detail}


# {
#   責務: [read_problem: ファイル読込の失敗を、欠落か破損かに分けた問題にします]
#   処理: [
#     1: 読込が成功していれば問題は無いので空配列を返します
#     2: 無い・所持品未作成の理由は missing に、それ以外（壊れたJSON・読めない・リンク）は corrupt のerrorにします
#   ]
#   引数: [
#     path: セーブのフォルダからの相対パス（String）
#     read: Documents.read_object 等の読込結果（Dictionary）
#     missing_severity: 欠落時の重さ（String）
#   ]
#   戻り値: [result: 問題を含む配列。問題が無ければ空配列（Array）]
# }
static func read_problem(path: String, read: Dictionary, missing_severity: String) -> Array:
	if read.get("ok", false):
		return []
	var error := str(read.get("error", ""))
	var message := str(read.get("message", "読込に失敗しました"))
	if error == "not_found" or error == "missing_items":
		return [issue(KIND_MISSING, missing_severity, path, "ファイルがありません")]
	return [issue(KIND_CORRUPT, SEVERITY_ERROR, path, message)]


# {
#   責務: [state_issues: state.jsonの形・現在地・手持ち・HP/MPの参照を検査し、問題の配列にします]
#   処理: [
#     1: 形（schema・map_id・座標・向き）が不正なら corrupt を1件だけ出し、以降の参照は検査しません
#     2: 現在地のマップが無ければ broken_reference（error）を出します
#     3: current_party が配列でなければ corrupt、5枠を超える時は corrupt（error）を1件出します。null は空き枠として読み飛ばし、文字列でない値・同じ個体が2回ある時は corrupt、個体フォルダが無ければ broken_reference（error）を出します
#     4: party_resources の個体フォルダが無い項目は、キー順に broken_reference（warning）を出します。辞書でない時は無視します（実行時と同じく全快扱い）
#   ]
#   引数: [
#     state: 読み込んだstate.jsonの辞書（Dictionary）
#     map_exists: 現在地のマップのデータがあるか（bool）
#     folder_ids: monsters/直下の個体フォルダ名の集合。値は常にtrue（Dictionary）
#   ]
#   戻り値: [result: 問題の配列（Array）]
# }
static func state_issues(state: Dictionary, map_exists: bool, folder_ids: Dictionary) -> Array:
	var document := Field.validate_document(state)
	if not document["ok"]:
		return [issue(KIND_CORRUPT, SEVERITY_ERROR, STATE_PATH, str(document.get("message", "形式が不正です")))]
	var issues: Array = []
	if not map_exists:
		issues.append(issue(KIND_BROKEN_REFERENCE, SEVERITY_ERROR, STATE_PATH, "現在地のマップのデータがありません: " + str(state["map_id"])))
	var party: Variant = state.get("current_party", [])
	if not party is Array:
		issues.append(issue(KIND_CORRUPT, SEVERITY_ERROR, STATE_PATH, "current_party が配列ではありません"))
	elif party.size() > MAX_PARTY_SLOTS:
		# 上限を超えると余分な枠が決められないので、ここで1件だけ出し、個別の枠は検査しません
		issues.append(
			issue(
				KIND_CORRUPT, SEVERITY_ERROR, STATE_PATH, "current_party は最大%d枠です（%d件ありました）" % [MAX_PARTY_SLOTS, party.size()]
			)
		)
	else:
		var seen: Dictionary = {}
		for index in party.size():
			var label := "current_party[%d]" % index
			var id: Variant = party[index]
			# 空き枠（null）は正常です。party_selection.gd と party_editor.gd が4枠まで null を補って保存します
			if id == null:
				continue
			if not id is String:
				issues.append(issue(KIND_CORRUPT, SEVERITY_ERROR, STATE_PATH, label + ": 個体IDが文字列ではありません"))
				continue
			if seen.has(id):
				issues.append(issue(KIND_CORRUPT, SEVERITY_ERROR, STATE_PATH, label + ": " + id + " が重複しています"))
				continue
			seen[id] = true
			if not folder_ids.has(id):
				issues.append(
					issue(KIND_BROKEN_REFERENCE, SEVERITY_ERROR, STATE_PATH, label + ": " + id + " が monsters にありません")
				)
	var resources: Variant = state.get(Field.RESOURCES_KEY, {})
	if resources is Dictionary:
		var keys: Array = resources.keys()
		keys.sort()
		for id: Variant in keys:
			if not folder_ids.has(str(id)):
				issues.append(
					issue(
						KIND_BROKEN_REFERENCE,
						SEVERITY_WARNING,
						STATE_PATH,
						Field.RESOURCES_KEY + "." + str(id) + ": " + str(id) + " が monsters にありません"
					)
				)
	return issues


# {
#   責務: [monster_issues: 1体の個体フォルダの monster.json・ai.json の欠落・破損・ID不一致と種族の参照を検査します]
#   処理: [
#     1: monster.json と ai.json のどちらかが無ければ missing、壊れていれば corrupt（error）を、ファイルごとに出します
#     2: 両方読めた時は個体の形式とフォルダ名との一致を検査します。不正で、個体側は正しくAI側だけが不正なら ai.json、それ以外は monster.json に corrupt を出します
#     3: 形式が正しい時に種族データが無ければ broken_reference（error）を出します。読めないファイルの原因は重ねて出しません
#   ]
#   引数: [
#     folder_id: 個体フォルダ名（String）
#     monster_read: monster.json の読込結果（Dictionary）
#     ai_read: ai.json の読込結果（Dictionary）
#     species_found: 種族データが読めたか（bool）。monster.json が読めた時だけ呼び出し側が確かめた値です
#   ]
#   戻り値: [result: 問題の配列（Array）]
# }
static func monster_issues(folder_id: String, monster_read: Dictionary, ai_read: Dictionary, species_found: bool) -> Array:
	var base := "monsters/" + folder_id + "/"
	var monster_path := base + "monster.json"
	var ai_path := base + "ai.json"
	var issues: Array = []
	issues.append_array(read_problem(monster_path, monster_read, SEVERITY_ERROR))
	issues.append_array(read_problem(ai_path, ai_read, SEVERITY_ERROR))
	if not issues.is_empty():
		return issues
	var validated := Monster.validate_record(monster_read["value"], ai_read["value"], folder_id)
	if not validated["ok"]:
		# validate_record が ai.json について見るのは schema_version だけです。aiを空にして個体側だけ検査し直します
		var monster_only := Monster.validate_record(monster_read["value"], {}, folder_id)
		if monster_only["ok"]:
			return [issue(KIND_CORRUPT, SEVERITY_ERROR, ai_path, str(validated.get("message", "AIの形式が不正です")))]
		return [issue(KIND_CORRUPT, SEVERITY_ERROR, monster_path, str(monster_only.get("message", "個体の形式が不正です")))]
	if not species_found:
		var species_id := str(monster_read["value"].get("species_id", ""))
		return [
			issue(
				KIND_BROKEN_REFERENCE, SEVERITY_ERROR, monster_path, "species_id: " + species_id + " の種族データが無いか、種族のidが一致しません"
			)
		]
	return []


# {
#   責務: [items_issues: items/items.jsonの形を検査し、形が正しい時だけ取得済みイベントの参照を検査します]
#   処理: [
#     1: 所持品の形（InventoryContract.validate）が不正なら corrupt（error）を1件だけ出し、参照の検査はしません
#     2: 形が正しければ claimed_events のキーごとに、マップとイベントの存在を検査します
#   ]
#   引数: [
#     document: 読み込んだitems.jsonの辞書（Dictionary）
#     maps: マップIDから、そのマップのイベントID集合への辞書。マップが無い時はキーが無い（Dictionary）
#   ]
#   戻り値: [result: 問題の配列（Array）]
# }
static func items_issues(document: Dictionary, maps: Dictionary) -> Array:
	var validated := Inventory.validate(document)
	if not validated["ok"]:
		return [issue(KIND_CORRUPT, SEVERITY_ERROR, ITEMS_PATH, str(validated.get("message", "所持品の形式が不正です")))]
	var claimed: Variant = document.get("claimed_events", {})
	var issues: Array = []
	if not claimed is Dictionary:
		return issues
	var keys: Array = claimed.keys()
	keys.sort()
	for key: Variant in keys:
		var text := str(key)
		var split := text.find("/")
		var map_id := text.left(split) if split >= 0 else ""
		var event_id := text.substr(split + 1) if split >= 0 else ""
		if split < 0 or not maps.has(map_id) or not maps[map_id].has(event_id):
			issues.append(
				issue(KIND_BROKEN_REFERENCE, SEVERITY_WARNING, ITEMS_PATH, "claimed_events." + text + ": マップまたはイベントがありません")
			)
	return issues


# {
#   責務: [sort_issues: 問題を path・kind・detail の順に並べ替えます（同じセーブなら同じ出力になるように）]
#   処理: [
#     1: 問題の配列の複製を作ります
#     2: issue_less で path、kind、detail を順に個別に比べて並べます
#   ]
#   引数: [issues: 問題の配列（Array）]
#   戻り値: [result: 並べ替えた問題の配列（Array）]
# }
static func sort_issues(issues: Array) -> Array:
	var sorted: Array = issues.duplicate()
	sorted.sort_custom(issue_less)
	return sorted


# {
#   責務: [issue_less: 2件の問題の順序を、path・kind・detail の順に1項目ずつ比べて決めます]
#   処理: [
#     1: path が違えば path の昇順を返します
#     2: path が同じで kind が違えば kind の昇順を返します
#     3: kind も同じなら detail の昇順を返します。全部同じなら false を返します
#   ]
#   引数: [
#     a: 比べる問題の1件目（Dictionary）
#     b: 比べる問題の2件目（Dictionary）
#   ]
#   戻り値: [result: aをbより前に置くならtrue（bool）]
# }
static func issue_less(a: Dictionary, b: Dictionary) -> bool:
	# 区切り文字で連結しない。値に区切りと同じ文字があると、項目ごとの比較と違う順になるため
	for key: String in ["path", "kind", "detail"]:
		var left := str(a[key])
		var right := str(b[key])
		if left != right:
			return left < right
	return false


# {
#   責務: [summarize: 問題の配列から、並べ替え・件数集計・ok判定をまとめた検査結果を作ります]
#   処理: [
#     1: 問題を並べ替え、severity ごとの件数を数えます
#     2: error が0件なら ok を true にします
#   ]
#   引数: [issues: 問題の配列（Array）]
#   戻り値: [result: ok・counts・issuesを持つ辞書（Dictionary）]
# }
static func summarize(issues: Array) -> Dictionary:
	var counts := {SEVERITY_ERROR: 0, SEVERITY_WARNING: 0}
	for item: Dictionary in issues:
		var severity := str(item["severity"])
		counts[severity] = int(counts.get(severity, 0)) + 1
	return {"ok": counts[SEVERITY_ERROR] == 0, "counts": counts, "issues": sort_issues(issues)}


# {
#   責務: [exit_code: 検査結果から、error の有無に応じた終了コードを決めます]
#   処理: [1: error が0件なら0、1件以上なら1を返します。セーブが無い等の2は呼び出し側が決めます]
#   引数: [summary: summarize の結果（Dictionary）]
#   戻り値: [result: 終了コード（int）]
# }
static func exit_code(summary: Dictionary) -> int:
	return 0 if summary["ok"] else 1
