# {
#   責務: [title_application: タイトル画面の選択を受け、セーブ名を保存先で検査してから、そのセーブ名のフィールド画面へ一度だけ切り替えます。利用者設定を起動時に読んで反映し、設定画面の開く・変える・保存・やめる・既定値を進めます]
#   フィールド: [
#     store: セーブ名の検査と保存済みセーブの列挙に使う保存先（RefCounted）
#     view: タイトル画面の表示部品（Control）
#     profile_names: 最後に列挙した保存済みセーブ名の一覧（Array）
#     field: 切替後のフィールド画面。切替前はnullで、二回目の切替要求を拒否する目印にもなります（Control）
#     recovery_candidate: 復旧の確認画面に出した候補のセーブ名とdigest。復旧の時に同じ記録か照合し、使い終わったら空にします（Dictionary）
#     settings_session: 設定の進行（読込・反映・変更・保存・取消・既定値）を担当するSettingsSession（RefCounted）
#     settings: 現在反映している利用者設定。settings_sessionの値への窓口です（Dictionary）
#     settings_snapshot: 設定画面を開いた時の設定。settings_sessionの控えへの窓口です（Dictionary）
#     settings_load_error: 設定の読込に失敗した理由。settings_sessionの値への窓口です（String）
#     last_screen_result: 最後に画面の反映を頼んだ結果。settings_sessionの値への窓口です（Dictionary）
#   ]
# }
extends Control

const SaveStore = preload("res://data/field_save_store.gd")
const SettingsStore = preload("res://data/settings_store.gd")
const SettingsSession = preload("res://application/settings_session.gd")
const PixelTheme = preload("res://ui/pixel_theme.gd")
const TitleView = preload("res://ui/title_view.gd")
const FieldScene = preload("res://scenes/field.tscn")
const Repository = preload("res://data/content_repository.gd")
const Images = preload("res://ui/content_images.gd")
# 背景に並べる種族です。左から、奥の主人公、ゴースト、スライム、かどかくん、まるちゃんの順に並べます。
const TITLE_SPECIES := ["hero", "ghost", "slime", "kadoka", "maru"]
var store: RefCounted
var view: Control
var profile_names: Array = []
var field: Control
var recovery_candidate: Dictionary = {}
var settings_session: SettingsSession = SettingsSession.new()
# 設定の値は設定の進行（settings_session）が持ち、以下は既存の検査と呼出元が読む同名の窓口です。
var settings: Dictionary:
	get:
		return settings_session.settings
	set(value):
		settings_session.settings = value
var settings_snapshot: Dictionary:
	get:
		return settings_session.snapshot
	set(value):
		settings_session.snapshot = value
var settings_load_error: String:
	get:
		return settings_session.load_error
	set(value):
		settings_session.load_error = value
var last_screen_result: Dictionary:
	get:
		return settings_session.last_screen_result
	set(value):
		settings_session.last_screen_result = value


# {
#   責務: [_ready: 設定を最初に反映し、自動実行用のセーブ名指定がある場合はフィールドへ直行し、ない場合はタイトル画面と保存済みセーブ一覧を表示します]
#   処理: [
#     1: 利用者設定を読んで音量と画面へ反映します（フィールドから始める場合も含め、どの経路よりも先に行います）
#     2: KADOKA_GDSCRIPT_SAVE_NAMEが設定されていれば、タイトルを表示せずにフィールドへ切り替えます
#     3: タイトル画面の作成と操作要求の接続を_build_viewへ委譲します
#     4: 環境変数が指す保存先からセーブ一覧を読み、画面へ反映します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	# 設定は、フィールドから始める場合も含めて、どの起動経路よりも先に読んで反映します。
	_load_and_apply_settings()
	# 全画面の決定・取消は起動時の一度だけ割り当てを補い、テーマ生成の副作用に依存しません。
	PixelTheme.ensure_gamepad_actions()
	# 既存の検査と自動実行は環境変数でセーブ名を固定するため、従来どおりフィールドから始めます。
	var configured_name := OS.get_environment("KADOKA_GDSCRIPT_SAVE_NAME")
	if not configured_name.is_empty():
		start_field.call_deferred(configured_name)
		return
	_build_view()
	store = SaveStore.new(SaveStore.configured_root())
	refresh_profiles()


