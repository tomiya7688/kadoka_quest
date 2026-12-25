# {
#   責務: [run_save_fault_probe: 保存の途中で止まった状態からの再開、強制終了後の読込、復旧から続行までの通しを、実Godotで検査します]
#   フィールド: [
#     failures: 失敗した期待動作の説明一覧（PackedStringArray）
#   ]
# }
extends SceneTree
## 保存の中断・強制終了・復旧後の通し検査用probe。セーブは検査が渡した一時保存先だけに書きます。

const SaveStore = preload("res://data/field_save_store.gd")
const InventoryStore = preload("res://data/inventory_store.gd")
const SettingsStore = preload("res://data/settings_store.gd")
const Documents = preload("res://data/json_documents.gd")
const TitleScene = preload("res://scenes/title.tscn")
const RESULT_PREFIX := "KADOKA_FAULT_RESULT="
# 歩くときに試す方向です。最初に動けた方向を使います。
const DIRECTIONS := [[1, 0], [-1, 0], [0, 1], [0, -1]]
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体をSceneTreeの初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 検査区分と要求ファイルを読み、区分に応じた検査を実行します]
#   処理: [
#     1: 引数は「区分 要求JSONのパス」の順で受け取り、足りなければ失敗にします
#     2: 区分ごとの検査へ振り分けます。未知の区分は失敗にします
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 2:
		_check(false, "引数は区分と要求JSONのパスの2つ")
		_finish()
		return
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(arguments[1]))
	match arguments[0]:
		"build":
			_build(request)
		"states":
			_states(request)
		"writer":
			_writer(request)
		"verify":
			_verify(request)
		"list":
			_list(request)
		"refuse":
			_refuse(request)
		"docs":
			_docs(request)
		"restore":
			_restore(request)
		"blocked":
			await _blocked(request)
		"walk":
			await _walk(request)
		"continue":
			await _continue(request, false)
		"recover":
			await _continue(request, true)
		_:
			_check(false, "未知の検査区分: " + arguments[0])
			_finish()


# {
#   責務: [_value: 番号つきの保存内容を作ります]
#   処理: [1: schema_versionと番号を持つ辞書を返します。未知キーは許容される形式です]
#   引数: [number: 番号（int）]
#   戻り値: [result: 保存する内容（Dictionary）]
# }
func _value(number: int) -> Dictionary:
	return {"schema_version": 1, "seq": number}


# {
#   責務: [_build: save_profileを3回実行して、中断の状態を組み立てる元になるファイルを作ります]
#   処理: [
#     1: 番号1から3まで、読込で得たdigestを渡して順に保存します
#     2: 各保存の成否を検査結果へ残します
#   ]
#   引数: [request: save_rootとnameを持つ要求（Dictionary）]
#   戻り値: [result: なし（_finishで結果を出力します）]
# }
func _build(request: Dictionary) -> void:
	var store := SaveStore.new(request["save_root"])
	var name: String = request["name"]
	for number in [1, 2, 3]:
		var loaded := store.load_profile(name)
		var digest := str(loaded.get("digest", ""))
		var written := store.save_profile(name, _value(number), digest, {})
		_check(written["ok"], "番号%dの保存が成功: %s" % [number, str(written.get("error", ""))])
	_finish()


# {
#   責務: [_states: 中断の状態を置いたセーブを新しいプロセスで読み、保存前か保存後の内容で再開して次の保存もできることを検査します]
#   処理: [
#     1: 各セーブの一覧への出方（listedの指定がある時）を、読込の前に確認します
#     2: 各セーブを読み、期待した番号の内容であることを確認します。before が負の時は、本体が無く読めない（not_found）ことを期待します
#     3: 番号4を保存し、成功したうえで読み直して4になることを確認します
#   ]
#   引数: [request: save_rootとcases（name・before・listedの任意指定）を持つ要求（Dictionary）]
#   戻り値: [result: なし（_finishで結果を出力します）]
# }
func _states(request: Dictionary) -> void:
	var store := SaveStore.new(request["save_root"])
	for case_item: Dictionary in request["cases"]:
		var name: String = case_item["name"]
		var expected := int(case_item["before"])
		var listed: bool = name in store.list_profiles()["names"]
		_check(listed == bool(case_item.get("listed", true)), "%s: 一覧に出るかが期待と違う（実際%s）" % [name, str(listed)])
		var loaded := store.load_profile(name)
		if expected < 0:
			_check(
				not loaded["ok"] and loaded["error"] == "not_found",
				"%s: 本体が無く読めない（not_found）が期待（実際%s）" % [name, str(loaded.get("error", ""))]
			)
		else:
			var seen := int(loaded["value"]["seq"]) if loaded["ok"] else -1
			_check(loaded["ok"] and seen == expected, "%s: 読込が期待の番号%dではない（実際%d）" % [name, expected, seen])
		var digest := str(loaded.get("digest", ""))
		var written := store.save_profile(name, _value(4), digest, {})
		_check(written["ok"], "%s: 次の保存が成功: %s" % [name, str(written.get("error", ""))])
		var after := store.load_profile(name)
		var after_seq := int(after["value"]["seq"]) if after["ok"] else -1
		_check(after_seq == 4, "%s: 次の保存の後に読むと4（実際%d）" % [name, after_seq])
	_finish()


