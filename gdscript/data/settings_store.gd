# {
#   責務: [settings_store: 利用者設定を設定専用ファイルへ読み書きし、音量をマスターバスへ反映します。セーブとは別ファイルです]
#   フィールド: [
#     SETTINGS_PATH: 設定ファイルのパス（String）
#   ]
# }
extends RefCounted
## 利用者設定の読み書きと音量の反映。進行状態のセーブ領域とは混ぜない。

const Documents = preload("res://data/json_documents.gd")
const Contract = preload("res://engine/settings_contract.gd")
const SETTINGS_PATH := "user://settings.json"


# {
#   責務: [load_settings: 設定ファイルを読み、範囲外や壊れた値を既定値へ戻して返します]
#   処理: [
#     1: 設定ファイルを読みます
#     2: 無い・読めない・壊れたJSONの場合は既定値を返します
#     3: 読めた値は正規化して返します
#   ]
#   引数: [path: 設定ファイルのパス（String）]
#   戻り値: [result: okと検証済みのsettings、失敗時はerror（Dictionary）]
# }
static func load_settings(path: String = SETTINGS_PATH) -> Dictionary:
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