# {
#   責務: [_load_and_apply_settings: 設定ファイルを読み、音量と画面を反映します。無いファイルは警告なし、読めないファイルは設定画面での知らせ用に理由を覚えます]
#   処理: [
#     1: 保存先を決めて設定を読みます。読込は既定値を含む設定を返すため、失敗時もそのまま使います
#     2: not_found以外の失敗だけ理由を覚えます
#     3: 読んだ設定を反映します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _load_and_apply_settings() -> void:
	# 保存と同じ保存先を使い、読む場所と書く場所がずれないようにします。読込と反映は設定の進行へ任せます。
	settings_session.load_and_apply(SettingsStore.configured_path())


# {
#   責務: [open_settings: 設定画面を開き、開いた時の設定を覚えて表示します。読めなかった設定は知らせを出します]
#   処理: [
#     1: フィールドへ切替済みなら何もしません
#     2: 現在の設定を取消用に複製します
#     3: 表示へ設定を反映し、読込失敗の知らせを出します。結果欄は空にします
#     4: 設定画面の枠を開きます
#   ]
#   引数: []
#   戻り値: [result: 設定画面を開いた場合はtrue（bool）]
# }
func open_settings() -> bool:
	if field != null:
		return false
	# 開いた時点の設定を取消用に控えます。編集中の値を書き換えても、やめるで元へ戻せるようにするためです。
	settings_session.begin()
	view.settings_view.show_settings(settings)
	# 壊れた設定で既定値を使っている時だけ知らせます。初回起動（ファイルが無い）は警告しません。
	view.settings_view.show_notice(settings_session.notice_text())
	view.settings_view.show_status("")
	view.open_page("settings")
	return true


# {
#   責務: [change_volume: 設定画面の音量の変更を、その場で反映します。保存はしません]
#   処理: [
#     1: 設定の複製の音量を書き換えます
#     2: 音量と画面を反映します
#   ]
#   引数: [volume: 新しい音量（0〜100の整数）]
#   戻り値: [result: なし]
# }
func change_volume(volume: int) -> void:
	# 音量の変更は反映だけ行い保存しません。
	settings_session.change_volume(volume)


# {
#   責務: [change_screen: 設定画面の画面の変更を、その場で反映します。保存はしません]
#   処理: [
#     1: 設定の複製の画面を書き換えます
#     2: 音量と画面を反映します
#   ]
#   引数: [screen: 新しい画面（window または fullscreen）]
#   戻り値: [result: なし]
# }
func change_screen(screen: String) -> void:
	# 画面の変更も反映だけ行い保存しません。
	settings_session.change_screen(screen)


# {
#   責務: [save_from_view: 設定を保存し、成功した時だけタイトルへ戻ります。失敗時は設定画面に残って理由を出します]
#   処理: [
#     1: 現在の設定を保存先へ書きます。途中で壊れないよう、既存の書込み処理を使います
#     2: 失敗したら理由を表示し、設定画面に残ります
#     3: 成功したら取消用の設定を更新し、読込失敗の知らせを消して、タイトルへ戻ります
#   ]
#   引数: []
#   戻り値: [result: 保存できた場合はtrue（bool）]
# }
func save_from_view() -> bool:
	if field != null:
		return false
	# 保存と控えの更新は設定の進行へ任せます。失敗時は設定と控えを変えません。
	var saved: Dictionary = settings_session.save(SettingsStore.configured_path())
	# 失敗時は画面の値を変えず、利用者が入力を直して再試行できるよう設定画面に残します。
	if not saved["ok"]:
		view.settings_view.show_status(str(saved["message"]))
		return false
	# 読込失敗の知らせは、正しい内容を保存して初めて消します。
	view.settings_view.show_notice("")
	view.open_page("home")
	return true


# {
#   責務: [cancel_settings: やめるの操作で、設定画面を開いた時の設定へ戻し、タイトルへ戻ります。ファイルには書きません]
#   処理: [
#     1: 開いた時の設定の複製を現在の設定にし、音量と画面を反映します
#     2: 表示の設定を戻してから、タイトルのホームを開きます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func cancel_settings() -> void:
	if field != null:
		return
	# 開いた時の設定へ戻すため、控えから復元して反映します。
	settings_session.cancel()
	# 画面の表示も戻し、フィールドの値とずれないようにします。
	view.settings_view.show_settings(settings)
	view.open_page("home")


