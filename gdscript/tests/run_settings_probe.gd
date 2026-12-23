# {
#   責務: [run_settings_probe: 設定の既定値・範囲検証・壊れたJSON・保存と読込の往復・音量のdB変換を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧（PackedStringArray）]
# }
extends SceneTree

const KeyBindings = preload("res://engine/key_bindings.gd")
const Contract = preload("res://engine/settings_contract.gd")
const SettingsStore = preload("res://data/settings_store.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 検査専用ディレクトリで設定の各期待動作を確認し、結果をBase64のJSONで出力します]
#   処理: [
#     1: 既定値と範囲外・型違いの正規化を確認します
#     2: 音量のdB変換（0は無音、100は0dB）を確認します
#     3: 無いファイル・壊れたJSONで既定値が返ることを確認します
#     4: 保存と読込の往復と、保存時の正規化を確認します
#     5: マスターバスへの反映を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.size() != 1:
		push_error("検査専用ディレクトリを1つ渡してください")
		quit(1)
		return
	var directory: String = user_args[0]
	_check_defaults_and_normalize()
	_check_volume_db()
	_check_unreadable_files(directory)
	_check_round_trip(directory)
	_check_apply_master_volume()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_SETTINGS_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_check_defaults_and_normalize: 既定値と範囲外・型違いの既定値化を確認します]
#   処理: [
#     1: 既定値が音量100と窓表示であることを確認します
#     2: 範囲外・型違い・未知の画面が既定値へ戻ることを確認します
#     3: 正しい値は変わらず、欠けた項目だけ既定値になることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_defaults_and_normalize() -> void:
	var defaults := Contract.defaults()
	_check(defaults == {"volume": 100, "screen": "window", "keys": KeyBindings.defaults()}, "既定値は音量100と窓表示: " + str(defaults))
	_check(Contract.normalize([1, 2]) == defaults, "配列は既定値へ戻る")
	_check(Contract.normalize(null) == defaults, "nullは既定値へ戻る")
	_check(Contract.normalize({"volume": 101, "screen": "window"})["volume"] == 100, "101は既定値100へ戻る")
	_check(Contract.normalize({"volume": -1, "screen": "window"})["volume"] == 100, "-1は既定値100へ戻る")
	_check(Contract.normalize({"volume": "50", "screen": "window"})["volume"] == 100, "文字列の音量は既定値へ戻る")
	_check(Contract.normalize({"volume": true, "screen": "window"})["volume"] == 100, "真偽値の音量は既定値へ戻る")
	_check(Contract.normalize({"volume": 50.5, "screen": "window"})["volume"] == 100, "小数の音量は既定値へ戻る")
	_check(Contract.normalize({"volume": 50.0, "screen": "window"})["volume"] == 50, "整数値の浮動小数は音量50になる")
	_check(Contract.normalize({"volume": 0, "screen": "window"})["volume"] == 0, "音量0は保持される")
	_check(Contract.normalize({"volume": 100, "screen": "window"})["volume"] == 100, "音量100は保持される")
	_check(Contract.normalize({"volume": 1e300, "screen": "window"})["volume"] == 100, "巨大な音量は既定値へ戻る")
	_check(Contract.normalize({"volume": 30, "screen": "borderless"})["screen"] == "window", "未知の画面は窓表示へ戻る")
	_check(Contract.normalize({"volume": 30, "screen": 1})["screen"] == "window", "型違いの画面は窓表示へ戻る")
	_check(
		(
			Contract.normalize({"volume": 30, "screen": "fullscreen"})
			== {"volume": 30, "screen": "fullscreen", "keys": KeyBindings.defaults()}
		),
		"正しい値は変わらない"
	)
	_check(
		(
			Contract.normalize({"screen": "fullscreen"})
			== {"volume": 100, "screen": "fullscreen", "keys": KeyBindings.defaults()}
		),
		"欠けた音量は既定値になる"
	)


