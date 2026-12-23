# {
#   責務: [settings_session: 利用者設定の読込・反映・変更・保存・取消・既定値の進行を、画面に依存せずに一箇所にまとめます。タイトルとゲーム中の設定画面の両方から使います]
#   フィールド: [
#     settings: 現在反映している利用者設定（音量と画面）。保存するまではファイルに書きません（Dictionary）
#     snapshot: 設定画面を開いた時の設定。やめる時にこの値へ戻します（Dictionary）
#     load_error: 設定の読込に失敗した理由。無い（初回）時は空で、壊れた時などは画面で知らせます（String）
#     last_screen_result: 最後に画面の反映を頼んだ結果。ヘッドレスでは反映されないため、理由を検査で確かめるのに使います（Dictionary）
#     applied: 最後に実際に反映した利用者設定。タイトルとゲーム中の画面で共有する静的な値で、設定画面を開く時に読み直す前の値として使います（Dictionary）
#   ]
# }
extends RefCounted
## 設定画面の進行（画面に依存しない）。表示の更新や知らせの表示は呼出元の画面が行います。

const SettingsStore = preload("res://data/settings_store.gd")
const SettingsContract = preload("res://engine/settings_contract.gd")
const KeyBindings = preload("res://engine/key_bindings.gd")
const LOAD_NOTICE := "設定を読めなかったため、はじめの設定を使っています"
var settings: Dictionary = SettingsContract.defaults()
var snapshot: Dictionary = {}
var load_error := ""
var last_screen_result: Dictionary = {}
# タイトルとゲーム中の画面は別々のセッションを持つため、反映済みの設定はプロセス内で共有します。
static var applied: Dictionary = {}


# {
#   責務: [load_and_apply: 設定ファイルを読み、音量と画面を反映します。無いファイルは警告なし、読めないファイルは知らせ用に理由を覚えます]
#   処理: [
#     1: 設定を読みます。読込は既定値を含む設定を返すため、失敗時もそのまま使います
#     2: not_found以外の失敗だけ理由を覚えます。初回起動（not_found）は警告にしません
#     3: 読んだ設定を反映します
#   ]
#   引数: [path: 設定ファイルの保存先（String）]
#   戻り値: [result: なし（void）]
# }
func load_and_apply(path: String) -> void:
	var loaded: Dictionary = SettingsStore.load_settings(path)
	settings = loaded["settings"]
	# 初回起動（ファイルが無い）は警告にせず、壊れている・読めない場合だけ画面で知らせます。
	load_error = "" if loaded["ok"] or loaded["error"] == "not_found" else str(loaded["error"])
	apply()


# {
#   責務: [apply: 現在の設定の音量と画面を、音声と表示へ反映します。ファイルには書きません]
#   処理: [
#     1: 音量をマスターバスへ反映します
#     2: 画面の反映を頼み、結果を覚えます（反映できない環境の理由を検査で確かめるため）
#     3: 反映した設定を覚えます。設定画面を開く時に、読み直す前の反映済みの値を取るためです
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func apply() -> void:
	SettingsStore.apply_master_volume(settings)
	last_screen_result = SettingsStore.apply_screen(settings)
	applied = settings.duplicate(true)


# {
#   責務: [begin: 設定画面を開いた時点の設定を取消用に控えます。読み直す前の設定が渡された時は、それを戻り先にします]
#   処理: [
#     1: 引数の設定が空でなければ、その複製を控えへ入れます。壊れた設定の読み直しで既定値になる前の値へ戻すためです
#     2: 引数が空なら、現在の設定を複製して控えへ入れます。以後の編集で控えが変わらないようにするためです
#   ]
#   引数: [before: 開く前に反映していた設定。空なら現在の設定を使います（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func begin(before: Dictionary = {}) -> void:
	var source: Dictionary = before if not before.is_empty() else settings
	snapshot = source.duplicate(true)


# {
#   責務: [notice_text: 読込に失敗して既定値を使っている時だけ、設定画面に出す知らせの文を返します]
#   処理: [1: 読込失敗の理由が空なら空文字を返し、あれば知らせの文を返します]
#   引数: []
#   戻り値: [result: 知らせの文。出さない時は空文字（String）]
# }
func notice_text() -> String:
	return LOAD_NOTICE if not load_error.is_empty() else ""


# {
#   責務: [change_volume: 音量の変更を反映します。保存はしません]
#   処理: [
#     1: 設定の複製の音量を書き換えます。控えを書き換えないよう複製してから変えます
#     2: 音量と画面を反映します
#   ]
#   引数: [volume: 新しい音量（0〜100の整数）]
#   戻り値: [result: なし（void）]
# }
func change_volume(volume: int) -> void:
	settings = settings.duplicate(true)
	settings["volume"] = volume
	apply()