# {
#   責務: [reset_settings: 既定の設定（音量100・ウィンドウ）へ戻して反映します。保存はしません]
#   処理: [
#     1: 既定値を現在の設定にします
#     2: 音量と画面を反映し、表示を既定値へ合わせます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func reset_settings() -> void:
	# 既定値は画面に反映するだけで保存しません。ファイルを変えるのは利用者が保存した時だけにするためです。
	settings_session.reset()
	view.settings_view.show_settings(settings)
	view.settings_view.show_status("")


# {
#   責務: [change_key: 設定画面でキーの割当を変え、結果（入れ替え・拒否の理由）を一覧に出します。保存はしません]
#   処理: [
#     1: フィールドへ切替済みなら何もしません
#     2: キー割当の変更と入れ替えを設定の進行へ任せます
#     3: 変更後の割当と結果の文を設定画面に出します
#   ]
#   引数: [
#     action: 割り当てる操作ID（String）
#     keycode: 押された物理キー（int）
#   ]
#   戻り値: [result: 割り当てた場合はtrue（bool）]
# }
func change_key(action: String, keycode: int) -> bool:
	if field != null:
		return false
	var result: Dictionary = settings_session.change_key(action, keycode)
	view.settings_view.show_keys_result(settings_session.keys(), str(result["message"]))
	return result["ok"]


# {
#   責務: [reset_keys: キーの割当を、はじめのキーへ戻して一覧に出します。保存はしません]
#   処理: [
#     1: フィールドへ切替済みなら何もしません
#     2: キー割当を既定へ戻す処理を設定の進行へ任せます
#     3: 既定の割当を一覧に出し、保存するまでファイルは変わらないことを知らせます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func reset_keys() -> void:
	if field != null:
		return
	settings_session.reset_keys()
	view.settings_view.show_keys_result(settings_session.keys(), "キーをはじめの割当に戻しました。保存するまでファイルは変わりません。")


# {
#   責務: [_title_images: タイトル画面の背景に使う種族の絵の窓口を、フィールドと同じ素材の場所の規則で作ります]
#   処理: [
#     1: 素材の基準ディレクトリをKADOKA_CONTENT_ROOT、無ければ実行中のプロジェクトの親から決めます
#     2: 種族の定義を読み、絵の窓口へ入れます。読めない種族は空の定義になり、背景で飛ばされます
#   ]
#   引数: []
#   戻り値: [result: 種族の定義を入れた絵の窓口（ContentImages）]
# }
func _title_images() -> RefCounted:
	var content_root := OS.get_environment("KADOKA_CONTENT_ROOT")
	if content_root.is_empty():
		content_root = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var repository := Repository.new(content_root)
	var images := Images.new(content_root)
	for species_id in TITLE_SPECIES:
		images.species[species_id] = repository.load_species(species_id)
	return images


# {
#   責務: [_build_view: 共通の白黒テーマでタイトル画面を作り、再開・新規開始・復旧・終了・設定の要求をこのアプリケーションへ接続します]
#   処理: [
#     1: ウィンドウの最小寸法と、ピクセルフォント・最近傍補間のテーマを設定します
#     2: タイトル画面を追加し、再開・新規開始・復旧・終了の要求と、設定画面の六つの要求を接続します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_view() -> void:
	# 起動直後の画面でも、整数倍率の基準画面よりウィンドウが小さくならないようにします。
	get_window().min_size = Vector2i(960, 540)
	theme = PixelTheme.create()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view = TitleView.new()
	# 背景の丘の絵は、フィールドと同じ種族の定義（repository）から読みます。絵が無くても画面は開きます。
	view.images = _title_images()
	add_child(view)
	view.continue_requested.connect(continue_game)
	view.new_requested.connect(start_new_game)
	view.recover_requested.connect(recover_game)
	view.quit_requested.connect(func(): get_tree().quit())
	view.settings_requested.connect(open_settings)
	view.settings_volume_changed.connect(change_volume)
	view.settings_screen_changed.connect(change_screen)
	view.settings_save_requested.connect(save_from_view)
	view.settings_cancel_requested.connect(cancel_settings)
	view.settings_reset_requested.connect(reset_settings)
	view.settings_key_assign_requested.connect(change_key)
	view.settings_keys_reset_requested.connect(reset_keys)


