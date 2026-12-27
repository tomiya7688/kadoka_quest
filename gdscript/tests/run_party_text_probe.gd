# {
#   責務: [run_party_text_probe: party_text.gd の選択結果を実Godotで検証し、結果を1行で返します]
#   フィールド: []
# }
extends SceneTree

const PartyText = preload("res://engine/party_text.gd")


# {
#   責務: [_initialize: 要求ファイルの検査項目を順に実行し、選ばれた文を結果として出力します]
#   処理: [
#     1: 要求ファイル（JSON）を読み、cases の各項目について PartyText.select を呼びます
#     2: 結果の一覧をbase64のJSON行にして標準出力へ出し、終了コード0で終えます
#   ]
#   引数: []
#   戻り値: [result: なし。結果は標準出力の KADOKA_PARTY_TEXT_RESULT= 行で返します]
# }
func _initialize() -> void:
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var results: Array = []
	# 検査項目ごとに、編成の種族と message イベントを渡して選ばれた文を集めます。
	for case: Dictionary in request["cases"]:
		results.append(PartyText.select(case["event"], case["species_ids"]))
	print("KADOKA_PARTY_TEXT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)
