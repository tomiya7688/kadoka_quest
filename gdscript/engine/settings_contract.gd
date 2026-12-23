# {
#   責務: [settings_contract: 利用者設定の既定値・範囲検証・音量のdB変換を純粋な関数で提供します。入力は変更しません]
#   フィールド: [
#     VOLUME_MIN: 音量の最小値（int）
#     VOLUME_MAX: 音量の最大値（int）
#     SILENT_DB: 無音とみなすdB値（float）
#     SCREEN_MODES: 許可する画面の表示方式（Array）
#     DEFAULTS: 既定の音量と画面（Dictionary）。キー割当の既定は key_bindings.gd が持ちます
#   ]
# }
extends RefCounted
## 利用者設定の既定値・範囲検証・音量のdB変換。セーブの進行状態とは別の設定を扱う。

const KeyBindings = preload("res://engine/key_bindings.gd")
const VOLUME_MIN := 0
const VOLUME_MAX := 100
const SILENT_DB := -80.0
const SCREEN_MODES := ["window", "fullscreen"]
const DEFAULTS := {"volume": 100, "screen": "window"}


# {
#   責務: [defaults: 既定の設定を新しい辞書として返します。音量・画面・キー割当の既定を含みます]
#   処理: [
#     1: 音量と画面の既定値を複製し、キー割当の既定値を加えます
#   ]
#   引数: []
#   戻り値: [result: 既定の音量・画面・キー割当を持つ設定（Dictionary）]
# }
static func defaults() -> Dictionary:
	var result := DEFAULTS.duplicate(true)
	result["keys"] = KeyBindings.defaults()
	return result


# {
#   責務: [normalize: 読込んだ値を範囲内の設定へ正規化します。範囲外・型違いの値は既定値に戻します]
#   処理: [
#     1: 入力が辞書でなければ既定値を返します
#     2: 音量を整数0〜100として検査し、不正なら既定値にします
#     3: 画面を許可値として検査し、不正なら既定値にします
#     4: キー割当を key_bindings.gd で検査します。keys が無い以前の設定は既定のキーで読みます
#   ]
#   引数: [raw: 読込んだ値（Variant）]
#   戻り値: [result: 検証済みの音量・画面・キー割当を持つ設定（Dictionary）]
# }
static func normalize(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return defaults()
	var source: Dictionary = raw
	var volume := _volume_or_default(source.get("volume", DEFAULTS["volume"]))
	var screen: Variant = source.get("screen", DEFAULTS["screen"])
	if not screen is String or not SCREEN_MODES.has(screen):
		screen = DEFAULTS["screen"]
	# キーの不正は全体をキーの既定へ戻すだけで、音量と画面は保ちます。
	return {"volume": volume, "screen": screen, "keys": KeyBindings.normalize(source.get("keys", {}))}


# {
#   責務: [_volume_or_default: 音量の値を整数0〜100へ変換し、不正なら既定値を返します]
#   処理: [
#     1: 整数または整数値の浮動小数だけを受け付けます
#     2: 有限値かつ範囲内の場合だけ整数へ変換します
#     3: それ以外は既定の音量を返します
#   ]
#   引数: [value: 音量の値（Variant）]
#   戻り値: [result: 検証済みの音量（int）]
# }
static func _volume_or_default(value: Variant) -> int:
	# bool・文字列・配列などの型違いは既定値へ戻す。
	if value is int:
		var whole: int = value
		if whole >= VOLUME_MIN and whole <= VOLUME_MAX:
			return whole
	elif value is float:
		var number: float = value
		# 範囲外の値をint化する前に弾き、オーバーフローや小数の切り捨てを防ぐ。
		if is_finite(number) and number >= VOLUME_MIN and number <= VOLUME_MAX and number == floorf(number):
			return int(number)
	return DEFAULTS["volume"]


# {
#   責務: [volume_db: 音量の0〜100をバスのdB値へ変換します。0は無音、100は0dBです]
#   処理: [
#     1: 0以下は無音のdB値を返します
#     2: 100分率を線形の音量へ変換します
#     3: 線形の音量をdB値へ変換し、無音の下限で止めます
#   ]
#   引数: [volume: 音量（int）]
#   戻り値: [result: バスへ設定するdB値（float）]
# }
static func volume_db(volume: int) -> float:
	if volume <= VOLUME_MIN:
		return SILENT_DB
	var linear := float(mini(volume, VOLUME_MAX)) / float(VOLUME_MAX)
	return maxf(linear_to_db(linear), SILENT_DB)