# {
#   責務: [refresh_profiles: 保存先から保存済みセーブ名を読み直し、タイトル画面の一覧と案内へ反映します]
#   処理: [
#     1: 保存先へセーブの列挙を要求します
#     2: 成功時は一覧を表示し、除外したフォルダがあれば件数を案内します。失敗時は空の一覧と理由を表示します
#   ]
#   引数: []
#   戻り値: [result: 列挙に成功した場合はtrue]
# }
func refresh_profiles() -> bool:
	var result: Dictionary = store.list_profiles()
	profile_names = result.get("names", []).duplicate() if result["ok"] else []
	view.show_profiles(profile_names)
	if not result["ok"]:
		view.show_message("セーブ一覧を読めません: " + str(result["message"]))
	elif not result["warnings"].is_empty():
		view.show_message("開けないセーブフォルダが%d件あります。一覧には表示しません。" % result["warnings"].size())
	return result["ok"]


# {
#   責務: [continue_game: 一覧で選ばれたセーブ名を保存先で再検査し、読めれば開き、壊れていれば復旧の確認か専用の案内を出します]
#   処理: [
#     1: 一覧に存在しリンク検査を通るセーブ名だけを受け付けます。拒否時は一覧を読み直してから理由を表示します
#     2: 受付時は本体を読み、成功ならフィールドへ切り替えます
#     3: 壊れていて直前の世代があれば、その名前とdigestを保持して復旧の確認を出し、無ければ戻せないことを案内します。その他の失敗は理由を表示します
#   ]
#   引数: [name: タイトル画面で選ばれたセーブ名]
#   戻り値: [result: フィールドへ切り替えた場合はtrue]
# }
func continue_game(name: String) -> bool:
	if field != null:
		return false
	# 一覧表示後にフォルダが消えたりリンクへ置き換わったりした場合も、開く直前に確認します。
	var profile: Dictionary = store.resolve_profile(name)
	if name not in profile_names or not profile["ok"]:
		# 一覧の読み直しは操作説明を表示し直すため、拒否理由はその後に表示します。
		refresh_profiles()
		view.show_message("この冒険は開けません: " + str(profile.get("message", "セーブが見つかりません。")))
		return false
	var loaded: Dictionary = store.load_profile(profile["name"])
	if loaded["ok"]:
		start_field(profile["name"])
		return true
	if loaded["error"] == "corrupt" and loaded.has("candidate"):
		# 確認画面に出した候補のdigestを持ち、復旧の時に同じ記録かを照合します。
		recovery_candidate = {"name": profile["name"], "digest": loaded["candidate"]["digest"]}
		view.show_recovery(profile["name"], _format_replaced_at(loaded["candidate"]["replaced_at"]))
		return false
	refresh_profiles()
	if loaded["error"] == "corrupt":
		view.show_message("この冒険は壊れていて、戻せる記録がありません。壊れたファイルは残してあります。")
	else:
		view.show_message("この冒険は開けません: " + str(loaded.get("message", "")))
	return false


# {
#   責務: [recover_game: 確認画面で見た記録と同じ記録を選んで復旧し、成功した時だけフィールドへ切り替えます]
#   処理: [
#     1: フィールドを開いていなければ、確認画面で保持したセーブ名とdigestを取り出して消します。名前が違えば空のdigestを使います
#     2: 保存先で復旧を実行します。成功したらフィールドへ切り替えます。失敗したら一覧へ戻し、理由を表示します
#   ]
#   引数: [name: 復旧の確認画面で選ばれたセーブ名（String）]
#   戻り値: [result: フィールドへ切り替えた場合はtrue]
# }
func recover_game(name: String) -> bool:
	if field != null:
		return false
	# 名前が一致しない時は空のdigestにして、どの記録とも一致させず拒否させます。
	var expected := str(recovery_candidate.get("digest", "")) if recovery_candidate.get("name", "") == name else ""
	recovery_candidate = {}
	var restored: Dictionary = store.restore_profile(name, expected)
	if restored["ok"]:
		start_field(name)
		return true
	refresh_profiles()
	view.open_page("profiles")
	view.show_message("この冒険は復旧できません: " + str(restored.get("message", "")))
	return false


# {
#   責務: [_format_replaced_at: 世代ファイルが次の保存で置き換わった時刻を、端末の現在の時差で「YYYY-MM-DD HH:MM（UTC+09:00）」の形に整えます。中身はこの時刻より前に保存されたものです]
#   処理: [1: 端末の時差（分）を取得し、_format_timeへ渡します]
#   引数: [unix_seconds: 置き換わった時刻のunix秒（int）]
#   戻り値: [result: 現地時刻と使った時差を並べた文字列（String）]
# }
func _format_replaced_at(unix_seconds: int) -> String:
	return _format_time(unix_seconds, int(Time.get_time_zone_from_system()["bias"]))