# {
#   責務: [_writer: 番号つきの内容を保存し続けます。開始と完了を進捗ファイルへ1行ずつflushして書き、強制終了されるまで動きます]
#   処理: [
#     1: 番号1からlimitまで、読込でdigestを得てからsave_profileを呼びます
#     2: 保存の前にSTART、成功後にDONEを進捗ファイルへ書きます。標準出力は文字の単位で遅れるため、強制終了の合図には使いません
#     3: 失敗時はFAILを標準出力へ出して終了コード1で止まります
#   ]
#   引数: [request: save_root・name・limit・progressを持つ要求（Dictionary）]
#   戻り値: [result: なし（上限まで保存できた時だけ終了コード0で止まります）]
# }
func _writer(request: Dictionary) -> void:
	var store := SaveStore.new(request["save_root"])
	var name: String = request["name"]
	# 進捗は1行ごとにflushして、強制終了の直前まで読めるようにします。
	var progress := FileAccess.open(str(request["progress"]), FileAccess.WRITE)
	if progress == null:
		print("FAIL progress")
		quit(1)
		return
	for number in range(1, int(request["limit"]) + 1):
		var loaded := store.load_profile(name)
		if not loaded["ok"] and loaded["error"] != "not_found":
			print("FAIL load %s" % loaded["error"])
			quit(1)
			return
		var digest := str(loaded.get("digest", ""))
		progress.store_line("START %d" % number)
		progress.flush()
		var written := store.save_profile(name, _value(number), digest, {})
		if not written["ok"]:
			print("FAIL save %s" % written["error"])
			quit(1)
			return
		progress.store_line("DONE %d" % number)
		progress.flush()
	quit(0)


# {
#   責務: [_verify: 強制終了の後に新しいプロセスで読み、読めた番号を記録してから次の保存ができることを検査します]
#   処理: [
#     1: 読込の成否と番号を記録します
#     2: next_seqを保存し、成功したうえで読み直して同じ番号になることを確認します
#   ]
#   引数: [request: save_root・name・next_seqを持つ要求（Dictionary）]
#   戻り値: [result: なし（_finishで結果を出力します）]
# }
func _verify(request: Dictionary) -> void:
	var store := SaveStore.new(request["save_root"])
	var name: String = request["name"]
	var next_seq := int(request["next_seq"])
	var loaded := store.load_profile(name)
	# 最初の保存の途中で止まった時は本体がまだ無く、新規セーブ（番号0）として扱います。それ以外の失敗は不合格です。
	var missing: bool = not loaded["ok"] and loaded["error"] == "not_found"
	_check(loaded["ok"] or missing, "強制終了の後の本体が読める: %s" % str(loaded.get("error", "")))
	var seen := int(loaded["value"]["seq"]) if loaded["ok"] else 0
	var written := store.save_profile(name, _value(next_seq), str(loaded.get("digest", "")), {})
	_check(written["ok"], "強制終了の後に次の保存が成功: %s" % str(written.get("error", "")))
	var after := store.load_profile(name)
	var after_seq := int(after["value"]["seq"]) if after["ok"] else -1
	_check(after_seq == next_seq, "次の保存の後に読むと%d（実際%d）" % [next_seq, after_seq])
	_finish({"seen": seen})


# {
#   責務: [_list: 保存先の一覧を読むだけで、一覧に出る名前を返します。一覧の処理でファイルが動かないことを、呼び出し側が前後の内容で確かめます]
#   処理: [1: list_profilesの名前一覧をそのまま結果にします]
#   引数: [request: save_rootを持つ要求（Dictionary）]
#   戻り値: [result: なし（_finishで名前一覧を出力します）]
# }
func _list(request: Dictionary) -> void:
	var store := SaveStore.new(request["save_root"])
	var names: Array = store.list_profiles()["names"]
	_finish({"names": names})