# {
#   責務: [_check_volume_db: 音量のdB変換の端と中間値を確認します]
#   処理: [
#     1: 0が無音のdB値であることを確認します
#     2: 100が0dBであることを確認します
#     3: 50が0dBより小さく無音より大きいことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_volume_db() -> void:
	_check(Contract.volume_db(0) == Contract.SILENT_DB, "音量0は無音")
	_check(is_equal_approx(Contract.volume_db(100), 0.0), "音量100は0dB")
	var middle := Contract.volume_db(50)
	_check(middle < 0.0 and middle > Contract.SILENT_DB, "音量50は0dBより小さく無音より大きい: " + str(middle))


# {
#   責務: [_check_unreadable_files: 無いファイルと壊れたJSONで既定値が返ることを確認します]
#   処理: [
#     1: 無いファイルでokがfalseと既定値になることを確認します
#     2: 壊れたJSONでokがfalseと既定値になることを確認します
#   ]
#   引数: [directory: 検査専用ディレクトリ（String）]
#   戻り値: [result: なし（void）]
# }
func _check_unreadable_files(directory: String) -> void:
	var missing := SettingsStore.load_settings(directory.path_join("missing_settings.json"))
	_check(not missing["ok"] and missing["settings"] == Contract.defaults(), "無いファイルは既定値")
	var broken_path := directory.path_join("broken_settings.json")
	var file := FileAccess.open(broken_path, FileAccess.WRITE)
	if file == null:
		failures.append("壊れたJSONの検査ファイルを作成できません")
		return
	file.store_string("{ broken")
	file.close()
	var broken := SettingsStore.load_settings(broken_path)
	_check(not broken["ok"] and broken["settings"] == Contract.defaults(), "壊れたJSONは既定値")


# {
#   責務: [_check_round_trip: 保存と読込の往復で値が変わらず、保存時に正規化されることを確認します]
#   処理: [
#     1: 正しい設定を保存して読み直し、同じ値になることを確認します
#     2: 範囲外の値を保存すると既定値に正規化されて書かれることを確認します
#   ]
#   引数: [directory: 検査専用ディレクトリ（String）]
#   戻り値: [result: なし（void）]
# }
func _check_round_trip(directory: String) -> void:
	var path := directory.path_join("round_trip_settings.json")
	var saved := SettingsStore.save_settings({"volume": 30, "screen": "fullscreen"}, path)
	_check(saved["ok"], "正しい設定を保存できる: " + str(saved))
	var loaded := SettingsStore.load_settings(path)
	_check(
		loaded["ok"] and loaded["settings"] == {"volume": 30, "screen": "fullscreen", "keys": KeyBindings.defaults()},
		"保存と読込の往復で値が変わらない"
	)
	var clamped_path := directory.path_join("clamped_settings.json")
	SettingsStore.save_settings({"volume": 999, "screen": "bad"}, clamped_path)
	var clamped := SettingsStore.load_settings(clamped_path)
	_check(clamped["ok"] and clamped["settings"] == Contract.defaults(), "保存時の範囲外は既定値へ正規化される")


# {
#   責務: [_check_apply_master_volume: 音量0で無音、100で0dBがマスターバスへ反映されることを確認します]
#   処理: [
#     1: 音量0を反映して、バスのdB値が無音になることを確認します
#     2: 音量100を反映して、バスのdB値が0になることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_apply_master_volume() -> void:
	var bus := AudioServer.get_bus_index("Master")
	_check(bus >= 0, "Masterバスが存在する")
	if bus < 0:
		return
	_check(SettingsStore.apply_master_volume({"volume": 0, "screen": "window"}), "音量0を反映できる")
	_check(AudioServer.get_bus_volume_db(bus) <= Contract.SILENT_DB + 0.001, "音量0はバスを無音にする")
	_check(SettingsStore.apply_master_volume({"volume": 100, "screen": "window"}), "音量100を反映できる")
	_check(is_equal_approx(AudioServer.get_bus_volume_db(bus), 0.0), "音量100はバスを0dBにする")