# {
#   責務: [_format_time: unix秒と時差（分）から、現地時刻「YYYY-MM-DD HH:MM」と時差「（UTC+09:00）」の文字列を作ります。端末の時差に依存しないため検査できます]
#   処理: [
#     1: 時差（分）を現地時刻の秒に加え、秒を省いて年月日と時分を作ります
#     2: 時差の符号と時・分を、UTC+HH:MM（負は-）の形にします。0は+00:00です
#   ]
#   引数: [
#     unix_seconds: 対象時刻のunix秒（int）
#     bias_minutes: UTCからの時差（分）。東が正です（int）
#   ]
#   戻り値: [result: 「YYYY-MM-DD HH:MM（UTC+09:00）」の形の文字列（String）]
# }
static func _format_time(unix_seconds: int, bias_minutes: int) -> String:
	var local_seconds := unix_seconds + bias_minutes * 60
	var local_text := Time.get_datetime_string_from_unix_time(local_seconds, true).left(16)
	var sign := "+" if bias_minutes >= 0 else "-"
	var absolute := absi(bias_minutes)
	return "%s（UTC%s%02d:%02d）" % [local_text, sign, absolute / 60, absolute % 60]


# {
#   責務: [start_new_game: 入力されたセーブ名を検査し、既存のセーブフォルダと重ならない場合だけ新しい冒険としてフィールドへ切り替えます]
#   処理: [
#     1: 保存先と同じ規則でセーブ名を検査し、40文字を超える名前を拒否します
#     2: 同じ名前のフォルダがある場合は、既存の個体や所持品を新しい冒険へ混ぜないよう拒否します
#     3: 新しいセーブ名でフィールドへ切り替えます。セーブフォルダは最初の保存時に作られます
#   ]
#   引数: [name: タイトル画面で入力されたセーブ名]
#   戻り値: [result: フィールドへ切り替えた場合はtrue]
# }
func start_new_game(name: String) -> bool:
	if field != null:
		return false
	var profile: Dictionary = store.resolve_profile(name)
	if not profile["ok"]:
		view.show_message(str(profile["message"]))
		return false
	# 保存先は40文字を超える名前を切り詰めるため、入力と異なる名前で始めないよう拒否します。
	if profile["name"] != name:
		view.show_message("セーブ名は40文字以内にしてください。")
		return false
	# state.jsonがないフォルダにも個体や所持品が残っている場合があり、Windowsでは大文字小文字違いも同じフォルダです。
	if DirAccess.dir_exists_absolute(profile["path"]):
		view.show_message("同じ名前のセーブフォルダがあります。「つづきから」で選ぶか、別の名前を入力してください。")
		return false
	start_field(profile["name"])
	return true


# {
#   責務: [start_field: 指定したセーブ名のフィールド画面を一度だけ作って現在の画面に設定し、タイトル画面を破棄します]
#   処理: [
#     1: すでに切り替えている場合は何もしません
#     2: フィールド画面を生成し、画面の準備前にセーブ名を渡します
#     3: SceneTreeの現在の画面をフィールドへ切り替え、タイトル画面を解放します
#   ]
#   引数: [name: フィールド画面が読み書きするセーブ名]
#   戻り値: [result: なし]
# }
func start_field(name: String) -> void:
	# 同じフレームにEnterとボタン押下が重なっても、フィールドを二つ作りません。
	if field != null:
		return
	# フィールドの_readyがセーブ名を使うため、ツリーへ追加する前に設定します。
	field = FieldScene.instantiate()
	field.profile_name = name
	get_tree().root.add_child(field)
	get_tree().current_scene = field
	queue_free()


# {
#   責務: [_input: タイトル画面のEscを表示部品へ渡し、セーブ一覧やセーブ名入力から最初の操作枠へ戻します]
#   処理: [1: 表示部品が処理したキーだけを消費済みにします]
#   引数: [event: 画面へ届いた入力]
#   戻り値: [result: なし]
# }
func _input(event: InputEvent) -> void:
	# ゲームパッドの取消は、既存のEscape処理へ同じ経路で渡します。
	event = PixelTheme.as_escape_key(event)
	if view != null and event is InputEventKey and view.handle_key(event):
		get_viewport().set_input_as_handled()