# {
#   責務: [_refuse: 退避済みの破損セーブを読み、読込がcorruptを返し、保存がcorrupt_load_pendingで拒否されることを確かめます]
#   処理: [
#     1: 各セーブを読み、errorがcorruptであることを確認します
#     2: 同じセーブへ保存を試み、保留による拒否（corrupt_load_pending）であることを確認します。書き込みはしません
#   ]
#   引数: [request: save_rootとcases（name）を持つ要求（Dictionary）]
#   戻り値: [result: なし（_finishで結果を出力します）]
# }
func _refuse(request: Dictionary) -> void:
	var store := SaveStore.new(request["save_root"])
	for case_item: Dictionary in request["cases"]:
		var name: String = case_item["name"]
		var loaded := store.load_profile(name)
		_check(
			not loaded["ok"] and loaded["error"] == "corrupt",
			"%s: 退避済みの破損セーブはcorruptを返す（実際%s）" % [name, str(loaded.get("error", ""))]
		)
		var written := store.save_profile(name, _value(4), str(loaded.get("digest", "")), {})
		_check(
			not written["ok"] and written["error"] == "corrupt_load_pending",
			"%s: 保留中の保存は拒否される（実際%s）" % [name, str(written.get("error", ""))]
		)
	_finish()


# {
#   責務: [_docs: 所持品と設定の読込が、本体の無い時に書き終えた一時ファイルから戻るかを、セーブごと・設定ごとに確かめます]
#   処理: [
#     1: 各ケースで所持品の読込（read_items）と設定の読込（load_settings）を行い、結果をケースごとに記録します
#     2: 読込の結果は、値・error・okをそのまま記録します。戻したかどうかの判定は呼び出し側が行います
#   ]
#   引数: [request: save_rootとcases（id・profile・settingsを持つ）を持つ要求（Dictionary）]
#   戻り値: [result: なし（_finishでケースごとの結果を出力します）]
# }
func _docs(request: Dictionary) -> void:
	var inventory := InventoryStore.new(SaveStore.new(request["save_root"]))
	var results: Array = []
	for case_item: Dictionary in request["cases"]:
		var items := inventory.read_items(str(case_item["profile"]))
		var settings := SettingsStore.load_settings(str(case_item["settings"]))
		(
			results
			. append(
				{
					"id": case_item["id"],
					"items_ok": items["ok"],
					"items_error": str(items.get("error", "")),
					"items": items.get("value", {}),
					"settings_ok": settings["ok"],
					"settings_error": str(settings.get("error", "")),
					"settings": settings["settings"],
				}
			)
		)
	_finish({"results": results})


# {
#   責務: [_restore: restore_previousと、その後のrecover_interrupted・read_objectの結果を、ケースごとに実際のファイルで記録します]
#   処理: [
#     1: restoreが真のケースでは、前の内容のファイルを読んでrestore_previousを呼びます
#     2: その後に recover_interrupted と read_object を呼び、結果をケースごとに記録します。呼び出し側がファイルの中身を確かめます
#   ]
#   引数: [request: casesを持つ要求（Dictionary）。各ケースはid・path・temporary・previous_file・restoreを持ちます]
#   戻り値: [result: なし（_finishでケースごとの結果を出力します）]
# }
func _restore(request: Dictionary) -> void:
	var results: Array = []
	for case_item: Dictionary in request["cases"]:
		var path: String = case_item["path"]
		var restored := false
		if bool(case_item["restore"]):
			var previous := FileAccess.get_file_as_bytes(str(case_item["previous_file"]))
			restored = Documents.restore_previous(path, previous, str(case_item["temporary"]))
		var recovered := Documents.recover_interrupted(path)
		var loaded: Dictionary = Documents.read_object(path)
		(
			results
			. append(
				{
					"id": case_item["id"],
					"restored": restored,
					"recovered": recovered,
					"read_ok": loaded["ok"],
					"read_error": str(loaded.get("error", "")),
					"value": loaded.get("value", {}),
				}
			)
		)
	_finish({"results": results})


