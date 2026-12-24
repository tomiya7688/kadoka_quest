# {
#   責務: [run_title_probe: 専用の一時保存先で、タイトル画面のセーブ列挙・配置・フォーカス・セーブ名検査・フィールドへの切替を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明一覧]
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const TitleApplication = preload("res://application/title_application.gd")
const TitleScene = preload("res://scenes/title.tscn")
const TitleView = preload("res://ui/title_view.gd")
const TitleBackdrop = preload("res://ui/title_backdrop.gd")
const ContentImages = preload("res://ui/content_images.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: タイトル検査をSceneTreeの初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: コマンドライン引数の検査区分に応じて、タイトル画面からの再開または新規開始までを検証して結果を出力します]
#   処理: [
#     1: 保存先の列挙と、保存先がない場合の空一覧を確認します
#     2: タイトル画面を起動し、配置・フォーカス・Escとセーブ名の拒否を確認します
#     3: 検査区分continueは既存セーブで再開し、newは新しいセーブ名で開始して、フィールドへの切替を確認します
#     4: 失敗一覧をBase64のJSONとして出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	var arguments := OS.get_cmdline_user_args()
	var mode: String = arguments[0] if arguments.size() == 1 else ""
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")
	# 復旧の検査は専用のセーブ群を使うため、一覧の固定件数を前提にする検査は行いません。
	if mode == "recover":
		await _run_recovery(save_root)
		return
	if mode == "stale":
		await _run_stale(save_root)
		return
	if mode == "scene":
		await _run_scene()
		return
	if mode == "noart":
		await _run_noart()
		return
	_check_store(save_root)
	var title = TitleScene.instantiate()
	root.add_child(title)
	current_scene = title
	await process_frame
	await process_frame
	var view: Control = title.view
	_check(view != null, "セーブ名の環境変数がない起動ではタイトル画面を表示")
	if view == null:
		_finish()
		return
	_check_layout(view)
	await _check_navigation(view)
	_check_rejections(title)
	# 一回の起動で切り替えられるのは一度だけのため、再開と新規開始は別の起動で確認します。
	var started := false
	var expected_name := ""
	if mode == "continue":
		expected_name = "alpha"
		started = title.continue_game(expected_name)
	elif mode == "new":
		expected_name = "新しい冒険"
		started = title.start_new_game(expected_name)
	else:
		_check(false, "検査区分continueまたはnewを指定")
	_check(started, "タイトル画面から%sでフィールドへ切替" % mode)
	# 同じフレームのEnterとボタン押下の重複を想定し、二回目の切替要求を拒否することを確認します。
	_check(not title.continue_game("alpha") and not title.start_new_game("別の冒険"), "切替後の二回目の要求を拒否")
	await process_frame
	await process_frame
	var field_count := 0
	for child in root.get_children():
		if child.name.begins_with("FieldApplication"):
			field_count += 1
	_check(field_count == 1, "フィールド画面は一つだけ")
	var field: Node = current_scene
	_check(field != null and field.name == "FieldApplication", "現在の画面がフィールド画面")
	_check(field != null and field.get("profile_name") == expected_name, "フィールドへ選んだセーブ名を渡す")
	_check(not is_instance_valid(title), "切替後にタイトル画面を解放")
	_finish()


# {
#   責務: [_check_store: 保存先の列挙が開けるセーブだけを自然順で返し、保存先がない場合は空の成功になることを確認します]
#   処理: [
#     1: 試験用に作られた保存先を列挙し、名前・順序・警告件数を確認します
#     2: 存在しない保存先の列挙が空の成功であることを確認します
#   ]
#   引数: [save_root: Pythonテストが作った専用の一時保存先の絶対パス]
#   戻り値: [result: なし]
# }
func _check_store(save_root: String) -> void:
	var listed: Dictionary = SaveStore.new(save_root).list_profiles()
	_check(listed["ok"], "保存先の列挙が成功")
	# ドットで始まるセーブはLinux/macOSで隠しフォルダになりますが、作成できるため一覧にも含めます。
	_check(
		listed.get("names", []) == [".adventure", "alpha", "冒険2", "冒険10"],
		"state.jsonのあるセーブだけを、隠しフォルダも含めて自然順で列挙: %s" % str(listed.get("names"))
	)
	_check(listed.get("warnings", []).size() == 1, "40文字を超えるフォルダ名を警告へ残す")
	var missing: Dictionary = SaveStore.new(save_root.path_join("missing_root")).list_profiles()
	_check(missing["ok"] and missing["names"].is_empty(), "保存先がない初回起動は空の一覧")


# {
#   責務: [_check_layout: ゲーム名・操作枠・結果欄が960×540の画面内にあり、共通の白黒テーマを使うことを確認します]
#   処理: [1: 各部品の画面上の矩形と、ゲーム名の文字サイズ・テーマのフォント設定を確認します]
#   引数: [view: タイトル画面の表示部品]
#   戻り値: [result: なし]
# }
func _check_layout(view: Control) -> void:
	var screen := Rect2(Vector2.ZERO, Vector2(960, 540))
	for part: Control in [view.logo, view.home, view.message]:
		_check(screen.encloses(part.get_global_rect()), "%sが960×540の画面内" % part.get_class())
	_check(not view.logo.get_global_rect().intersects(view.home.get_global_rect()), "ゲーム名と操作枠が重ならない")
	_check(view.logo.get_theme_font_size("font_size") == 48, "ゲーム名は16pxの3倍の48px")
	_check(view.get_theme_default_font().antialiasing == TextServer.FONT_ANTIALIASING_NONE, "タイトル画面も平滑化なしのピクセルフォント")
	_check(view.home.visible and not view.profiles.visible and not view.new_game.visible, "起動時は最初の操作枠だけを表示")


# {
#   責務: [_check_navigation: セーブの有無に応じた最初のフォーカス・一覧の内容・Escでの戻りを確認します]
#   処理: [
#     1: セーブがある場合はつづきからへフォーカスし、一覧に列挙順で表示することを確認します
#     2: セーブ一覧でEscを押すと最初の操作枠へ戻ることを確認します
#     3: セーブがない一覧ではつづきからを無効にし、はじめからへフォーカスすることを確認してから元へ戻します
#   ]
#   引数: [view: タイトル画面の表示部品]
#   戻り値: [result: なし]
# }
func _check_navigation(view: Control) -> void:
	await process_frame
	_check(view.continue_button.has_focus(), "セーブがある場合はつづきからを最初に選択")
	_check(view.profile_list.item_count == 4 and view.profile_list.get_item_text(3) == "冒険10", "セーブ一覧を列挙順で表示")
	view.open_page("profiles")
	await process_frame
	_check(view.profiles.visible and view.profile_list.has_focus(), "つづきからでセーブ一覧へフォーカス")
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.physical_keycode = KEY_ESCAPE
	_check(view.handle_key(escape) and view.home.visible, "セーブ一覧のEscで最初の操作枠へ戻る")
	_check(not view.handle_key(escape), "最初の操作枠のEscはタイトル画面で消費しない")
	var names: Array = []
	for index in view.profile_list.item_count:
		names.append(view.profile_list.get_item_text(index))
	view.show_profiles([])
	view.open_page("home")
	await process_frame
	_check(view.continue_button.disabled and view.new_button.has_focus(), "セーブがない場合ははじめからを最初に選択")
	view.show_profiles(names)


# {
#   責務: [_check_rejections: 不正・重複・存在しないセーブ名を、フィールドへ切り替えずに理由付きで拒否することを確認します]
#   処理: [1: 前後の空白・40文字超・既存セーブ名での新規開始と、一覧にないセーブでの再開を要求し、拒否と案内を確認します]
#   引数: [title: タイトル画面のアプリケーション]
#   戻り値: [result: なし]
# }
func _check_rejections(title: Control) -> void:
	for name in [" alpha", "", "a/b", "あ".repeat(41)]:
		_check(not title.start_new_game(name), "不正なセーブ名「%s」を拒否" % name)
	_check(not title.start_new_game("alpha") and title.view.message.text.contains("同じ名前"), "既存セーブ名での新規開始を拒否")
	# state.jsonのないフォルダにも個体などが残る場合があるため、新しい冒険へ取り込まず拒否します。
	_check(not title.start_new_game("フォルダだけ"), "state.jsonのない既存フォルダ名での新規開始を拒否")
	_check(not title.continue_game("missing"), "一覧にないセーブでの再開を拒否")
	_check(title.view.message.text.begins_with("この冒険は開けません"), "再開の拒否理由を一覧の読み直し後も表示")
	_check(title.field == null, "拒否した要求ではフィールドを作らない")


# {
#   責務: [_run_recovery: 壊れたセーブの復旧を、候補のない破損・確認ページのEsc/もどる・再開の順に実Godotで検証します]
#   処理: [
#     1: タイトル画面を起動し、一覧を開いて候補のない破損セーブを選び、専用の文とタイトルへの残留を確認します
#     2: 直前の記録がある破損セーブの確認ページを確認し、Escともどるではstate.jsonを作らず一覧へ戻ることを確認します
#     3: 確認ページの再開ボタンで復旧し、フィールドへ切り替わり本体が直前の記録になることを確認します
#     4: 失敗一覧を出力して終了します
#   ]
#   引数: [save_root: Pythonテストが作った専用の一時保存先の絶対パス（String）]
#   戻り値: [result: なし]
# }
func _run_recovery(save_root: String) -> void:
	_check_time_format()
	var title = TitleScene.instantiate()
	root.add_child(title)
	current_scene = title
	await process_frame
	await process_frame
	var view: Control = title.view
	_check(view != null, "復旧の検査でタイトル画面を表示")
	if view == null:
		_finish()
		return
	_check_layout(view)
	var broken_path := save_root.path_join("候補なし").path_join("state.json")
	view.open_page("profiles")
	_check(not title.continue_game("候補なし"), "候補のない破損セーブは開かない")
	_check(view.message.text.begins_with("この冒険は壊れていて、戻せる記録がありません"), "候補のない破損は専用の文を表示")
	_check(not FileAccess.file_exists(broken_path) and FileAccess.file_exists(broken_path + ".broken"), "候補のない破損は本体を退避のみ")
	view.open_page("profiles")
	var state_path := save_root.path_join("復旧する").path_join("state.json")
	_check(not title.continue_game("復旧する") and view.page == "recovery", "直前の記録がある破損は復旧の確認ページを出す")
	_check(view.recovery.visible and not view.profiles.visible, "確認ページだけを表示")
	_check(view.recovery_text.text.contains("2026-01-02 03:04"), "置き換わった日時を端末の現地時刻で表示")
	_check(view.recovery_text.text.contains("より前に保存した記録から再開できます"), "確認ページは日時より前の記録だと説明")
	_check(view.recovery_text.text.contains("所持品と仲間の記録は、今のままです"), "戻る範囲を確認ページに表示")
	await process_frame
	_check(view.recovery_back.has_focus(), "確認ページの最初のフォーカスはもどる")
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.physical_keycode = KEY_ESCAPE
	_check(view.handle_key(escape) and view.profiles.visible and not view.recovery.visible, "確認ページのEscで一覧へ戻る")
	_check(not FileAccess.file_exists(state_path), "Escでは本体を書き戻さない")
	_check(not title.continue_game("復旧する") and view.recovery.visible, "一覧から再び確認ページを出す")
	view.recovery_back.pressed.emit()
	await process_frame
	_check(view.profiles.visible and not view.recovery.visible, "もどるで一覧へ戻る")
	_check(not FileAccess.file_exists(state_path), "もどるでは本体を書き戻さない")
	_check(not title.continue_game("復旧する") and view.recovery.visible, "もどる後にもう一度確認ページを出す")
	view.recover_button.pressed.emit()
	await process_frame
	await process_frame
	var field: Node = current_scene
	_check(field != null and field.name == "FieldApplication", "復旧後は現在の画面がフィールド")
	_check(field != null and field.get("profile_name") == "復旧する", "復旧したセーブ名でフィールドを開く")
	var restored: Variant = JSON.parse_string(FileAccess.get_file_as_string(state_path))
	_check(restored is Dictionary and restored.get("marker") == 2, "本体が直前の世代の内容になる")
	_finish()


# {
#   責務: [_check_time_format: 確認画面の日時を、端末の時差に依存せず「現地時刻（UTC±HH:MM）」の形で整えることを検査します]
#   処理: [
#     1: 2026-01-01 00:00 UTCを、時差540・-210・0・-300分で整えた結果が期待どおりかを確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_time_format() -> void:
	var base := 1767225600
	_check(TitleApplication._format_time(base, 540) == "2026-01-01 09:00（UTC+09:00）", "時差+9時間を+09:00で表示")
	_check(TitleApplication._format_time(base, -210) == "2025-12-31 20:30（UTC-03:30）", "負の時差を-03:30で表示")
	_check(TitleApplication._format_time(base, 0) == "2026-01-01 00:00（UTC+00:00）", "時差0を+00:00で表示")
	_check(TitleApplication._format_time(base, -300) == "2025-12-31 19:00（UTC-05:00）", "時差-5時間を-05:00で表示")


# {
#   責務: [_run_stale: 確認後に直前の記録が変わった時は復旧を拒否し、選び直すと残っている記録で復旧できることを実Godotで検証します]
#   処理: [
#     1: 直前の記録がある破損セーブの確認ページを出し、その後に直前の世代を消します
#     2: 復旧を押すと本体を作らず一覧へ戻り、変わったことを表示することを確認します
#     3: 選び直すと残っている世代で復旧し、フィールドへ切り替わることを確認します
#   ]
#   引数: [save_root: Pythonテストが作った専用の一時保存先の絶対パス（String）]
#   戻り値: [result: なし]
# }
func _run_stale(save_root: String) -> void:
	var title = TitleScene.instantiate()
	root.add_child(title)
	current_scene = title
	await process_frame
	await process_frame
	var view: Control = title.view
	_check(view != null, "確認の変化の検査でタイトル画面を表示")
	if view == null:
		_finish()
		return
	var profile_path := save_root.path_join("復旧する")
	var state_path := profile_path.path_join("state.json")
	view.open_page("profiles")
	_check(not title.continue_game("復旧する") and view.page == "recovery", "直前の記録がある破損は確認ページを出す")
	# 確認の後に直前の世代が消えた状況を再現します。
	DirAccess.remove_absolute(profile_path.path_join("backups").path_join("state.1.json"))
	view.recover_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not FileAccess.file_exists(state_path), "確認した記録が変わった時は本体を作らない")
	_check(view.profiles.visible and view.message.text.contains("確認した記録が変わりました"), "一覧へ戻り、記録が変わったことを表示")
	_check(not title.continue_game("復旧する") and view.page == "recovery", "選び直すと残っている世代を確認ページに出す")
	view.recover_button.pressed.emit()
	await process_frame
	await process_frame
	var field: Node = current_scene
	_check(field != null and field.name == "FieldApplication", "選び直した記録で復旧しフィールドを開く")
	var restored: Variant = JSON.parse_string(FileAccess.get_file_as_string(state_path))
	_check(restored is Dictionary and restored.get("marker") == 1, "本体が残っていた世代の内容になる")
	_finish()


