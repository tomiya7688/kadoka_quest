# {
#   責務: [settings_store: 利用者設定を設定専用ファイルへ読み書きし、音量の反映と画面（window・fullscreen）の反映を行います。セーブとは別ファイルです]
#   フィールド: [
#     SETTINGS_PATH: 設定ファイルの既定のパス（String）
#     SETTINGS_ENV: 保存先の絶対パスを指定する環境変数の名前（String）
#   ]
# }
extends RefCounted
## 利用者設定の読み書きと音量・画面の反映。進行状態のセーブ領域とは混ぜない。

const Documents = preload("res://data/json_documents.gd")
const Contract = preload("res://engine/settings_contract.gd")
const SETTINGS_PATH := "user://settings.json"
const SETTINGS_ENV := "KADOKA_GDSCRIPT_SETTINGS_PATH"


# {
#   責務: [configured_path: 設定の保存先を、環境変数KADOKA_GDSCRIPT_SETTINGS_PATHの絶対パスまたは既定のSETTINGS_PATHから選びます]
#   処理: [
#     1: 環境変数を読みます
#     2: 絶対パスならその値を返します。空や相対パスは既定のSETTINGS_PATHへ戻します（相対パスは作業フォルダに依存するため採りません）
#   ]
#   引数: []
#   戻り値: [result: 設定ファイルのパス（String）]
# }
static func configured_path() -> String:
	var configured := OS.get_environment(SETTINGS_ENV)
	return configured if configured.is_absolute_path() else SETTINGS_PATH


# {
#   責務: [load_settings: 設定ファイルを読み、範囲外や壊れた値を既定値へ戻して返します]
#   処理: [
#     1: 保存の途中で本体だけが消えた時は、書き終えた一時ファイルを戻します
#     2: 設定ファイルを読みます
#     3: 無い・読めない・壊れたJSONの場合は既定値を返します
#     4: 読めた値は正規化して返します
#   ]
#   引数: [path: 設定ファイルのパス（String）]
#   戻り値: [result: okと検証済みのsettings、失敗時はerror（Dictionary）]
# }
static func load_settings(path: String = SETTINGS_PATH) -> Dictionary:
	# 読む前に戻すことで、置き換えの途中で止まった設定も次の起動で読めるようにします。
	Documents.recover_interrupted(path)
	var result := Documents.read_object(path)
	if not result["ok"]:
		return {"ok": false, "error": result["error"], "settings": Contract.defaults()}
	return {"ok": true, "settings": Contract.normalize(result["value"])}


# {
#   責務: [save_settings: 設定を正規化してから途中書込みを防いで保存します]
#   処理: [
#     1: 入力を正規化します
#     2: 既存の書込み処理で一時ファイル経由に保存します
#   ]
#   引数: [
#     settings: 保存する設定（Dictionary）
#     path: 設定ファイルのパス（String）
#   ]
#   戻り値: [result: okと保存先、失敗時はerror（Dictionary）]
# }
static func save_settings(settings: Dictionary, path: String = SETTINGS_PATH) -> Dictionary:
	var normalized := Contract.normalize(settings)
	var result := Documents.write_atomic(path, normalized)
	if not result["ok"]:
		return {"ok": false, "error": result["error"]}
	return {"ok": true, "path": path}


# {
#   責務: [apply_master_volume: 設定の音量をマスターバスのdB値へ反映します]
#   処理: [
#     1: 入力を正規化して音量を取り出します
#     2: マスターバスの番号を求め、無ければ何もしません
#     3: 音量のdB値をバスへ設定します
#   ]
#   引数: [settings: 反映する設定（Dictionary）]
#   戻り値: [result: 反映できたか（bool）]
# }
static func apply_master_volume(settings: Dictionary) -> bool:
	var volume: int = Contract.normalize(settings)["volume"]
	var bus := AudioServer.get_bus_index("Master")
	if bus < 0:
		return false
	AudioServer.set_bus_volume_db(bus, Contract.volume_db(volume))
	return true


# {
#   責務: [apply_screen: 設定の画面（window・fullscreen）を表示へ反映します。既に同じ表示方式なら呼ばず、ヘッドレスでは反映せず理由を返します]
#   処理: [
#     1: 入力を正規化し、目標の表示方式を決めます
#     2: ヘッドレスの表示サーバーなら、反映せずに理由を記録します
#     3: 現在の表示方式が目標と同じなら、何もせず反映済みとします（全画面と排他全画面、窓と最大化は同じ扱いです）
#     4: 違う場合だけwindow_set_modeを呼び、反映後の表示方式が目標と同じかを確かめます
#   ]
#   引数: [settings: 反映する設定（Dictionary）]
#   戻り値: [result: requested（目標の表示方式、int）、called（window_set_modeを呼んだか、bool）、applied（反映後に目標と同じか、bool）、reason（反映しなかった理由、無ければ空文字、String）を持つDictionary]
# }
static func apply_screen(settings: Dictionary) -> Dictionary:
	var screen: String = Contract.normalize(settings)["screen"]
	var target := DisplayServer.WINDOW_MODE_FULLSCREEN if screen == "fullscreen" else DisplayServer.WINDOW_MODE_WINDOWED
	var result := {"requested": target, "called": false, "applied": false, "reason": ""}
	if DisplayServer.get_name() == "headless":
		# ヘッドレスは表示を持たないため、呼んでも反映されません。失敗ではなく理由として返します。
		result["reason"] = "headless"
		return result
	var current := DisplayServer.window_get_mode()
	if _same_mode(current, target):
		result["applied"] = true
		return result
	DisplayServer.window_set_mode(target)
	result["called"] = true
	result["applied"] = _same_mode(DisplayServer.window_get_mode(), target)
	return result


# {
#   責務: [_same_mode: 現在の表示方式が目標と同じ系統かを判定します]
#   処理: [
#     1: 全画面の目標には全画面と排他全画面を、窓の目標には窓と最大化を同じとみなします
#     2: それ以外は値の一致で判定します
#   ]
#   引数: [
#     current: 現在の表示方式（int）
#     target: 目標の表示方式（int）
#   ]
#   戻り値: [result: 同じ系統ならtrue（bool）]
# }
static func _same_mode(current: int, target: int) -> bool:
	if target == DisplayServer.WINDOW_MODE_FULLSCREEN:
		return current == DisplayServer.WINDOW_MODE_FULLSCREEN or current == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	return current == DisplayServer.WINDOW_MODE_WINDOWED or current == DisplayServer.WINDOW_MODE_MAXIMIZED