# {
#   責務: [_blocked: 一時ファイルから本体へ名前を変えられない間は、セーブ未作成と扱わず、何も書かず、未保存の更新を残すことを検査します]
#   処理: [
#     1: フィールドで保存を作り、本体を書き終えた一時ファイルの名前へ移して、名前の変更だけを失敗させます
#     2: 読込と保存がrecovery_failedを返し、一時ファイルが変わらず、本体が作られないことを確かめます
#     3: 起動したフィールドに理由が出て、未保存のHP・MPの更新が残ることを確かめます
#     4: 障害を取り除き、元のセーブが読めて、残った更新が書けることを確かめます
#   ]
#   引数: [request: save_root・name・tokenを持つ要求（Dictionary）]
#   戻り値: [result: なし（_finishで結果を出力します）]
# }
func _blocked(request: Dictionary) -> void:
	var name: String = request["name"]
	var field: Node = load("res://scenes/field.tscn").instantiate()
	field.profile_name = name
	root.add_child(field)
	await process_frame
	field.set_process(false)
	_check(field.save_current_position(), "準備の保存が成功")
	var store: RefCounted = field.persistence.store
	var folder: String = store.resolve_profile(name)["path"]
	var body: String = folder.path_join("state.json")
	var temporary: String = folder.path_join(".state.json.%s.tmp" % request["token"])
	var original: Dictionary = store.load_profile(name)
	var bytes := FileAccess.get_file_as_bytes(body)
	_check(DirAccess.rename_absolute(body, temporary) == OK, "本体を一時ファイルの名前へ移せる")
	var held := _block(folder, temporary)

	var loaded: Dictionary = store.load_profile(name)
	_check(loaded.get("error") == "recovery_failed", "読込はrecovery_failed（実際%s）" % str(loaded.get("error", "ok")))
	var written: Dictionary = store.save_profile(name, _value(4), "", {})
	_check(written.get("error") == "recovery_failed", "保存はrecovery_failed（実際%s）" % str(written.get("error", "ok")))
	_check(not FileAccess.file_exists(body), "本体を作らない")
	_check(FileAccess.get_file_as_bytes(temporary) == bytes, "一時ファイルを変えない")

	var restarted: Node = load("res://scenes/field.tscn").instantiate()
	restarted.profile_name = name
	root.add_child(restarted)
	await process_frame
	restarted.set_process(false)
	_check("元に戻せません" in restarted.status.text, "起動時に理由が出る（実際%s）" % restarted.status.text)
	restarted._pending_resources.add({"m1": {"hp": 1, "mp": 0}})
	var flushed: Dictionary = restarted._pending_resources.flush(restarted.persistence)
	_check(flushed.get("error") == "recovery_failed", "書直しはrecovery_failed（実際%s）" % str(flushed.get("error", "ok")))
	_check(not restarted._pending_resources.is_empty(), "未保存の更新が残る")

	_unblock(folder, held)
	var after: Dictionary = store.load_profile(name)
	_check(after["ok"] and after.get("digest") == original["digest"], "障害を除くと元のセーブが読める")
	_check(restarted._pending_resources.flush(restarted.persistence)["ok"], "残った更新が書ける")
	var saved: Dictionary = store.load_profile(name)
	var resources: Dictionary = saved.get("value", {}).get("party_resources", {})
	_check(resources.has("m1") and int(resources["m1"]["hp"]) == 1, "書いた更新が保存される")
	_finish()


# {
#   責務: [_block: 一時ファイルは読めるまま、本体への名前の変更だけを失敗させます]
#   処理: [
#     1: Windowsでは一時ファイルを開いたままにします（削除の共有が無いため移動できません）
#     2: それ以外ではフォルダの書込み権限を外します
#   ]
#   引数: [
#     folder: セーブのフォルダ（String）
#     temporary: 一時ファイルのパス（String）
#   ]
#   戻り値: [result: Windowsで開いたままのファイル。それ以外はnull（FileAccess）]
# }
func _block(folder: String, temporary: String) -> FileAccess:
	if OS.get_name() == "Windows":
		return FileAccess.open(temporary, FileAccess.READ)
	_check(OS.execute("chmod", ["a-w", folder]) == 0, "書込み権限を外せる")
	return null


# {
#   責務: [_unblock: _blockで作った障害を取り除きます]
#   処理: [1: 開いたファイルを閉じるか、フォルダの書込み権限を戻します]
#   引数: [
#     folder: セーブのフォルダ（String）
#     held: _blockの戻り値（FileAccess）
#   ]
#   戻り値: [result: なし（void）]
# }
func _unblock(folder: String, held: FileAccess) -> void:
	if held != null:
		held.close()
	else:
		OS.execute("chmod", ["u+w", folder])


# {
#   責務: [_snapshot: 主人公の現在地・向き・マップを比較用の辞書にします]
#   処理: [1: フィールドのセッションから、マップID・座標・向きを取り出します]
#   引数: [scene: フィールド画面（Node）]
#   戻り値: [result: マップID・x・y・directionを持つ辞書（Dictionary）]
# }
func _snapshot(scene: Node) -> Dictionary:
	return {
		"map_id": scene.session.world.get("id", ""),
		"x": scene.session.x,
		"y": scene.session.y,
		"direction": scene.session.direction,
	}