# {
#   責務: [_run_scene: 背景が操作を奪わず五つの種族を描くこと、各操作枠のパネルが960×540の画面内に収まることを実Godotで検査します]
#   処理: [
#     1: タイトル画面を起動し、背景が最初の子で、クリックとフォーカスを受け取らず、絵の読めた五つの種族を描くことを確認します
#     2: 背景の上でクリックしても、フォーカスの位置が変わらないことを確認します
#     3: ホーム・セーブ一覧・セーブ名入力・復旧・設定を順に開き、各パネルが画面内に収まることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run_scene() -> void:
	var title = TitleScene.instantiate()
	root.add_child(title)
	current_scene = title
	await process_frame
	await process_frame
	var view: Control = title.view
	_check(view != null, "背景の検査でタイトル画面を表示")
	if view == null:
		_finish()
		return
	var backdrop: Control = view.get_child(0)
	_check(backdrop != null and backdrop.get_script() == TitleBackdrop, "背景を全面の最初の子に置く")
	_check(
		backdrop.mouse_filter == Control.MOUSE_FILTER_IGNORE and backdrop.focus_mode == Control.FOCUS_NONE,
		"背景はクリックとフォーカスを受け取らない"
	)
	_check(
		backdrop.drawn_species == ["hero", "ghost", "slime", "kadoka", "maru"],
		"絵が読めた五つの種族を描く: %s" % str(backdrop.drawn_species)
	)
	# 足元は丘の上端の高さに揃い（奥の丘の主人公は354px、手前の丘の仲間は450px）、主人公はパネルの左端（x=220）に掛かりません。
	var feet := {}
	for sprite: Dictionary in backdrop.sprites:
		feet[sprite["id"]] = sprite["dest"].end.y
		if sprite["id"] == "hero":
			_check(sprite["dest"].end.x <= 220.0, "主人公の絵はパネルの左端（x=220）に掛からない")
	_check(
		feet == {"hero": 354.0, "ghost": 450.0, "slime": 450.0, "kadoka": 450.0, "maru": 450.0}, "足元が丘の上端に揃う: %s" % str(feet)
	)
	await process_frame
	var focus_before: Control = view.get_viewport().gui_get_focus_owner()
	_check(focus_before != null, "タイトル画面の最初の操作へフォーカスがある")
	# 背景だけの場所（結果欄より上の左端）を押し、フォーカスが動かないことを確認します。
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(30, 500)
	press.global_position = press.position
	view.get_viewport().push_input(press)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	view.get_viewport().push_input(release)
	await process_frame
	_check(view.get_viewport().gui_get_focus_owner() == focus_before, "背景の上のクリックでフォーカスが移らない")
	var screen := Rect2(Vector2.ZERO, Vector2(960, 540))
	view.show_recovery("テストのセーブ", "2026-01-02 03:04（UTC+00:00）")
	var pages := [
		["home", view.home],
		["profiles", view.profiles],
		["new", view.new_game],
		["recovery", view.recovery],
		["settings", view.settings_panel],
	]
	for entry in pages:
		view.open_page(entry[0])
		await process_frame
		await process_frame
		var panel: Control = entry[1]
		_check(
			panel.visible and screen.encloses(panel.get_global_rect()),
			"%sの操作枠が960×540の画面内に収まる: %s" % [entry[0], str(panel.get_global_rect())]
		)
	view.open_page("home")
	_finish()


