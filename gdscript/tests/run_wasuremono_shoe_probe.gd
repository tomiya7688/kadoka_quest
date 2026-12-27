# {
#   責務: [run_wasuremono_shoe_probe: 忘れもの原っぱの靴を、実際の探索画面から調べて、編成の種族で文が変わることを確かめます]
#   フィールド: []
# }
extends SceneTree


# {
#   責務: [_initialize: 要求の検査項目ごとに、編成を置き換えて靴の前で調べ、表示された文を集めます]
#   処理: [
#     1: 要求ファイルを読み、探索画面を1回だけ作ります
#     2: 各項目で、編成の種族を記録に入れてから地図を開き、靴の北の道（7,5）から北向きで調べます
#     3: 調べた結果を探索画面の入口（session.interact）から _handle_interaction へ渡し、表示された文を集めます
#     4: 集めた文を base64 のJSON行にして標準出力へ出し、終了コード0で終えます
#   ]
#   引数: []
#   戻り値: [result: なし。結果は標準出力の KADOKA_WASUREMONO_SHOE_RESULT= 行で返します]
# }
func _initialize() -> void:
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	root.size = Vector2i(960, 540)
	var scene = load("res://scenes/field.tscn").instantiate()
	root.add_child(scene)
	scene.set_process(false)
	await process_frame
	var results: Array = []
	for case: Dictionary in request["cases"]:
		scene.open_map("wasuremono_field", {"x": 7, "y": 5, "direction": "back"})
		# 編成は探索画面が保存済みの記録から読む場所に入れます。実際の _party_records の経路を通ります。
		scene.owned_snapshot = {"records": {}, "warnings": [], "party": _party(case["species_ids"])}
		scene._handle_interaction(scene.session.interact())
		results.append(scene.status.text)
	print("KADOKA_WASUREMONO_SHOE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)


# {
#   責務: [_party: 種族IDの一覧を、探索画面の編成記録（record.monster と record.ai）の形にして返します]
#   処理: [1: 種族IDごとに monster.species_id を持つ記録を作って並べます]
#   引数: [species_ids: 種族IDの配列（Array）]
#   戻り値: [result: 編成の記録の配列（Array）]
# }
func _party(species_ids: Array) -> Array:
	var party: Array = []
	for species_id: String in species_ids:
		party.append({"record": {"monster": {"id": species_id, "species_id": species_id, "name": species_id}, "ai": {}}})
	return party