# {
#   責務: [_step: 主人公を1歩動かします。動けた最初の方向で止めます]
#   処理: [1: 方向を順に試し、移動できたら止めます。どれも動けなければ失敗として返します]
#   引数: [scene: フィールド画面（Node）]
#   戻り値: [result: 移動の成否（bool）]
# }
func _step(scene: Node) -> bool:
	for direction: Array in DIRECTIONS:
		var moved: Dictionary = scene.session.move_player(direction[0], direction[1])
		if moved["kind"] == "moved":
			return true
	return false


# {
#   責務: [_walk: 実際のフィールド画面で保存し、歩いて保存を2回以上重ねた記録を作ります]
#   処理: [
#     1: 初回の保存を行い、その後に1歩ずつ歩いて保存することを3回繰り返します
#     2: 各保存の時点の現在地を記録し、結果として返します
#   ]
#   引数: [request: save_root・nameを持つ要求（Dictionary）]
#   戻り値: [result: なし（_finishで各時点の現在地を出力します）]
# }
func _walk(request: Dictionary) -> void:
	var scene: Node = load("res://scenes/field.tscn").instantiate()
	scene.profile_name = request["name"]
	root.add_child(scene)
	await process_frame
	scene.set_process(false)
	var saved: Array = []
	_check(scene.save_current_position(), "初回の保存が成功")
	saved.append(_snapshot(scene))
	for index in 2:
		_check(_step(scene), "%d回目に1歩動ける" % (index + 1))
		_check(scene.save_current_position(), "%d回目の歩いた後の保存が成功" % (index + 1))
		saved.append(_snapshot(scene))
	_finish({"saved": saved})


# {
#   責務: [_continue: タイトル画面から実際につづきからを選び、通常の再開または破損からの復旧を行い、フィールドの現在地を記録します]
#   処理: [
#     1: タイトル画面を起動し、recoverがfalseなら「つづきから」を直接呼びます
#     2: recoverがtrueなら、確認ページを出してから復旧ボタンを押します。復旧後は1歩動いて保存し、その結果を記録します
#   ]
#   引数: [
#     request: save_root・nameを持つ要求（Dictionary）
#     recover: 破損からの復旧を行うか（bool）
#   ]
#   戻り値: [result: なし（_finishで現在地と保存結果を出力します）]
# }
func _continue(request: Dictionary, recover: bool) -> void:
	var name: String = request["name"]
	var title = TitleScene.instantiate()
	root.add_child(title)
	current_scene = title
	await process_frame
	await process_frame
	var view: Control = title.view
	_check(view != null, "タイトル画面を表示")
	if view == null:
		_finish()
		return
	if recover:
		view.open_page("profiles")
		_check(not title.continue_game(name) and view.page == "recovery", "破損したセーブは復旧の確認ページを出す")
		view.recover_button.pressed.emit()
	else:
		_check(title.continue_game(name), "つづきからでフィールドへ切替")
	await process_frame
	await process_frame
	var field: Node = current_scene
	_check(field != null and field.name == "FieldApplication", "現在の画面がフィールド")
	if field == null or field.name != "FieldApplication":
		_finish()
		return
	var opened := _snapshot(field)
	if not recover:
		_finish({"opened": opened, "profile_name": field.profile_name})
		return
	_check(_step(field), "復旧後に1歩動ける")
	var saved: bool = field.save_current_position()
	_check(saved, "復旧後の1歩の保存が成功")
	_finish({"opened": opened, "after_step": _snapshot(field), "profile_name": field.profile_name, "saved": saved})


# {
#   責務: [_check: 失敗した期待動作だけを検査結果へ記録します]
#   処理: [1: 偽の条件に対応する説明を失敗一覧へ追加します]
#   引数: [
#     condition: 期待動作が成立したか（bool）
#     description: 成立すべき操作と表示の説明（String）
#   ]
#   戻り値: [result: なし]
# }
func _check(condition: bool, description: String) -> void:
	if not condition:
		failures.append(description)


# {
#   責務: [_finish: 追加の結果と失敗一覧をBase64のJSONで出力して終了します]
#   処理: [
#     1: 追加の結果に成否と失敗一覧を加えます
#     2: Base64のJSONとして出力し、失敗があれば終了コード1で終わります
#   ]
#   引数: [extra: 追加の結果（Dictionary）]
#   戻り値: [result: なし]
# }
func _finish(extra: Dictionary = {}) -> void:
	var payload := extra.duplicate()
	payload["ok"] = failures.is_empty()
	payload["failures"] = failures
	print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(payload)))
	quit(0 if failures.is_empty() else 1)