# {
#   責務: [change_screen: 画面の変更を反映します。保存はしません]
#   処理: [
#     1: 設定の複製の画面を書き換えます。控えを書き換えないよう複製してから変えます
#     2: 音量と画面を反映します
#   ]
#   引数: [screen: 新しい画面（window または fullscreen）]
#   戻り値: [result: なし（void）]
# }
func change_screen(screen: String) -> void:
	settings = settings.duplicate(true)
	settings["screen"] = screen
	apply()


# {
#   責務: [save: 現在の設定を保存先へ書きます。成功した時だけ取消用の控えと読込失敗の知らせを更新し、失敗時は設定を変えずに利用者向けの理由を返します]
#   処理: [
#     1: 現在の設定を既存の書込み処理で保存します。途中で壊れたファイルを残さないためです
#     2: 失敗したら、保存先のパスを含まない理由の文を作って返します。設定と控えは変えません
#     3: 成功したら控えを今の設定で更新し、読込失敗の理由を消します
#   ]
#   引数: [path: 設定ファイルの保存先（String）]
#   戻り値: [result: ok（保存できたか、bool）とmessage（失敗時の理由の文、成功時は空文字、String）を持つDictionary]
# }
func save(path: String) -> Dictionary:
	var saved: Dictionary = SettingsStore.save_settings(settings, path)
	if not saved["ok"]:
		return {"ok": false, "message": "設定を保存できません。" + save_reason(str(saved["error"]))}
	snapshot = settings.duplicate(true)
	load_error = ""
	return {"ok": true, "message": ""}


# {
#   責務: [save_reason: 保存の失敗の種類を、利用者へ見せる日本語の理由にします。保存先のパスは含めません]
#   処理: [
#     1: 書けなかった場合は、保存先に書けないことを示します
#     2: 置き換えに失敗した場合は、前の設定が残っていることを示します
#     3: それ以外は一般的な理由を示します
#   ]
#   引数: [error: 保存処理が返した失敗の種類（String）]
#   戻り値: [result: 利用者へ表示する理由（String）]
# }
static func save_reason(error: String) -> String:
	match error:
		"write_failed":
			return "保存先のフォルダに書き込めません。"
		"replace_failed":
			return "前の設定は残しています。"
	return "時間をおいてもう一度試してください。"


# {
#   責務: [cancel: 設定画面を開いた時の設定へ戻し、音量と画面を反映します。ファイルには書きません]
#   処理: [
#     1: 控えを複製して現在の設定にします。複製するのは、以後の変更で控えを汚さないためです
#     2: 音量と画面を反映します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func cancel() -> void:
	settings = snapshot.duplicate(true)
	apply()


# {
#   責務: [reset: 既定の音量（100）と画面（ウィンドウ）へ戻して反映します。キー割当は変えません（キーは「キーをはじめに戻す」で別に戻すため）。保存はしません]
#   処理: [
#     1: 既定の音量と画面を、現在の設定の複製へ入れます。キー割当はそのまま残します
#     2: 音量と画面を反映します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func reset() -> void:
	var defaults := SettingsContract.defaults()
	settings = settings.duplicate(true)
	settings["volume"] = defaults["volume"]
	settings["screen"] = defaults["screen"]
	apply()


# {
#   責務: [keys: 現在の設定のキー割当を複製して返します。表示や画面の操作へ渡すための窓口です]
#   処理: [
#     1: 現在の設定からキー割当を取り出し、複製して返します
#   ]
#   引数: []
#   戻り値: [result: 操作IDからキー名への辞書（Dictionary）]
# }
func keys() -> Dictionary:
	return settings["keys"].duplicate(true)


# {
#   責務: [change_key: 操作に新しいキーを割り当てます。使えないキーは拒否し、重なる時は入れ替えます。保存はしません]
#   処理: [
#     1: キー割当の検査と入れ替えを key_bindings.gd へ任せます
#     2: 成功した時だけ、設定の複製のキー割当を置き換えて反映します
#     3: 結果（成否・入れ替えた相手・説明の文）を呼出元へ返します
#   ]
#   引数: [
#     action: 割り当てる操作ID（String）
#     keycode: 押された物理キー（int）
#   ]
#   戻り値: [result: ok（成功したか、bool）、swapped（入れ替えた相手の操作ID、String）、message（利用者へ見せる文、String）を持つDictionary]
# }
func change_key(action: String, keycode: int) -> Dictionary:
	var assigned: Dictionary = KeyBindings.assign(settings["keys"], action, keycode)
	if assigned["ok"]:
		settings = settings.duplicate(true)
		settings["keys"] = assigned["bindings"]
		apply()
	return {"ok": assigned["ok"], "swapped": assigned["swapped"], "message": assigned["message"]}


# {
#   責務: [reset_keys: キー割当を、はじめのキーへ戻して反映します。音量と画面は変えず、保存もしません]
#   処理: [
#     1: 設定の複製のキー割当を既定値にします
#     2: 反映します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func reset_keys() -> void:
	settings = settings.duplicate(true)
	settings["keys"] = KeyBindings.defaults()
	apply()