# {
#   責務: [_run_noart: 種族の絵が一つも読めない時もタイトル画面が開き、背景を描かずに操作できることを実Godotで検査します]
#   処理: [
#     1: 存在しない素材の場所を指す絵の窓口でタイトル画面の部品を作り、描いた種族が0であることを確認します
#     2: はじめからで入力へ進み、Escで最初の操作枠へ戻ること、設定でもEscを受け付けることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run_noart() -> void:
	var images: RefCounted = ContentImages.new("res://missing_art_root_for_probe")
	# 定義はあるが絵のファイルがない種族も、描かずに飛ばされることを確認します。
	images.species = {"ghost": {"field_sprite_path": "characters/ghost/field.png"}}
	var view: Control = TitleView.new()
	view.images = images
	root.add_child(view)
	await process_frame
	await process_frame
	var backdrop: Control = view.get_child(0)
	_check(backdrop.drawn_species.is_empty(), "絵が無い時は種族を描かない")
	_check(view.home.visible, "絵が無くても最初の操作枠を表示")
	view.show_profiles([])
	view.new_button.pressed.emit()
	await process_frame
	_check(view.new_game.visible and view.page == "new", "絵が無くてもはじめからの入力へ進める")
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.physical_keycode = KEY_ESCAPE
	_check(view.handle_key(escape) and view.home.visible, "絵が無くてもEscで最初の操作枠へ戻る")
	view.open_page("settings")
	await process_frame
	_check(view.handle_key(escape), "絵が無くても設定でEscを受け付ける")
	_finish()


# {
#   責務: [_finish: 失敗一覧を検査結果として出力し、失敗の有無を終了コードへ反映します]
#   処理: [1: 結果をBase64のJSONで出力して終了します]
#   引数: []
#   戻り値: [result: なし]
# }
func _finish() -> void:
	print(
		"KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"ok": failures.is_empty(), "failures": failures}))
	)
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 失敗した期待動作だけを検査結果へ記録します]
#   処理: [1: 偽の条件に対応する説明を失敗一覧へ追加します]
#   引数: [
#     condition: 期待動作が成立したか
#     description: 成立すべき操作と表示の説明
#   ]
#   戻り値: [result: なし]
# }
func _check(condition: bool, description: String) -> void:
	if not condition:
		failures.append(description)
