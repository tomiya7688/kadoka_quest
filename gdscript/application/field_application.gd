# {
#   責務: [field_application: Composition/coordinator: data -> session -> renderer. Source-only prototype.]
#   フィールド: [
#     repository: データ取得先（RefCounted）
#     session: セッション
#     keyboard: keyboard
#     images: 画像一覧（RefCounted）
#     blocks: ブロック定義（Dictionary）
#     view: 表示（Control）
#     title: title（Label）
#     status: 状態異常（Label）
#     persistence: persistence（RefCounted）
#     profile_name: プロファイル・名前
#     owned_snapshot: owned・独立した状態の写し（Dictionary）
#     roster_view: 所有個体台帳・表示（PanelContainer）
#     inventory_view: 所持品画面（PanelContainer）
#     monster_book_view: 図鑑画面（PanelContainer）
#     skill_view: 場所で特技を使う「とくぎ」画面（PanelContainer）
#     monster_book_session: 図鑑の記録と保存（RefCounted）
#     shop_view: 店の画面（PanelContainer）
#     party_view: パーティ・表示（PanelContainer）
#     party_editor: パーティ・editor（RefCounted）
#     presets: プリセット一覧（RefCounted）
#     preset_view: プリセット・表示（PanelContainer）
#     password_session: 暗号・セッション
#     password_view: 暗号・表示（PanelContainer）
#     settings_session: 利用者設定の進行（読込・変更・保存・取消）（RefCounted）
#     field_keys: 探索で使う今のキー割当。保存した時だけ入れ替えます（Dictionary）
#     settings_panel: ゲーム中の設定画面を包む枠（PanelContainer）
#     settings_view: 設定画面の部品（VBoxContainer）
#     password_outcome: 暗号・結果（Dictionary）
#     ghost_acquisition: おばけ・acquisition（RefCounted）
#     ghost_request: おばけ・要求（Dictionary）
#     acquisition_result: acquisition・処理結果（Dictionary）
#     church_registration: 教会・registration（RefCounted）
#     church_result: 教会・処理結果（Dictionary）
#     battle_scene: 開いている戦闘シーン。戦闘中でなければnull（Control）
#     _resource_save_error: 直近の戦闘後のHP・MP保存に失敗した理由。成功または対象外なら空（String）
#     _pending_resources: セーブへ書けていないHP・MPの更新。書けるか別の読込まで持ちます（RefCounted）
#     _victory: 勝利した戦闘の保存する値と残り。戦闘画面を閉じるまで持ちます（RefCounted）
#     marker_textures: 目印の絵の名前と画像の辞書。読めなければ空（Dictionary）
#     object_definitions: 起動時に検査した置物の定義。読めなければ空（Dictionary）
#     field_markers: 今のマップの目印の配列。マップを開いた時と道具を受け取った後にだけ作り直します（Array）
#     farming_crops: 正規化した栽培作物の定義辞書（Dictionary）
#     farming_plots: セーブと連動する花壇・畑の区画状態辞書（Dictionary）
#   ]
# }
extends Control
## Composition/coordinator: data -> session -> renderer. Source-only prototype.

const Repository = preload("res://data/content_repository.gd")
const Session = preload("res://application/field_session.gd")
const Keyboard = preload("res://ui/field_input.gd")
const KeyBindings = preload("res://engine/key_bindings.gd")
const PartyText = preload("res://engine/party_text.gd")
const Images = preload("res://ui/content_images.gd")
const FieldView = preload("res://ui/field_view.gd")
const RosterView = preload("res://ui/roster_view.gd")
const InventoryView = preload("res://ui/inventory_view.gd")
const FieldSkillView = preload("res://ui/field_skill_view.gd")
const PlaceUse = preload("res://application/place_use.gd")
const PlaceUseContract = preload("res://engine/place_use_contract.gd")
const MonsterBookView = preload("res://ui/monster_book_view.gd")
const MonsterBookSession = preload("res://application/monster_book_session.gd")
const MonsterBook = preload("res://engine/monster_book.gd")
const ShopView = preload("res://ui/shop_view.gd")
const ShopContract = preload("res://engine/shop_contract.gd")
const ItemNameRepository = preload("res://data/item_name_repository.gd")
const EquipmentService = preload("res://application/equipment_service.gd")
const AiEdit = preload("res://application/ai_edit.gd")
const NameEdit = preload("res://application/name_edit.gd")
const FixedMobDespawn = preload("res://application/fixed_mob_despawn.gd")
const PartyView = preload("res://ui/party_view.gd")
const PartyEditor = preload("res://application/party_editor.gd")
const PresetService = preload("res://application/party_presets.gd")
const PresetView = preload("res://ui/party_preset_view.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Persistence = preload("res://application/field_persistence.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")
const PasswordSession = preload("res://engine/password_session.gd")
const PasswordView = preload("res://ui/password_view.gd")
const GhostAcquisition = preload("res://application/ghost_acquisition.gd")
const ChurchRegistration = preload("res://application/church_registration.gd")
const DefeatReturn = preload("res://application/defeat_return.gd")
const PixelTheme = preload("res://ui/pixel_theme.gd")
const FieldChrome = preload("res://ui/field_chrome.gd")
const WildEncounter = preload("res://engine/wild_encounter.gd")
const BattleSessionApplication = preload("res://application/battle_session_application.gd")
const EnemyAction = preload("res://application/enemy_action.gd")
const VictoryProgress = preload("res://application/victory_progress.gd")
const PendingResources = preload("res://application/pending_resources.gd")
const ScoutProgress = preload("res://application/scout_progress.gd")
const ExperienceRules = preload("res://engine/experience_rules.gd")
const Inventory = preload("res://application/inventory.gd")
const FieldItemUse = preload("res://application/field_item_use.gd")
const SettingsSession = preload("res://application/settings_session.gd")
const SettingsStore = preload("res://data/settings_store.gd")
const SettingsView = preload("res://ui/settings_view.gd")
const MapItemEvent = preload("res://application/map_item_event.gd")
const RequestContract = preload("res://engine/request_contract.gd")
const FruitCatalog = preload("res://engine/fruit_catalog.gd")
const FishingContract = preload("res://engine/fishing_contract.gd")
const DropTable = preload("res://engine/drop_table.gd")
const MarkerRepository = preload("res://data/marker_repository.gd")
const ObjectRepository = preload("res://data/object_repository.gd")
const FieldMarker = preload("res://engine/field_marker.gd")
const FarmingContract = preload("res://engine/farming_contract.gd")
const BATTLE_SCENE := "res://scenes/battle.tscn"
signal password_finished(result: Dictionary)

var repository: RefCounted
var session = Session.new()
var keyboard = Keyboard.new()
# 探索で使う今のキー割当です。保存した時だけ入れ替え、設定を取り消した時は変えません。
var field_keys: Dictionary = KeyBindings.defaults()
var images: RefCounted
var blocks: Dictionary = {}
var view: Control
var title: Label
var status: Label
var persistence: RefCounted
var profile_name := "default"
var owned_snapshot: Dictionary = {"records": {}, "party": [], "warnings": []}
var roster_view: PanelContainer
var inventory_view: PanelContainer
var monster_book_view: PanelContainer
var skill_view: PanelContainer
var monster_book_session: RefCounted
var shop_view: PanelContainer
var party_view: PanelContainer
var party_editor: RefCounted
var presets: RefCounted
var preset_view: PanelContainer
var password_session = PasswordSession.new()
var password_view: PanelContainer
var settings_session: SettingsSession = SettingsSession.new()
var settings_panel: PanelContainer
var settings_view: VBoxContainer
var password_outcome: Dictionary = {}
var ghost_acquisition: RefCounted
var ghost_request: Dictionary = {}
var acquisition_result: Dictionary = {}
var church_registration: RefCounted
var church_result: Dictionary = {}
var chrome: Control
var battle_scene: Control
var _resource_save_error := ""
var _pending_resources := PendingResources.new()
var _victory: VictoryProgress
# 固定モブとの戦闘中のときだけ、その個体IDを持ちます。勝利後に消滅させる判定に使います。
var _battle_fixed_mob_id := ""
var marker_textures: Dictionary = {}
var field_markers: Array = []
var object_definitions: Dictionary = {}
# 会話の選択肢で「渡す」を待っている頼みごと。event・claim_key・request（parseの結果）を持ち、一度の選択で必ず消します。
var pending_request: Dictionary = {}
var farming_crops: Dictionary = {}
var farming_plots: Dictionary = {}


# {
#   責務: [_ready: 正規コンテンツを読み込み、フィールド画面とプロフィール保存サービスを初期化します。]
#   処理: [1: 正規コンテンツを読み込み、装備名と経験値の設定をステータス画面へ渡し、フィールド画面とプロフィール保存サービスを初期化します。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _ready() -> void:
	var content_root := OS.get_environment("KADOKA_CONTENT_ROOT")
	if content_root.is_empty():
		content_root = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	repository = Repository.new(content_root)
	images = Images.new(content_root)
	# 目印の絵は起動時に1回だけ読みます。読めなければ目印なしで地図を出します。
	marker_textures = MarkerRepository.new(content_root).load_textures()
	# 置物の定義も起動時に1回だけ読み、使えなかった理由はここで警告します。
	var object_repository := ObjectRepository.new(content_root)
	object_definitions = object_repository.load_definitions()
	for message: String in object_repository.errors:
		push_warning(message)
	# 栽培作物定義は起動時に1回だけ読み込み、使えない定義があれば警告を出します。
	var crop_result: Dictionary = repository.load_crops()
	if crop_result.get("ok", false):
		var parsed_crops: Dictionary = FarmingContract.parse_crops(crop_result["value"])
		farming_crops = parsed_crops["crops"]
		for warning: String in parsed_crops["warnings"]:
			push_warning(warning)
	_create_ui()
	roster_view.set_item_names(_item_names())
	# ステータス画面の「次のLvまで」に使う設定を渡します。読めなければ表示しません。
	var experience: Dictionary = ExperienceRules.validate(repository.load_experience())
	if experience["ok"]:
		roster_view.status_view.experience_rules = experience["rules"]
	# 探索を始める時に保存済みの割当を読みます。タイトルで保存した割当を、次の探索で使うためです。
	settings_session.settings = SettingsStore.load_settings(SettingsStore.configured_path())["settings"]
	_sync_key_bindings()
	blocks = repository.load_blocks()
	if blocks.is_empty():
		status.text = repository.last_error
		set_process(false)
		return
	images.species["hero"] = repository.load_species("hero")
	open_map("starting_town")
	_setup_persistence()


# {
#   責務: [_create_ui: 共通テーマと表示専用HUDを組み立て、各画面の操作要求を既存のアプリケーション入口へ接続します。]
#   処理: [
#     1: フィールドとHUDを配置します
#     2: 各モーダルを画面内へ配置し、台帳の装備の一覧を開く・付け替える通知を含む操作シグナルを接続します。
#   ]
#   引数: []
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _create_ui() -> void:
	# 表示資源を共用し、画像や文字を整数倍率で描画します。
	theme = PixelTheme.create()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view = FieldView.new()
	view.clip_contents = true
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.offset_top = 48
	view.offset_bottom = -44
	chrome = FieldChrome.new()
	add_child(chrome)
	title = chrome.title
	status = chrome.status
	chrome.roster_requested.connect(open_owned_roster)
	chrome.inventory_requested.connect(open_inventory)
	# 図鑑の記録は保存先がつくまで、メモリに持ちます。画面を作る前に用意します。
	monster_book_session = MonsterBookSession.new(repository)
	chrome.monster_book_requested.connect(open_monster_book)
	chrome.save_requested.connect(save_current_position)
	chrome.load_requested.connect(load_saved_position)
	# モーダルの保存・選択契約は既存のシグナル接続を維持します。
	roster_view = RosterView.new()
	add_child(roster_view)
	PixelTheme.place_modal(roster_view)
	roster_view.hide()
	roster_view.edit_requested.connect(begin_party_edit)
	roster_view.close_requested.connect(roster_view.hide)
	roster_view.equipment_requested.connect(open_equipment)
	roster_view.equipment_chosen.connect(change_equipment)
	roster_view.ai_requested.connect(open_ai_edit)
	roster_view.ai_tactic_chosen.connect(change_ai_tactic)
	roster_view.ai_reset_chosen.connect(reset_monster_ai)
	roster_view.rename_requested.connect(open_rename)
	roster_view.rename_chosen.connect(change_monster_name)
	inventory_view = InventoryView.new()
	add_child(inventory_view)
	PixelTheme.place_modal(inventory_view)
	inventory_view.hide()
	inventory_view.close_requested.connect(inventory_view.hide)
	# 道具を使えて保存できたら、仲間の表示を保存済みの値で読み直します。
	inventory_view.item_used.connect(_refresh_owned_snapshot)
	monster_book_view = MonsterBookView.new()
	add_child(monster_book_view)
	PixelTheme.place_modal(monster_book_view)
	monster_book_view.hide()
	monster_book_view.set_portrait_source(_monster_book_portrait)
	monster_book_view.close_requested.connect(monster_book_view.hide)
	skill_view = FieldSkillView.new()
	add_child(skill_view)
	PixelTheme.place_modal(skill_view)
	skill_view.hide()
	skill_view.close_requested.connect(skill_view.hide)
	skill_view.place_used.connect(_on_place_used)
	inventory_view.place_used.connect(_on_place_used)
	chrome.skills_requested.connect(open_skills)
	shop_view = ShopView.new()
	add_child(shop_view)
	PixelTheme.place_modal(shop_view)
	shop_view.hide()
	shop_view.close_requested.connect(shop_view.hide)
	party_view = PartyView.new()
	add_child(party_view)
	PixelTheme.place_modal(party_view)
	party_view.hide()
	party_view.assigned.connect(assign_party_member)
	party_view.save_requested.connect(save_party_edit)
	party_view.cancel_requested.connect(cancel_party_edit)
	party_view.presets_requested.connect(open_party_presets)
	preset_view = PresetView.new()
	add_child(preset_view)
	PixelTheme.place_modal(preset_view)
	preset_view.hide()
	preset_view.save_requested.connect(save_party_preset)
	preset_view.update_requested.connect(update_party_preset)
	preset_view.load_requested.connect(load_party_preset)
	preset_view.refresh_requested.connect(refresh_party_presets)
	preset_view.back_requested.connect(close_party_presets)
	password_view = PasswordView.new()
	add_child(password_view)
	PixelTheme.place_modal(password_view)
	password_view.hide()
	password_view.configure_keys(PasswordSession.KANA_KEYS)
	password_view.character_requested.connect(append_password)
	password_view.backspace_requested.connect(backspace_password)
	password_view.submit_requested.connect(submit_password)
	password_view.cancel_requested.connect(cancel_password)
	# 設定画面は所持品と同じ枠で重ね、閉じた時の背面操作の止めと再開を他のモーダルと揃えます。
	settings_panel = PanelContainer.new()
	add_child(settings_panel)
	PixelTheme.place_modal(settings_panel)
	# 設定画面の部品は縦に長いため、モーダルと同じ縦スクロールの列へ入れます。
	var settings_column := PixelTheme.modal_column(settings_panel)
	settings_view = SettingsView.new()
	# ゲーム中の設定にもキー設定の入口を出します。入口は部品を作る前に決めます。
	settings_view.keys_enabled = true
	settings_column.add_child(settings_view)
	settings_panel.hide()
	settings_view.volume_changed.connect(settings_session.change_volume)
	settings_view.screen_changed.connect(settings_session.change_screen)
	settings_view.reset_requested.connect(reset_field_settings)
	settings_view.save_requested.connect(save_field_settings)
	settings_view.cancel_requested.connect(cancel_field_settings)
	settings_view.key_assign_requested.connect(change_field_key)
	settings_view.keys_reset_requested.connect(reset_field_keys)
	chrome.settings_requested.connect(open_settings)
	# 頼みごとの選択は会話の共通通知で届くため、待っている頼みごとと結びつけて処理します。
	chrome.choice_selected.connect(_on_request_choice)
	chrome.dialogue.visibility_changed.connect(_on_dialogue_visibility_changed)
	for modal in [
		roster_view,
		inventory_view,
		monster_book_view,
		skill_view,
		shop_view,
		party_view,
		preset_view,
		password_view,
		settings_panel
	]:
		modal.visibility_changed.connect(_sync_modal_controls)
	chrome.menu.visibility_changed.connect(_sync_modal_controls)
	_sync_modal_controls()


# {
#   責務: [_sync_modal_controls: モーダル中の背面メニュー操作と、モーダル終了時の方向キー持ち越しを防ぎます。]
#   処理: [
#     1: 台帳・編成・プリセット・暗号の表示中は背面メニューボタンを無効にします。
#     2: 全モーダルが閉じたとき、押下中の方向キーを探索へ渡さないよう入力アダプターへ通知します。
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _sync_modal_controls() -> void:
	# ヘッダーが見えていても、モーダルの外へ別の画面を重ねないようにします。
	chrome.menu_button.disabled = (
		roster_view.visible
		or inventory_view.visible
		or monster_book_view.visible
		or skill_view.visible
		or shop_view.visible
		or party_view.visible
		or preset_view.visible
		or password_view.visible
		or settings_panel.visible
		or chrome.choices_open()
	)
	# モーダルを閉じるボタンを方向キーで選んでも、探索位置や向きは変更しません。
	if not chrome.menu_button.disabled and not chrome.menu.visible:
		keyboard.suppress_held_movement()


# {
#   責務: [open_map: 指定IDのマップを読込先へ要求し、取得に成功した場合だけ探索セッションを切り替えます。]
#   処理: [1: 指定IDのマップを読込先へ要求し、取得に成功した場合だけ探索セッションを切り替えます。]
#   引数: [
#     map_id: 読込を要求する正規マップID
#     entry: マップ内の開始位置と向き
#   ]
#   戻り値: [result: マップの読込と切替に成功した場合はtrue]
# }
func open_map(map_id: String, entry: Dictionary = {}) -> bool:
	var world: Dictionary = repository.load_map(map_id)
	if world.is_empty():
		status.text = repository.last_error
		return false
	_enter_world(world, entry)
	return true


# {
#   責務: [_enter_world: 読込済みのマップと入口をセッションへ渡し、表示する種族画像を準備します。]
#   処理: [1: 読込済みのマップと入口をセッションへ渡し、表示する種族画像を準備します。]
#   引数: [
#     world: 読込済みのマップ定義
#     entry: 開始位置と向き
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _enter_world(world: Dictionary, entry: Dictionary) -> void:
	# 前のマップの会話を移動先へ残さず、データ側の開始位置だけを採用します。
	chrome.dialogue.hide()
	# 前のマップで待っていた頼みごとは、移動先へ残しません。
	pending_request = {}
	session.enter_map(world, blocks, entry)
	session.direction = str(entry.get("direction", session.direction))
	for mob: Dictionary in session.visible_characters:
		var species_id := str(mob["species_id"])
		images.species[species_id] = repository.load_species(species_id)
	_reload_markers()
	_refresh_view()


# {
#   責務: [_setup_persistence: 設定された保存先のサービスを接続し、既存プロフィールの現在地を読み込みます。]
#   処理: [1: 設定された保存先のサービスを接続し、既存プロフィールの現在地を読み込みます。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _setup_persistence() -> void:
	# タイトル画面のセーブ一覧と同じ保存先を使います。
	var save_root := SaveStore.configured_root()
	var configured_name := OS.get_environment("KADOKA_GDSCRIPT_SAVE_NAME")
	if not configured_name.is_empty():
		profile_name = configured_name
	persistence = Persistence.new(repository, SaveStore.new(save_root), blocks, profile_name)
	# 図鑑は同じセーブ名の保存先へつなぎ、既存の図鑑を読みます。
	monster_book_session.attach(persistence.store, profile_name)
	ghost_acquisition = GhostAcquisition.new(persistence)
	church_registration = ChurchRegistration.new(persistence)
	password_finished.connect(_on_password_finished)
	presets = PresetService.new(persistence)
	load_saved_position(true)
	# 保存先ができたので、取得済みの記録を読み直して目印を作り直します。
	_reload_markers()
	_refresh_view()


# {
#   責務: [save_current_position: 探索位置の保存を永続化サービスへ委譲し、保存結果と所有個体一覧を表示へ反映します。]
#   処理: [1: 探索位置の保存を永続化サービスへ委譲し、保存結果と所有個体一覧を表示へ反映します。]
#   引数: []
#   戻り値: [result: 位置保存が成功した場合はtrue]
# }
func save_current_position() -> bool:
	if password_session.active or persistence == null or session.world.is_empty():
		return false
	var result: Dictionary = persistence.save_position(session, farming_plots)
	status.text = "保存しました: " + profile_name if result["ok"] else "保存失敗: " + str(result["message"])
	if result["ok"]:
		# 探索位置が保存できた時だけ、未保存の図鑑の記録を書きます。台帳の統合も先に済ませ、その分も書きます。
		_refresh_owned_snapshot()
		monster_book_session.flush()
	return result["ok"]


# {
#   責務: [load_saved_position: 保存サービスが検証した位置・消滅済み固定モブを復元し、所有個体一覧を読み直します。]
#   処理: [
#     1: 保存サービスが検証した位置・消滅済み固定モブを復元します
#     2: 読み込んだ内容を使うため、未保存のHP・MPの更新を捨ててから所有個体一覧を読み直します
#     3: 立てなくなった位置を近くへ移して読んだ時は、読込の文言に1行の知らせを足します
#   ]
#   引数: [
#     silent_missing: 初回起動時の保存未作成だけを画面へ通知しない指定
#   ]
#   戻り値: [result: 保存位置の復元が成功した場合はtrue]
# }
func load_saved_position(silent_missing: bool = false) -> bool:
	if password_session.active:
		return false
	var result: Dictionary = persistence.load_position()
	if not result["ok"]:
		if not silent_missing or result["error"] != "not_found":
			status.text = "読込失敗: " + str(result["message"])
		return false
	var entry: Dictionary = result["value"]["player"].duplicate()
	entry["direction"] = entry.get("direction", "front")
	var despawned: Variant = result["value"].get("despawned_fixed_mobs", [])
	session.despawned_fixed_mobs = despawned.duplicate() if despawned is Array else []
	# 旧セーブにfarming_plotsが無くても空辞書として後方互換で復元します。
	farming_plots = SaveContract.farming_plots(result["value"])
	_enter_world(result["world"], entry)
	status.text = "読み込みました: " + profile_name
	# 立てなくなった位置を近くへ移した時だけ、1行の知らせを足します。
	if result.get("relocated", false):
		status.text += "。" + str(result["notice"])
	_pending_resources.clear()
	_refresh_owned_snapshot()
	return true


# {
#   責務: [_process: モーダルを開いていない間だけセッションの時刻と移動要求を進め、補間位置を描画へ渡します。]
#   処理: [1: モーダルを開いていない間だけセッションの時刻と移動要求を進め、補間位置を描画へ渡します。]
#   引数: [
#     delta: 前回更新からの経過秒数
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _process(delta: float) -> void:
	# 会話の選択肢が出ている間は、方向キーを選択肢のフォーカスへ渡し、探索位置を動かしません。
	if (
		session.world.is_empty()
		or battle_scene != null
		or password_session.active
		or roster_view.visible
		or inventory_view.visible
		or monster_book_view.visible
		or skill_view.visible
		or shop_view.visible
		or party_view.visible
		or preset_view.visible
		or settings_panel.visible
		or chrome.menu.visible
		or chrome.choices_open()
	):
		return
	session.advance(delta)
	var step: Vector2i = keyboard.movement_step(delta)
	if step != Vector2i.ZERO:
		chrome.dialogue.hide()
		var result: Dictionary = session.move_player(step.x, step.y)
		if result["kind"] == "moved" and result.get("event") != null:
			_handle_event(result["event"])
		_refresh_view()
	elif not session.visible_characters.is_empty():
		_refresh_view()  # Publish interpolated positions; renderer never advances actors.


# {
#   責務: [_unhandled_key_input: 他の表示部品が受け取らなかった探索操作を保存・読込・正面への調査へ振り分けます。]
#   処理: [1: 他の表示部品が受け取らなかった探索操作を保存・読込・正面への調査へ振り分けます。]
#   引数: [
#     event: 表示部品が消費しなかった入力
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _unhandled_key_input(event: InputEvent) -> void:
	# 名簿・編成・プリセットは未処理入力で閉じるため、ゲームパッドの取消もここでEscapeへ揃えます。
	event = PixelTheme.as_escape_key(event)
	if (
		battle_scene != null
		or password_session.active
		or party_view.visible
		or roster_view.visible
		or inventory_view.visible
		or monster_book_view.visible
		or skill_view.visible
		or shop_view.visible
		or preset_view.visible
		or settings_panel.visible
		or chrome.menu.visible
	):
		return
	# 選択肢の表示中は、調べる・保存・読込を背面で動かしません。
	if chrome.choices_open():
		return
	if not event is InputEventKey or not event.pressed or event.echo or session.world.is_empty():
		return
	# 保存・読込・調べるは、利用者の割り当てたキーで判定します。Enterと Space は調べるとして常に使えます。
	match KeyBindings.action_for(field_keys, event.physical_keycode):
		"save":
			save_current_position()
		"load":
			load_saved_position()
		"interact":
			_handle_interaction(session.interact())
		_:
			return
	get_viewport().set_input_as_handled()


# {
#   責務: [_input: 表示中のモーダルに応じてキャンセルと選択用キーを振り分け、入力の背面への漏れを防ぎます。]
#   処理: [
#     1: キー解放を入力アダプターへ通知し、方向キーの解除待ちを入力順に更新します。
#     2: 表示中のモーダルに応じてキャンセルと選択用キーを振り分け、入力の背面への漏れを防ぎます。
#   ]
#   引数: [
#     event: 画面へ届いたキーボードまたはその他の入力
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _input(event: InputEvent) -> void:
	# ゲームパッドの取消を、キーボードのEscapeと同じ既存処理へ渡します。
	event = PixelTheme.as_escape_key(event)
	# GUIが操作を消費する前に、同一フレームの方向キー解放を探索入力へ記録します。
	if event is InputEventKey and not event.pressed:
		keyboard.observe_key_release(event)
	# 戦闘シーン表示中はフィールドの全ショートカット（メニュー・名簿・保存など）を受け付けません。
	if battle_scene != null:
		return
	# メニュー表示中は移動と保存ショートカットが背面へ漏れないようにします。
	if chrome.menu.visible:
		if event is InputEventKey and event.pressed:
			if event.physical_keycode == KEY_ESCAPE and not event.echo:
				chrome.close_menu()
				keyboard.reset()
				get_viewport().set_input_as_handled()
			elif _is_field_shortcut(event):
				get_viewport().set_input_as_handled()
		return
	if password_session.active:
		if event is InputEventKey and event.pressed and password_view.handle_key(event):
			get_viewport().set_input_as_handled()
		return
	if settings_panel.visible:
		# 設定画面では、キー待ちとキー設定の一覧を先に処理し、Escは一段ずつ戻します（待ち、一覧、設定の順）。
		# 設定の取消しはEscの最後の段だけです。保存・読込・仲間一覧の割当キーは背面へ渡しません。
		# Tab・Enter・Spaceは渡したままにして、枠内のボタンの操作を生かします。
		if event is InputEventKey and event.pressed:
			if settings_view.handle_key(event):
				get_viewport().set_input_as_handled()
			elif event.physical_keycode == KEY_ESCAPE:
				# キーリピートのEscでは閉じず、入力だけ処理済みにします（二重に閉じないため）。
				if not event.echo:
					cancel_field_settings()
				get_viewport().set_input_as_handled()
			elif _is_field_shortcut(event):
				get_viewport().set_input_as_handled()
		return
	if monster_book_view.visible:
		# 図鑑ではEscだけを閉じる操作にし、他のショートカットは背面へ渡しません。
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			if not event.echo:
				monster_book_view.hide()
				keyboard.reset()
			get_viewport().set_input_as_handled()
		return
	if skill_view.visible:
		# とくぎ画面もEscだけを閉じる操作にし、他のショートカットは背面へ渡しません。
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			if not event.echo:
				skill_view.hide()
				keyboard.reset()
			get_viewport().set_input_as_handled()
		return
	if inventory_view.visible:
		# 所持品画面ではEscだけを閉じる操作にし、他のショートカットは背面へ渡しません。
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			if not event.echo:
				# 仲間を選んでいる時は道具の一覧へ戻し、画面は閉じません。
				if not inventory_view.back_from_member_choice():
					inventory_view.hide()
					keyboard.reset()
			get_viewport().set_input_as_handled()
		return
	if shop_view.visible:
		# 店の画面ではEscだけを閉じる操作にし、他のショートカットは背面へ渡しません。
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			if not event.echo:
				shop_view.hide()
				keyboard.reset()
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed or persistence == null:
		return
	if (
		not roster_view.visible
		and not party_view.visible
		and not preset_view.visible
		and event.physical_keycode == KEY_ESCAPE
		and not event.echo
	):
		if chrome.dialogue.visible:
			# 選択肢のボタンへ残ったフォーカスを手放してから会話枠を閉じます。
			chrome.close_dialogue()
		else:
			chrome.toggle_menu()
		keyboard.reset()
		get_viewport().set_input_as_handled()
		return
	if preset_view.visible:
		match event.physical_keycode:
			KEY_ESCAPE, KEY_F6:
				close_party_presets()
			KEY_F5:
				refresh_party_presets()
			KEY_F9:
				pass  # Never field-load while a party draft is open.
			KEY_HOME, KEY_END, KEY_PAGEUP, KEY_PAGEDOWN:
				if not preset_view.handle_navigation(event.physical_keycode):
					return
			_:
				return  # Native list/LineEdit/Button keyboard handling, including text.
		get_viewport().set_input_as_handled()
		return
	if party_view.visible:
		if event.echo:
			return
		match event.physical_keycode:
			KEY_ESCAPE, KEY_F6:
				cancel_party_edit()
			KEY_DELETE:
				party_view.clear_selected()
			KEY_P:
				open_party_presets()
			KEY_S:
				if not event.ctrl_pressed:
					return
				save_party_edit()
			KEY_F5, KEY_F9:
				pass  # A draft can only be saved explicitly through the editor.
			KEY_HOME, KEY_END, KEY_PAGEUP, KEY_PAGEDOWN:
				if not party_view.handle_navigation(event.physical_keycode):
					return
			_:
				return  # Native ItemList/Button/Tab keyboard handling.
		get_viewport().set_input_as_handled()
		return
	# 名前の入力中は文字を入力欄へ渡し、Escだけを1段戻す操作にします。
	if roster_view.visible and roster_view.rename_open():
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			if not event.echo:
				roster_view.close_detail()
			get_viewport().set_input_as_handled()
		return
	# 仲間一覧を開くキーは利用者の割当で決めます。一覧の中のF6は、閉じるキーとして今のまま残します。
	# 選択肢の表示中は、台帳を開く・閉じる操作を背面へ渡しません。
	var roster_toggle := false
	if roster_view.visible:
		roster_toggle = event.physical_keycode == KEY_F6
	else:
		roster_toggle = KeyBindings.action_for(field_keys, event.physical_keycode) == "roster"
	if roster_toggle and not event.echo and not chrome.choices_open():
		if roster_view.visible:
			roster_view.hide()
		else:
			open_owned_roster()
	elif roster_view.visible:
		if event.physical_keycode == KEY_ESCAPE:
			# キーリピートのEscでは何も閉じず、入力だけ処理済みにします。
			if not event.echo:
				# 装備やステータスの子ページを開いている場合は、先に1段戻します。
				if not roster_view.close_detail():
					roster_view.hide()
		elif event.physical_keycode == KEY_E and not event.echo:
			# 子ページ表示中のEは編成画面を開かず、入力だけ処理済みにします。
			if not roster_view.detail_open():
				begin_party_edit()
		else:
			if not roster_view.handle_key(event.physical_keycode):
				return
	else:
		return
	get_viewport().set_input_as_handled()


# {
#   責務: [open_owned_roster: 所有個体スナップショットを読み直し、台帳画面の編成ボタンへフォーカスを移します。]
#   処理: [1: 所有個体スナップショットを読み直し、台帳画面の編成ボタンへフォーカスを移します。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func open_owned_roster() -> void:
	if password_session.active:
		return
	chrome.close_menu()
	chrome.dialogue.hide()
	_refresh_owned_snapshot()
	roster_view.show_snapshot(owned_snapshot)
	roster_view.show()
	roster_view.edit_button.grab_focus.call_deferred()


# {
#   責務: [_new_inventory: 現在のセーブの所持品を、装備でないと確かめられた道具IDを知らせた状態で作ります]
#   処理: [1: 果物・薬・道具のカタログのIDを売却の確認に渡します。読めなければ空にし、読めない仲間がいる時は道具を売れなくします]
#   引数: []
#   戻り値: [result: Inventory（RefCounted）]
# }
func _new_inventory() -> RefCounted:
	var inventory := Inventory.new(persistence.store, persistence.profile_name)
	inventory.plain_item_ids = ItemNameRepository.load_plain_ids(repository.root)
	return inventory


# {
#   責務: [open_equipment: 表示中の仲間の装備の一覧を開きます。開けない時は理由をステータス画面へ出します]
#   処理: [1: 保存先を確かめ、選択肢を作って装備の子ページへ渡します]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: なし（void）]
# }
func open_equipment(monster_id: String) -> void:
	if persistence == null:
		roster_view.status_view.show_note(EquipmentService.NO_SAVE_REASON)
		return
	var options: Dictionary = EquipmentService.new(repository, persistence, _new_inventory()).options(monster_id)
	if not options["ok"]:
		roster_view.status_view.show_note(str(options["message"]))
		return
	roster_view.show_equipment(options)


# {
#   責務: [change_equipment: 装備を付け替え、表示・台帳・パーティの能力値を読み直します]
#   処理: [
#     1: 付け替えを保存します。失敗なら装備の子ページへ理由を出します
#     2: 成功なら所有一覧を読み直し、同じ仲間のステータスへ戻ります
#   ]
#   引数: [
#     monster_id: 個体ID（String）
#     equipment_id: 装備ID。外すは空文字（String）
#     digest: 選択肢を作った時の個体のダイジェスト（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func change_equipment(monster_id: String, equipment_id: String, digest: String) -> void:
	if persistence == null:
		return
	var result: Dictionary = EquipmentService.new(repository, persistence, _new_inventory()).change(
		monster_id, equipment_id, digest
	)
	if not result["ok"]:
		roster_view.equipment_view.result_note.text = str(result["message"])
		return
	_refresh_owned_snapshot()
	roster_view.reload_detail(owned_snapshot, monster_id, str(result["message"]))


# {
#   責務: [open_ai_edit: 表示中の仲間のAIの設定を読み、AIの子ページを開きます。開けない時は理由をステータスへ出します]
#   処理: [1: 保存先を確かめ、AIの設定を作って子ページへ渡します]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: なし（void）]
# }
func open_ai_edit(monster_id: String) -> void:
	if persistence == null:
		roster_view.status_view.show_note(AiEdit.NO_SAVE_REASON)
		return
	var options: Dictionary = AiEdit.new(persistence).options(monster_id)
	if not options["ok"]:
		roster_view.status_view.show_note(str(options["message"]))
		return
	roster_view.show_ai(options)


# {
#   責務: [change_ai_tactic: 表示中の仲間の行動指針を次の指針へ切り替え、表示を読み直します]
#   処理: [
#     1: 切り替えを保存します。失敗ならAIの子ページへ理由を出します
#     2: 成功なら所有一覧を読み直し、同じ仲間のステータスへ戻ります
#   ]
#   引数: [
#     monster_id: 個体ID（String）
#     digest: 設定を読んだ時のAIのダイジェスト（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func change_ai_tactic(monster_id: String, digest: String) -> void:
	if persistence == null:
		return
	var result: Dictionary = AiEdit.new(persistence).cycle_tactic(monster_id, digest)
	if not result["ok"]:
		roster_view.ai_view.result_note.text = str(result["message"])
		return
	_refresh_owned_snapshot()
	roster_view.reload_detail(owned_snapshot, monster_id, str(result["message"]))


# {
#   責務: [reset_monster_ai: 表示中の仲間のAIを初期状態へ戻し、表示を読み直します]
#   処理: [
#     1: 初期化を保存します。失敗ならAIの子ページへ理由を出します
#     2: 成功なら所有一覧を読み直し、同じ仲間のステータスへ戻ります
#   ]
#   引数: [
#     monster_id: 個体ID（String）
#     digest: 設定を読んだ時のAIのダイジェスト（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func reset_monster_ai(monster_id: String, digest: String) -> void:
	if persistence == null:
		return
	var result: Dictionary = AiEdit.new(persistence).reset_ai(monster_id, digest)
	if not result["ok"]:
		roster_view.ai_view.result_note.text = str(result["message"])
		return
	_refresh_owned_snapshot()
	roster_view.reload_detail(owned_snapshot, monster_id, str(result["message"]))


# {
#   責務: [open_rename: 表示中の仲間の名前を読み、名前の子ページを開きます。開けない時は理由をステータスへ出します]
#   処理: [1: 保存先を確かめ、名前の設定を作って子ページへ渡します]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: なし（void）]
# }
func open_rename(monster_id: String) -> void:
	if persistence == null:
		roster_view.status_view.show_note(NameEdit.NO_SAVE_REASON)
		return
	var options: Dictionary = NameEdit.new(persistence).options(monster_id)
	if not options["ok"]:
		roster_view.status_view.show_note(str(options["message"]))
		return
	roster_view.show_rename(options)


# {
#   責務: [change_monster_name: 表示中の仲間の名前を保存し、表示を読み直します]
#   処理: [
#     1: 入力された名前を検査して保存します。失敗なら名前の子ページへ理由を出します
#     2: 成功なら所有一覧を読み直し、同じ仲間のステータスへ戻ります
#   ]
#   引数: [
#     monster_id: 個体ID（String）
#     text: 入力された名前（String）
#     digest: 名前を読んだ時の個体のダイジェスト（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func change_monster_name(monster_id: String, text: String, digest: String) -> void:
	if persistence == null:
		return
	var result: Dictionary = NameEdit.new(persistence).rename(monster_id, digest, text)
	if not result["ok"]:
		roster_view.rename_view.note.text = str(result["message"])
		roster_view.rename_view.input.grab_focus.call_deferred()
		return
	_refresh_owned_snapshot()
	roster_view.reload_detail(owned_snapshot, monster_id, str(result["message"]))


# {
#   責務: [open_inventory: 所持品画面を開き、保存済みの所持品を読み直して一覧へフォーカスを移します。]
#   処理: [
#     1: 暗号入力中や保存先が未接続の間は何もしません
#     2: メニューと会話を閉じ、所持品の読込先を現在のセーブへ設定して表示します
#   ]
#   引数: []
#   戻り値: [result: なし。画面状態を更新します。]
# }
func open_inventory() -> void:
	if password_session.active or persistence == null:
		return
	chrome.close_menu()
	chrome.dialogue.hide()
	var inventory := _new_inventory()
	inventory_view.configure(inventory, repository.root)
	# 果物の定義が読めない時は、使う操作を空の定義で動かし、理由を出します。
	var fruits: Dictionary = FruitCatalog.load_file(repository.root.path_join(FruitCatalog.FRUITS_PATH))
	var fruit_items: Dictionary = fruits["items"] if fruits.get("ok", false) else {}
	var item_use := FieldItemUse.new(repository, persistence, inventory, fruit_items)
	item_use.pending_resources = _pending_resources
	inventory_view.configure_use(item_use, _new_place_use(inventory, item_use))
	inventory_view.refresh()
	inventory_view.show()
	inventory_view.item_list.grab_focus.call_deferred()


# {
#   責務: [_new_place_use: 今のマップと位置で仕掛けを動かす担当を作ります]
#   処理: [1: 特技の定義と道具の名前を読み、位置・所持品・仲間の担当と一緒に渡します]
#   引数: [
#     inventory: 現在のセーブのInventory（RefCounted）
#     item_use: pending_resourcesを設定したfield_item_use（RefCounted）
#   ]
#   戻り値: [result: place_use（RefCounted）]
# }
func _new_place_use(inventory: RefCounted, item_use: RefCounted) -> RefCounted:
	var skills: Dictionary = repository.load_skills()
	var document: Variant = skills["value"] if skills.get("ok", false) else {}
	return PlaceUse.new(session, inventory, item_use, document, _item_names())


# {
#   責務: [open_skills: 「とくぎ」画面を開き、仲間の覚えた特技を読み直して一覧へ焦点を移します]
#   処理: [
#     1: 暗号入力中・戦闘中・保存先が未接続の間は何もしません
#     2: メニューと会話を閉じ、今の場所の仕掛けを担当するplace_useで一覧を作って表示します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func open_skills() -> void:
	if password_session.active or battle_scene != null or persistence == null:
		return
	chrome.close_menu()
	chrome.dialogue.hide()
	var inventory := _new_inventory()
	var item_use := FieldItemUse.new(repository, persistence, inventory, {})
	item_use.pending_resources = _pending_resources
	skill_view.show()
	skill_view.open_with(_new_place_use(inventory, item_use))
	skill_view.focus_first.call_deferred()


# {
#   責務: [_on_place_used: 仕掛けが動いた後に、画面を閉じて結果を会話の枠と状態欄へ出し、仲間と目印の表示を読み直します]
#   処理: [
#     1: とくぎ画面と所持品画面を閉じ、押下中の方向キーを持ち越さないようにします
#     2: 使ったMPと取得済みの記録を反映して、仲間・目印・地図の表示を作り直します
#     3: 押した操作の処理が終わってから、結果の文を出します
#   ]
#   引数: [result: place_useの成功結果（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _on_place_used(result: Dictionary) -> void:
	skill_view.hide()
	inventory_view.hide()
	keyboard.reset()
	_refresh_owned_snapshot()
	_reload_markers()
	_refresh_view()
	_show_request_text.call_deferred(str(result["message"]) + _received_text(result))


# {
#   責務: [open_monster_book: 図鑑を開きます。記録を読み直して一覧を作り、他の画面と同じように探索の操作を止めます]
#   処理: [
#     1: 暗号入力中・戦闘中・設定画面の表示中は何もしません
#     2: メニューと会話を閉じ、図鑑の一覧を作って表示します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func open_monster_book() -> void:
	if password_session.active or battle_scene != null or settings_panel.visible:
		return
	chrome.close_menu()
	chrome.dialogue.hide()
	monster_book_view.show_data(monster_book_session.view_data())
	monster_book_view.show()
	monster_book_view.list.grab_focus.call_deferred()


# {
#   責務: [_monster_book_portrait: 図鑑に出す種族の絵を、読めた種族定義から取り出します]
#   処理: [
#     1: 種族定義を読み、読めなければ絵なしを返します
#     2: 種族定義を画像一覧へ登録してから、絵を取り出します
#   ]
#   引数: [species_id: 種族ID（String）]
#   戻り値: [result: 絵のTexture2D、無ければnull（Variant）]
# }
func _monster_book_portrait(species_id: String) -> Variant:
	var definition: Dictionary = repository.load_species(species_id)
	if definition.is_empty():
		return null
	images.species[species_id] = definition
	return images.portrait_texture(species_id)


# {
#   責務: [_record_talked: 話しかけた固定キャラクターの種族を、図鑑の見た記録へ足します]
#   処理: [
#     1: 表示中のキャラクターから、会話の相手のIDが一致するものを探します
#     2: 見つかった種族IDを図鑑へ見た記録として渡します。種族定義が無ければ図鑑側で記録しません
#   ]
#   引数: [npc_id: 会話の相手のID（String）]
#   戻り値: [result: なし（void）]
# }
func _record_talked(npc_id: String) -> void:
	for mob: Dictionary in session.visible_characters:
		if str(mob.get("id", "")) == npc_id:
			monster_book_session.record(str(mob.get("species_id", "")), MonsterBook.SEEN)
			return


# {
#   責務: [_ledger_species_ids: 所有個体の台帳から、種族IDの一覧を作ります]
#   処理: [
#     1: 各個体の種族IDを取り出します。個体の形が違うものは飛ばします
#   ]
#   引数: [records: 個体のフォルダIDから個体情報への辞書（Dictionary）]
#   戻り値: [result: 種族IDの配列（Array）]
# }
func _ledger_species_ids(records: Dictionary) -> Array:
	var ids: Array = []
	for entry: Variant in records.values():
		if not entry is Dictionary or not entry.get("monster") is Dictionary:
			continue
		var monster: Dictionary = entry["monster"]
		ids.append(str(monster.get("species_id", "")))
	return ids


# {
#   責務: [open_settings: 保存済みの設定を読み直して設定画面を開き、開く前に効いていた設定を取消用に控えます。読めなかった設定は知らせを出します]
#   処理: [
#     1: 暗号入力中・戦闘中・会話の選択中・設定画面の表示中は何もしません
#     2: メニューと会話を閉じ、読み直す前の反映済みの設定を控えます。壊れた設定を読むと既定値になるため、先に控えておきます
#     3: 設定を保存先から読み直して反映し、控えを取消用に入れます
#     4: 表示を設定へ合わせ、知らせと結果欄を初期化してから枠を出します
#   ]
#   引数: []
#   戻り値: [result: なし（void）。画面状態を更新します。]
# }
func open_settings() -> void:
	if settings_panel.visible or password_session.active or battle_scene != null or chrome.choices_open():
		return
	chrome.close_menu()
	chrome.dialogue.hide()
	# 読み直すと壊れた設定は既定値（音量100）になるため、読み直す前に効いていた設定を控えます。取消しはこの値へ戻します。
	var before: Dictionary = SettingsSession.applied.duplicate(true)
	# 開くたびに保存済みの設定を読み直し、前回の編集の値を残さないようにします。
	settings_session.load_and_apply(SettingsStore.configured_path())
	settings_session.begin(before)
	settings_view.show_settings(settings_session.settings)
	settings_view.show_notice(settings_session.notice_text())
	settings_view.show_status("")
	settings_panel.show()
	settings_view.focus_first()


# {
#   責務: [close_settings: 設定画面を閉じ、探索の入力の持ち越しを消します]
#   処理: [
#     1: 設定画面の枠を隠します
#     2: 探索の入力の状態を初期化します（ボタンで閉じた直後のキーが探索へ漏れないようにするため）
#   ]
#   引数: []
#   戻り値: [result: なし（void）。画面状態を更新します。]
# }
func close_settings() -> void:
	settings_panel.hide()
	keyboard.reset()


# {
#   責務: [save_field_settings: 設定を保存し、成功した時だけ設定画面を閉じます。失敗時は画面に残って理由を出します]
#   処理: [
#     1: 設定の進行で保存します
#     2: 失敗したら理由を結果欄へ出して画面に残します
#     3: 成功したら知らせを消して設定画面を閉じます
#   ]
#   引数: []
#   戻り値: [result: 保存できた場合はtrue（bool）]
# }
func save_field_settings() -> bool:
	if not settings_panel.visible:
		return false
	var saved: Dictionary = settings_session.save(SettingsStore.configured_path())
	if not saved["ok"]:
		settings_view.show_status(str(saved["message"]))
		return false
	# 保存できた時だけ、探索のキーを新しい割当へ入れ替えます。
	_sync_key_bindings()
	settings_view.show_notice("")
	close_settings()
	return true


# {
#   責務: [cancel_field_settings: やめるとEscの取消として、設定を開いた時の値へ戻して設定画面を閉じます。ファイルには書きません]
#   処理: [
#     1: 控えの設定へ戻して反映し、表示を合わせます
#     2: 設定画面を閉じます
#   ]
#   引数: []
#   戻り値: [result: なし（void）。画面状態を更新します。]
# }
func cancel_field_settings() -> void:
	if not settings_panel.visible:
		return
	settings_session.cancel()
	settings_view.show_settings(settings_session.settings)
	close_settings()


# {
#   責務: [reset_field_settings: 既定の設定へ戻して反映し、表示を既定値へ合わせます。保存はしません]
#   処理: [
#     1: 既定値を反映します
#     2: 表示を既定値へ合わせ、結果欄を空にします
#   ]
#   引数: []
#   戻り値: [result: なし（void）。画面状態を更新します。]
# }
func reset_field_settings() -> void:
	settings_session.reset()
	settings_view.show_settings(settings_session.settings)
	settings_view.show_status("")


# {
#   責務: [_sync_key_bindings: 設定の今のキー割当を、探索の判定と説明文へ反映します。保存した時と探索を始める時に呼びます]
#   処理: [
#     1: 設定の今のキー割当を複製して、探索で使う割当として覚えます
#     2: 移動の判定と、メニューの説明文へ同じ割当を渡します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _sync_key_bindings() -> void:
	field_keys = settings_session.keys()
	keyboard.set_bindings(field_keys)
	chrome.set_key_bindings(field_keys)


# {
#   責務: [change_field_key: 設定画面で選んだ操作に新しいキーを割り当てます。使えないキーは拒否し、重なる時は入れ替えます。探索へは保存するまで反映しません]
#   処理: [
#     1: 割り当ての変更を設定の進行へ任せ、結果を一覧へ出します
#   ]
#   引数: [
#     action: 割り当てる操作ID（String）
#     keycode: 押された物理キー（int）
#   ]
#   戻り値: [result: 割り当てられた時はtrue（bool）]
# }
func change_field_key(action: String, keycode: int) -> bool:
	if not settings_panel.visible:
		return false
	var changed: Dictionary = settings_session.change_key(action, keycode)
	settings_view.show_keys_result(settings_session.keys(), str(changed["message"]))
	return bool(changed["ok"])


# {
#   責務: [reset_field_keys: キー割当を、はじめのキーへ戻します。音量と画面は変えず、保存もしません。探索へは保存するまで反映しません]
#   処理: [
#     1: 設定の進行でキー割当を既定へ戻し、一覧へ結果を出します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func reset_field_keys() -> void:
	if not settings_panel.visible:
		return
	settings_session.reset_keys()
	settings_view.show_keys_result(settings_session.keys(), "キーをはじめの割当に戻しました。保存するまで探索のキーは変わりません。")


# {
#   責務: [_is_field_shortcut: 探索の保存・読込・仲間一覧に割り当てたキーかを判定します。設定やメニューを開いている間に背面へ渡さないために使います]
#   処理: [
#     1: 押されたキーの操作を、探索で使う今の割当から調べます
#     2: 保存・読込・仲間一覧のどれかなら真を返します
#   ]
#   引数: [event: 押されたキーの入力（InputEventKey）]
#   戻り値: [result: 探索のショートカットならtrue（bool）]
# }
func _is_field_shortcut(event: InputEventKey) -> bool:
	return KeyBindings.action_for(field_keys, event.physical_keycode) in ["save", "load", "roster"]


# {
#   責務: [open_shop: 店のイベントの店IDから店データを読み、店の画面を開きます。データが読めない時や店IDが無い時は理由を状態表示へ出し、画面を開きません]
#   処理: [
#     1: 暗号入力中や保存先が未接続の間は何もしません
#     2: 店データを読み、店IDの店が無ければ理由を状態表示へ出して終えます
#     3: メニューと会話を閉じ、所持品の取引先を現在のセーブへ設定して表示します
#   ]
#   引数: [shop_id: 店ID（String）]
#   戻り値: [result: 店を開いた時はtrue（bool）]
# }
func open_shop(shop_id: String) -> bool:
	if password_session.active or persistence == null:
		return false
	var catalog: Dictionary = ShopContract.load_file(repository.root.path_join(ShopContract.SHOPS_PATH))
	if not catalog["ok"]:
		status.text = "店を開けません: " + str(catalog["message"])
		return false
	var found: Dictionary = ShopContract.shop_of(catalog, shop_id)
	if not found["ok"]:
		status.text = "店を開けません: " + str(found["message"])
		return false
	chrome.close_menu()
	chrome.dialogue.hide()
	shop_view.configure(_new_inventory(), ItemNameRepository.load_names(repository.root), found["shop"])
	shop_view.refresh()
	shop_view.show()
	shop_view.item_list.grab_focus.call_deferred()
	return true


# {
#   責務: [begin_party_edit: 編成サービスが下書きを開始できた場合だけ、台帳から編成画面へ切り替えます。]
#   処理: [1: 編成サービスが下書きを開始できた場合だけ、台帳から編成画面へ切り替えます。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func begin_party_edit() -> void:
	if password_session.active:
		return
	var editor = PartyEditor.new(persistence)
	var result: Dictionary = editor.begin()
	if not result["ok"]:
		status.text = "編成を開けません: " + str(result["message"])
		return
	party_editor = editor
	roster_view.hide()
	party_view.show()
	party_view.show_snapshot(party_editor.snapshot(), true)


# {
#   責務: [assign_party_member: 選択枠と個体IDを編成サービスへ渡し、更新された下書きとエラーを再表示します。]
#   処理: [1: 選択枠と個体IDを編成サービスへ渡し、更新された下書きとエラーを再表示します。]
#   引数: [
#     slot: 変更する編成枠のゼロ始まり番号
#     id: 入れる個体ID。nullは枠から外す要求
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func assign_party_member(slot: int, id: Variant) -> void:
	var result: Dictionary = party_editor.assign(slot, id)
	party_view.show_snapshot(party_editor.snapshot())
	party_view.message.text = "未保存の編成です。保存またはキャンセルを選んでください。" if result["ok"] else str(result["message"])


# {
#   責務: [save_party_edit: 編成下書きの保存をサービスへ要求し、成功した場合だけ台帳へ戻ります。]
#   処理: [1: 編成下書きの保存をサービスへ要求し、成功した場合だけ台帳へ戻ります。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func save_party_edit() -> void:
	var result: Dictionary = party_editor.save()
	if not result["ok"]:
		party_view.message.text = "編成保存失敗: " + str(result["message"])
		return
	status.text = result["message"]
	_finish_party_edit()


# {
#   責務: [cancel_party_edit: 編成下書きを保存せずに破棄し、保存済みの台帳へ戻ります。]
#   処理: [1: 編成下書きを保存せずに破棄し、保存済みの台帳へ戻ります。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func cancel_party_edit() -> void:
	status.text = "編成をキャンセルしました。保存データは変更していません。"
	_finish_party_edit()


# {
#   責務: [_finish_party_edit: 編成画面と下書き参照を閉じ、保存済み個体の台帳を再表示します。]
#   処理: [1: 編成画面と下書き参照を閉じ、保存済み個体の台帳を再表示します。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _finish_party_edit() -> void:
	party_view.hide()
	party_editor = null
	_refresh_owned_snapshot()
	roster_view.show_snapshot(owned_snapshot)
	roster_view.show()


# {
#   責務: [open_party_presets: 編成下書きを保持したままプリセット一覧を開き、保存名入力を空にします。]
#   処理: [1: 編成下書きを保持したままプリセット一覧を開き、保存名入力を空にします。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func open_party_presets() -> void:
	party_view.hide()
	preset_view.show()
	preset_view.name_input.clear()
	preset_view.show_catalog(presets.read_catalog(), true)


# {
#   責務: [refresh_party_presets: プリセットサービスから一覧を再取得して表示を更新します。]
#   処理: [1: プリセットサービスから一覧を再取得して表示を更新します。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func refresh_party_presets() -> void:
	preset_view.show_catalog(presets.read_catalog())


# {
#   責務: [save_party_preset: 現在の編成下書きを別ファイルへ追加保存する要求をサービスへ渡します。]
#   処理: [1: 現在の編成下書きを別ファイルへ追加保存する要求をサービスへ渡します。]
#   引数: [
#     name: 追加保存するプリセットの表示名
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func save_party_preset(name: String) -> void:
	var result: Dictionary = presets.save_new(name, party_editor.member_ids())
	if not result["ok"]:
		preset_view.message.text = "追加保存失敗: " + str(result["message"])
		return
	preset_view.show_catalog(presets.read_catalog(), false, result["filename"])
	preset_view.message.text = "追加保存しました: " + result["filename"] + "（現在パーティは未保存）"


# {
#   責務: [update_party_preset: 選択中のプリセットへ、現在の編成下書きを上書きする要求をサービスへ渡します]
#   処理: [
#     1: 上書き保存をサービスへ渡します。失敗ならプリセット画面へ理由を出します
#     2: 成功なら一覧を読み直し、同じプリセットを選んだまま上書きの結果を表示します
#   ]
#   引数: [
#     filename: 上書きするプリセットの保存ファイル名（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func update_party_preset(filename: String) -> void:
	var result: Dictionary = presets.update_existing(filename, party_editor.member_ids())
	if not result["ok"]:
		preset_view.message.text = "上書き保存失敗: " + str(result["message"])
		return
	preset_view.show_catalog(presets.read_catalog(), false, result["filename"])
	preset_view.message.text = "上書き保存しました: " + str(result["filename"]) + "（現在パーティは未保存）"


# {
#   責務: [load_party_preset: 指定プリセットを編成下書きへ読み込む要求をサービスへ渡し、読込結果を編成画面に表示します。]
#   処理: [1: 指定プリセットを編成下書きへ読み込む要求をサービスへ渡し、読込結果を編成画面に表示します。]
#   引数: [
#     filename: 一覧で選択されたプリセットの保存ファイル名
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func load_party_preset(filename: String) -> void:
	var result: Dictionary = presets.load_draft(filename, party_editor)
	if not result["ok"]:
		preset_view.message.text = "読込失敗: " + str(result["message"])
		return
	close_party_presets()
	party_view.show_snapshot(party_editor.snapshot(), true)
	party_view.message.text = "プリセットを下書きへ読み込みました。保存またはキャンセルを選んでください。"
	if not result["warnings"].is_empty():
		party_view.message.text = "注意%d件: %s（下書きのみ変更）" % [result["warnings"].size(), str(result["warnings"][0])]


# {
#   責務: [close_party_presets: プリセット一覧を閉じ、未保存の編成画面の枠選択へ戻します。]
#   処理: [1: プリセット一覧を閉じ、未保存の編成画面の枠選択へ戻します。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func close_party_presets() -> void:
	preset_view.hide()
	party_view.show()
	party_view.slots.grab_focus.call_deferred()


# {
#   責務: [_refresh_owned_snapshot: 保存サービスから取得できた所有個体一覧、または読込失敗の説明を表示用状態へ保持します。]
#   処理: [
#     1: 取得できた一覧は、保存値へ未保存のHP・MPの更新を重ねて保持します
#     2: 取得できなければ、読込失敗の説明を保持します
#   ]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _refresh_owned_snapshot() -> void:
	var result: Dictionary = persistence.read_owned_roster()
	if result["ok"]:
		owned_snapshot = result
		_overlay_pending_resources()
		# 台帳にある種族は、図鑑の仲間の記録へ統合します。
		monster_book_session.sync_ledger(_ledger_species_ids(result["records"]))
	else:
		owned_snapshot = {
			"records": {}, "party": [], "warnings": [result["message"]], "new_profile": result.get("error") == "not_found"
		}


# {
#   責務: [_overlay_pending_resources: 表示と次の戦闘で使うHP・MPへ、未保存の更新を重ねます]
#   処理: [1: 所有個体一覧の保存値を、重ねた後の値へ置き換えます。何度重ねても同じ値になります]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _overlay_pending_resources() -> void:
	owned_snapshot["party_resources"] = _pending_resources.overlay(owned_snapshot.get("party_resources", {}))


# {
#   責務: [_handle_interaction: 正面への調査結果をイベント処理または専用会話パネルへ振り分けます。]
#   処理: [1: 正面への調査結果をイベント処理または専用会話パネルへ振り分けます。]
#   引数: [
#     result: 探索セッションの正面調査結果
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _handle_interaction(result: Dictionary) -> void:
	match result["kind"]:
		"event":
			_handle_event(result["event"])
		"dialogue":
			# 固定キャラクターに話しかけた時は、その種族を図鑑の見た記録にします。
			_record_talked(str(result.get("npc_id", "")))
			status.text = "%s『%s』" % [result["name"], result["line"]]
			if result.get("unported_despawn", false):
				_apply_despawn(str(result.get("npc_id", "")))
			chrome.show_dialogue(str(result["name"]), str(result["line"]))
		"npc_battle":
			# 戦闘になる固定モブは、Python版と同じく名前と「……」だけを出してから戦闘を始めます。
			status.text = "%s『……』" % result["name"]
			_start_fixed_mob_battle(result)
		"dialogue_error":
			status.text = "%s: %s" % [result["name"], result["message"]]
	_refresh_view()  # Publish the NPC's turned direction, not a renderer-side effect.


# {
#   責務: [_apply_despawn: 会話を終えた固定モブを取り除き、消滅を保存できなかった時だけ理由を状態表示へ足します]
#   処理: [
#     1: 固定モブの消滅をapplicationの入口へ渡します
#     2: 取り除けなかった場合は何も表示を変えません
#     3: 入り直しても消えたままの個体で保存に失敗した時だけ、理由を状態表示へ足します
#   ]
#   引数: [npc_id: 取り除く固定モブの個体ID（String）]
#   戻り値: [result: なし（void）]
# }
func _apply_despawn(npc_id: String) -> void:
	var outcome: Dictionary = FixedMobDespawn.apply(session, persistence, npc_id)
	if not outcome["ok"]:
		return
	if outcome["persistent"] and not outcome["saved"]:
		status.text += " [消滅を保存できませんでした: " + str(outcome["message"]) + "]"


# {
#   責務: [_handle_event: マップイベントの種類に応じて既存のマップ移動・台帳・暗号・教会・持ち物追加(give_item)の入口を呼びます。]
#   処理: [1: マップイベントの種類に応じて既存のマップ移動・台帳・暗号・教会の入口を呼びます。]
#   引数: [
#     event: 探索セッションが返したマップイベント
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _handle_event(event: Dictionary) -> void:
	if event.is_empty():
		status.text = "目の前に調べるものはありません。"
		return
	if event.get("type") == "transition":
		var target: Dictionary = event.get("target", {})
		if open_map(str(target.get("map_id", "")), target):
			status.text = str(event.get("text", "マップを移動しました。"))
	elif event.get("type") == "give_item":
		# 単独の give_item は入手結果の文だけを表示します。event.text は使わないため、本文が二重になりません。
		status.text = _give_item_status(event, _claim_key(event)).strip_edges()
	elif event.get("type") == "message":
		# 編成にいる種族に合う party_texts の文があれば、その文を出します。無ければ text を出します。
		status.text = PartyText.select(event, _party_species_ids())
		# message の後ろに then の give_item を持つイベントは、親の本文の後ろに入手結果の文を足します。
		var item_spec: Variant = event.get("then")
		if item_spec is Dictionary and item_spec.get("type") == "give_item":
			# 一度きりの取得済み記録は「マップID/イベントID」で区別します。idが取れない場合は空にして、入手せず理由を出します。
			status.text += _give_item_status(item_spec, _claim_key(event))
	elif event.get("type") == "shop":
		# 店を開けない時の理由はopen_shopが状態表示へ出すため、ここでは開けた時だけ案内文を出します。
		if open_shop(str(event.get("shop_id", ""))):
			status.text = str(event.get("text", "店に入った。"))
	elif event.get("type") == "open_manager":
		open_owned_roster()
		status.text = "牧場台帳を開きました。Eで編成、編成のPでプリセット。「くわしく見る」から装備・AI・名前を変えられます。"
	elif event.get("type") == "password_spring":
		open_password_input()
	elif event.get("type") == "church":
		register_church(event.get("revive"))
	elif event.get("type") == "inn":
		_use_inn(event)
	elif event.get("type") == "request":
		_handle_request(event)
	elif event.get("type") == PlaceUseContract.TYPE:
		_look_at_place(event)
	elif event.get("type") == FishingContract.EVENT_TYPE or event.get("kind") == FishingContract.EVENT_TYPE:
		_handle_fishing(event)
	elif FarmingContract.is_farming_plot(event):
		_handle_farming_plot(event)
	elif event.get("type") == "wild_contact":
		# 隠れ敵の接触は未移植のため、接触を表すイベントを受けた場合だけ戦闘を始めます。
		# randf()は1.0を返しうるため、契約の「1.0未満」を満たすよう上限を丸めます。
		start_wild_battle(minf(randf(), 0.99999999), minf(randf(), 0.99999999))
	else:
		status.text = "[未移植: %s] %s" % [event.get("type", "event"), event.get("text", "")]
	# 道具を受け取った後に取得済みの記録が変わるため、目印を作り直して表示へ反映します。
	_reload_markers()
	_refresh_view()


# {
#   責務: [_handle_farming_plot: 栽培区画を調べた時の状態を案内します]
#   処理: [1: 区画IDの現在状態と成長段階を調べ、未植付け・成長中・完熟を状態欄へ表示します]
#   引数: [event: 栽培区画イベント（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _handle_farming_plot(event: Dictionary) -> void:
	var info := FarmingContract.plot_info(event)
	var plot_id: String = info["plot_id"]
	if not farming_plots.has(plot_id):
		status.text = "ふかふかの区画（%s）。種を植えることができます。" % info["bed_type"]
		return
	var plot: Dictionary = farming_plots[plot_id]
	var crop_id := str(plot.get("crop_id", ""))
	var crop: Dictionary = farming_crops.get(crop_id, {})
	if crop.is_empty():
		status.text = "不明な作物が植えられています。"
		return
	var growth := FarmingContract.growth_stage(plot, crop, Time.get_unix_time_from_system())
	if growth["ready"]:
		status.text = "%sは完熟しています。いつでも収穫できます。" % crop["name"]
	else:
		status.text = "%sは成長中です（段階 %d/%d）。" % [crop["name"], growth["stage"], growth["stages"]]


# {
#   責務: [_look_at_place: 仕掛けを調べた時に、手がかりか終わった後の文を出します。何も書きません]
#   処理: [
#     1: 定義が不正なら、理由を状態欄に出します
#     2: 一度きりで記録があれば終わった後の文、それ以外は手がかりの文を会話の枠と状態欄へ出します
#   ]
#   引数: [event: use_requirementのイベント（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _look_at_place(event: Dictionary) -> void:
	var parsed: Dictionary = PlaceUseContract.parse(event, _item_names())
	if not parsed["ok"]:
		status.text = PlaceUse.BROKEN_PREFIX + str(parsed["message"])
		return
	var claim_key := _claim_key(event)
	var finished: bool = PlaceUseContract.is_once(event) and _claimed_events().has(claim_key)
	_show_request_text(PlaceUseContract.look_text(event, finished))


# {
#   責務: [_handle_request: 頼みごとを開きます。終わった時は完了の文だけを出し、足りる時は「渡す」「やめる」を出し、足りない時は文と道具の数だけを出します。読めない時は理由を状態文に出し、何も書きません]
#   処理: [
#     1: 待っている頼みごとを消し、保存先と頼みごとの形と識別キーを確かめます
#     2: 所持品を読み、取得済みなら完了の文だけを出して終わります
#     3: 足りない時は文と道具の数を出し、選択肢は出しません
#     4: 足りる時は頼みごとを待たせ、「渡す」「やめる」を出します
#   ]
#   引数: [
#     event: 頼みごとのイベント（Dictionary）
#   ]
#   戻り値: [result: なし（void）。画面の文と待っている頼みごとを更新します]
# }
func _handle_request(event: Dictionary) -> void:
	pending_request = {}
	if persistence == null:
		status.text = "頼みごとを開けません: 保存先がありません。"
		return
	var parsed: Dictionary = RequestContract.parse(event, _item_names())
	if not parsed["ok"]:
		status.text = "頼みごとを開けません: " + str(parsed["message"])
		return
	var claim_key := _claim_key(event)
	if claim_key.is_empty():
		status.text = "頼みごとを開けません: イベントを識別できません。"
		return
	var loaded: Dictionary = Inventory.new(persistence.store, persistence.profile_name).load_items()
	if not loaded["ok"]:
		status.text = "頼みごとを開けません: 持ち物を読めません。 " + str(loaded.get("message", ""))
		return
	var document: Dictionary = loaded["document"]
	var claimed: Dictionary = document.get("claimed_events", {})
	# 渡した後は、お礼の文だけを出します。報酬は二度と入りません。
	if claimed.has(claim_key):
		_show_request_text(str(event.get("claimed_text", "")))
		return
	var body := str(event.get("text", "")) + _progress_text(RequestContract.progress(document, parsed["needs"]))
	if not RequestContract.satisfied(document, parsed["needs"]):
		_show_request_text(body)
		return
	pending_request = {"event": event, "claim_key": claim_key, "request": parsed}
	# 選択肢の順番は「渡す」が0、「やめる」が1です。_on_request_choiceがこの順番を前提にします。
	chrome.show_dialogue("", body, ["渡す", "やめる"])


# {
#   責務: [_on_request_choice: 会話の選択肢が選ばれた時、待っている頼みごとを1回だけ処理します]
#   処理: [
#     1: 待っている頼みごとを取り出して消します。無ければ何もしません
#     2: 「やめる」（順番1）は何も書かず終わります
#     3: 「渡す」は、所持品を読み直して完了し、結果の文を会話の閉じた後に出します
#     4: 成功した時は目印と表示を作り直します
#   ]
#   引数: [
#     index: 選ばれた選択肢の順番（0始まり）（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _on_request_choice(index: int) -> void:
	# 通知を受けたら必ず消し、同じ頼みごとを二度処理しないようにします。
	var pending := pending_request
	pending_request = {}
	if pending.is_empty() or persistence == null or index != 0:
		return
	var result: Dictionary = Inventory.new(persistence.store, persistence.profile_name).complete_request(
		pending["request"], pending["claim_key"]
	)
	if not result["ok"]:
		# 足りなくなっていた時も、何も書かずに理由を出します。
		_show_request_text.call_deferred("頼みごとを渡せません: " + str(result["message"]))
		return
	var event: Dictionary = pending["event"]
	var text := str(event.get("done_text" if result["claimed"] else "claimed_text", "")) + _received_text(result)
	_reload_markers()
	_refresh_view()
	# 会話パネルは、この通知の後で閉じられます。先に出すと閉じる処理で消えるため、閉じた後に出します。
	_show_request_text.call_deferred(text)


# {
#   責務: [_show_request_text: 頼みごとの文を状態欄と会話パネルへ出します]
#   処理: [1: 状態欄へ文を入れ、会話パネルを選択肢なしで開きます]
#   引数: [
#     text: 表示する文（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _show_request_text(text: String) -> void:
	status.text = text
	chrome.show_dialogue("", text)


# {
#   責務: [_on_dialogue_visibility_changed: 会話パネルが閉じたら待っている頼みごとを消し、メニューの有効・無効を更新します]
#   処理: [
#     1: 会話パネルが隠れたら、待っている頼みごとを消します（Escで閉じた時も「やめる」と同じになります）
#     2: 選択肢の表示中に合わせて、メニューボタンの有効・無効を更新します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_dialogue_visibility_changed() -> void:
	if not chrome.dialogue.visible:
		pending_request = {}
	_sync_modal_controls()


# {
#   責務: [_progress_text: 必要な道具ごとの「名前 持っている数/必要な数」を改行でつなぎます]
#   処理: [1: 行ごとに道具の名前と数を並べ、先頭に改行を付けて返します]
#   引数: [
#     rows: RequestContract.progressの並び（Array）
#   ]
#   戻り値: [result: 改行つきの文字列（String）。行が無ければ空文字]
# }
func _progress_text(rows: Array) -> String:
	var names := _item_names()
	var text := ""
	for row: Dictionary in rows:
		text += "\n%s %d/%d" % [names.get(row["item_id"], row["item_id"]), row["have"], row["need"]]
	return text


# {
#   責務: [_received_text: 頼みごとで受け取った道具とお金を、名前と個数の文にします]
#   処理: [
#     1: 受け取った道具を名前と個数で並べます
#     2: 増えたお金があれば、ゴールドの数を足します
#   ]
#   引数: [
#     result: complete_requestの成功結果（Dictionary）
#   ]
#   戻り値: [result: 改行つきの文字列（String）。受け取るものが無ければ空文字]
# }
func _received_text(result: Dictionary) -> String:
	var names := _item_names()
	var parts := PackedStringArray()
	for gain: Dictionary in result["gained"]:
		parts.append("%s %d個" % [names.get(gain["item_id"], gain["item_id"]), int(gain["amount"])])
	if int(result["gold_gained"]) > 0:
		parts.append("%dゴールド" % int(result["gold_gained"]))
	return "" if parts.is_empty() else "\n受け取った: " + ", ".join(parts)


# {
#   責務: [_item_names: 道具と装備の名前を、果物・道具・装備の定義から読みます]
#   処理: [1: 道具の名前の辞書を、ゲームの保存先と同じ場所から読んで返します]
#   引数: []
#   戻り値: [result: 道具IDをキーに、名前を値に持つ辞書（Dictionary）]
# }
func _item_names() -> Dictionary:
	return ItemNameRepository.load_names(repository.root)


# {
#   責務: [_reload_markers: 取得済みの記録を読み、今のマップの目印の配列を作り直します。毎フレームは呼ばれません]
#   処理: [
#     1: 取得済みの記録を読みます（読めなければ空）
#     2: 目印の計算へ、今のマップ・絵の名前・取得済みの記録を渡します
#     3: 各目印に絵の画像を添えて保持します
#   ]
#   引数: []
#   戻り値: [result: なし（void）。field_markersを作り直します]
# }
func _reload_markers() -> void:
	var claimed := _claimed_events()
	field_markers = []
	for marker: Dictionary in FieldMarker.markers(session.world, marker_textures, claimed):
		marker["texture"] = marker_textures[marker["sprite"]]
		field_markers.append(marker)


# {
#   責務: [_claimed_events: 所持品から一度きりのイベントの取得済みの記録を読みます。読めなければ空を返します]
#   処理: [
#     1: 保存先がなければ空を返します
#     2: 所持品を読み、成功した時だけclaimed_eventsを取り出します
#     3: claimed_eventsが辞書でなければ空を返します
#   ]
#   引数: []
#   戻り値: [result: 「マップID/イベントID」をキーに持つ取得済みの記録（Dictionary）]
# }
func _claimed_events() -> Dictionary:
	if persistence == null:
		return {}
	var loaded: Dictionary = Inventory.new(persistence.store, persistence.profile_name).load_items()
	if not loaded["ok"]:
		return {}
	var claimed: Variant = loaded["document"].get("claimed_events", {})
	return claimed if claimed is Dictionary else {}


# {
#   責務: [_use_inn: 回復施設（inn）で味方全員のHP・MPを全快にして保存し、結果を状態表示へ出します。何度でも使え、利用料は無料です]
#   処理: [
#     1: 保存先がなければ失敗として理由を表示します。未保存のHP・MPの更新があれば1回だけ書き直し、書けなければ休ませず理由を表示します
#     2: 現在のセーブを読み、保存済みの全味方の保存値を消す更新（全快）を保存します
#     3: 成功なら所有個体一覧を読み直し、eventのtextまたは既定の文を表示します。保存失敗は理由を表示します（セーブ未作成は回復対象がないので成功扱い）
#   ]
#   引数: [event: 探索セッションが返したinnイベント（Dictionary）]
#   戻り値: [result: なし。画面状態と保存内容を更新します。]
# }
func _use_inn(event: Dictionary) -> void:
	_resource_save_error = ""
	# 保存先がなければ回復を保存できないため、理由を表示して終えます。
	if persistence == null:
		status.text = "[回復できません: 保存先がありません]"
		return
	# 古い保存値を元に回復すると未保存の新しい値が消えるため、先に書き直します。
	var flushed: Dictionary = _pending_resources.flush(persistence)
	if not flushed["ok"] and flushed.get("error") != "not_found":
		_resource_save_error = str(flushed["message"])
		status.text = "[回復できません: HP・MPの保存失敗: " + _resource_save_error + "]"
		return
	# 現在のセーブを読み、保存済みの全味方の保存値を消す更新（全快）を作って保存します。
	var loaded: Dictionary = persistence.load_position()
	var result: Dictionary = loaded
	if loaded["ok"]:
		result = persistence.save_party_resources(SaveContract.heal_updates(loaded["value"]))
	# 保存の結果で分岐します。
	if result["ok"]:
		_refresh_owned_snapshot()
		status.text = str(event.get("text", "体力が回復した。"))
	# not_found（セーブが無い）は保存値が無く全員が全快のため成功扱いにし、それ以外の読込・保存失敗は回復が残らないので失敗として表示します。
	elif result.get("error") == "not_found":
		status.text = str(event.get("text", "体力が回復した。"))
	else:
		_resource_save_error = str(result.get("message", "HP・MPを保存できませんでした。"))
		status.text = "[回復できません: HP・MPの保存失敗: " + _resource_save_error + "]"


# {
#   責務: [_claim_key: 一度きりの入手の取得済み記録に使うキーを、現在のマップIDとイベントIDから作ります]
#   処理: [
#     1: 現在のマップ定義のidと、親イベントのid（thenを持つ場合も親のid）を文字列で取り出します
#     2: どちらかが空なら空文字を返します（呼出し側は入手せず理由を出します）
#     3: 両方あれば「マップID/イベントID」を返します
#   ]
#   引数: [
#     event: 探索セッションが返したマップイベント（Dictionary）
#   ]
#   戻り値: [result: 「マップID/イベントID」。idが取れない場合は空文字（String）]
# }
func _claim_key(event: Dictionary) -> String:
	var map_id := str(session.world.get("id", ""))
	var event_id := str(event.get("id", ""))
	if map_id.is_empty() or event_id.is_empty():
		return ""
	return "%s/%s" % [map_id, event_id]


# {
#   責務: [_give_item_status: give_itemを実行し、失敗した場合だけ状態表示へ足す理由文を返します]
#   処理: [
#     1: 保存先がなければ失敗として理由を返します
#     2: 果物カタログを読み、MapItemEventで持ち物へ加えます
#     3: 成功なら入手文（specのtext）、取得済みなら取得済み文（specのclaimed_text）、失敗なら理由文を返します
#   ]
#   引数: [
#     spec: give_itemのフィールドを持つ辞書
#     claim_key: onceの取得済み記録に使う「マップID/イベントID」（String）
#   ]
#   戻り値: [result: 成功時は空白付きの入手文または空文字、取得済み時は空白付きの取得済み文、失敗時は先頭に空白を付けた理由文（String）]
# }
func _give_item_status(spec: Dictionary, claim_key: String = "") -> String:
	if persistence == null:
		return " [持ち物に加えられません: 保存先がありません]"
	var catalog: Dictionary = FruitCatalog.load_file(repository.root.path_join(FruitCatalog.FRUITS_PATH))
	# 一覧を読めない場合、既知の道具が空だと誤解されないよう理由を明示します。
	if not catalog.get("ok", false) or not catalog.get("items") is Dictionary:
		return " [持ち物に加えられません: 道具の一覧を読めませんでした]"
	var known: Dictionary = catalog["items"]
	var result: Dictionary = MapItemEvent.apply(
		spec, Inventory.new(persistence.store, persistence.profile_name), known, claim_key
	)
	if result["ok"]:
		var key := "claimed_text" if result["already_claimed"] else "text"
		var text := str(spec.get(key, ""))
		return "" if text.is_empty() else " " + text
	return " [持ち物に加えられません: %s]" % result["message"]


# {
#   責務: [_handle_fishing: フィールド上の釣りイベントを実行し、結果メッセージを表示します]
#   処理: [1: randf()を1.0未満へ丸めてattempt_fishing_eventへ委譲し、結果文をstatusへ反映します]
#   引数: [event: マップの釣りイベント（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _handle_fishing(event: Dictionary) -> void:
	var result := attempt_fishing_event(
		event,
		minf(randf(), 0.99999999),
		minf(randf(), 0.99999999),
		minf(randf(), 0.99999999),
	)
	status.text = str(result.get("message", "釣りをできませんでした。"))


# {
#   責務: [attempt_fishing_event: 明示的な乱数入力で釣りイベントを実行し、釣果を所持品へ保存します]
#   処理: [
#     1: repository.load_fishing()で釣り定義を読み、validate_catalogで検証します
#     2: 対象タイルのブロックIDをsession.worldから解決します
#     3: fishing_rodを所持していれば補正IDとして自動選択します（未所持でも基本釣果可能）
#     4: FishingContract.attempt_fishingで判定し、釣れた魚をInventory.gainで保存します
#   ]
#   引数: [
#     event: マップの釣りイベント（Dictionary）
#     success_roll: 成否判定用の乱数（float）
#     pick_roll: 魚種抽選用の乱数（float）
#     size_roll: サイズ決定用の乱数（float）
#     context: 将来条件用の環境コンテキスト（Dictionary）
#     rod_id: 明示的に指定する釣り竿ID。空なら所持品から自動判定（String）
#   ]
#   戻り値: [result: FishingContractの結果に保存成否を反映した辞書（Dictionary）]
# }
func attempt_fishing_event(
	event: Dictionary,
	success_roll: float,
	pick_roll: float,
	size_roll: float,
	context: Dictionary = {},
	rod_id: String = ""
) -> Dictionary:
	var loaded: Dictionary = repository.load_fishing()
	if not loaded.get("ok", false):
		return {"ok": false, "error": "fishing_data_missing", "message": "釣り定義を読めませんでした。"}
	var validated: Dictionary = FishingContract.validate_catalog(loaded["value"])
	if not validated.get("ok", false):
		return validated
	var tile_id := _event_tile_id(event)
	var effective_rod := rod_id
	if effective_rod.is_empty() and persistence != null:
		var inventory := _new_inventory()
		var items_result: Dictionary = inventory.load_items()
		if items_result.get("ok", false) and items_result["items"].get("fishing_rod", 0) > 0:
			effective_rod = "fishing_rod"
	var result: Dictionary = FishingContract.attempt_fishing(
		event,
		tile_id,
		validated["catalog"],
		success_roll,
		pick_roll,
		size_roll,
		context,
		effective_rod,
	)
	if not result.get("ok", false) or not result.get("caught", false):
		return result
	if persistence == null:
		return {"ok": false, "error": "no_persistence", "message": "保存先がありません。"}
	var saved: Dictionary = Inventory.new(persistence.store, persistence.profile_name).gain(
		str(result["fish_id"]), 1
	)
	if not saved.get("ok", false):
		return {
			"ok": false,
			"error": str(saved.get("error", "save_failed")),
			"message": "釣果を保存できませんでした: " + str(saved.get("message", "")),
		}
	result["count"] = int(saved.get("count", 1))
	return result


# {
#   責務: [_event_tile_id: イベント座標のタイルIDを現在のマップから取得します]
#   処理: [1: eventのx/yがマップ範囲内ならtiles[y][x]の文字列を返し、範囲外なら空文字を返します]
#   引数: [event: マップイベント（Dictionary）]
#   戻り値: [result: 対象タイルのブロックID、取得できなければ空文字（String）]
# }
func _event_tile_id(event: Dictionary) -> String:
	var tiles: Variant = session.world.get("tiles")
	if not tiles is Array or not event.has("x") or not event.has("y"):
		return ""
	var tx := int(event["x"])
	var ty := int(event["y"])
	if ty < 0 or ty >= tiles.size():
		return ""
	var row: Variant = tiles[ty]
	if not row is Array or tx < 0 or tx >= row.size():
		return ""
	return str(row[tx])


# {
#   責務: [start_wild_battle: 現在のマップの出現表から野生の敵を一体決め、戦闘シーンを開いて戦闘を始めます]
#   処理: [
#     1: 戦闘中・メッセージ/メニュー/選択肢を含む他のモーダル表示中・出現表なし・パーティなしの場合は始めません（無視してfalseを返します）。未保存のHP・MPの更新があれば1回だけ書き直し、書けなくても続けます。戦闘に出る仲間が全員戦闘不能なら「戦える仲間がいません。」を出してfalseを返します
#     2: WildEncounterで種族とレベルを決め、種族定義から敵の個体レコードを作ります
#     3: 一ラウンド目の参加者順をPython版と同じく乱数で入れ替え、先頭四体までのパーティと敵一体でbattle.tscnを開き、戦闘が終わったらフィールドへ戻します
#     4: 保存先がある場合は、同じプロファイルの所持品を戦闘の道具として渡します
#     5: 戦闘の開始直後に、保存されている味方の現在HP・MPを反映し、決着・逃走・スカウト成功の時に生き残りの値を保存します。保存先があれば敵の種族の仲間化設定を戦闘画面へ渡します
#     6: 勝利時のドロップ表・固定の報酬・敵ごとの所持金の表（種族idから金額への辞書）をdata/items/drops.jsonから読み、戦闘画面へ渡し、戦利品の文に使う道具・装備の名前も渡してから開始します（読めなければ空）
#     7: 戦闘画面の開始に成功した時だけ、図鑑へ戦った記録を足して、図鑑ファイルへ書きます
#     8: 敵のレベルと経験値の設定は、敵のidで引ける形で決着の処理へ渡します
#   ]
#   引数: [
#     pick_roll: 出現種族を選ぶ0以上1未満の乱数値
#     level_roll: レベルを選ぶ0以上1未満の乱数値
#   ]
#   戻り値: [result: 戦闘を始めた場合はtrue]
# }
func start_wild_battle(pick_roll: float, level_roll: float) -> bool:
	if _battle_blocked():
		return false
	var spawns: Variant = session.world.get("spawns", [])
	if not spawns is Array or spawns.is_empty():
		return false
	var picked: Dictionary = WildEncounter.pick(spawns, pick_roll)
	if not picked["ok"]:
		return false
	return _start_battle(picked["spawn"], level_roll, "")


# {
#   責務: [_start_fixed_mob_battle: 戦闘になる固定モブの要求から、その種族とレベルだけの敵で戦闘を始めます]
#   処理: [
#     1: npc_battleの種族とレベル（1〜100）を、下限と上限が同じ出現項目にします
#     2: レベル抽選の乱数を1つ引き、固定モブの個体IDを付けて戦闘の共通処理へ渡します
#   ]
#   引数: [result: 固定モブのtalkが返したnpc_battleの結果（Dictionary）]
#   戻り値: [result: 戦闘を始めた場合はtrue（bool）]
# }
func _start_fixed_mob_battle(result: Dictionary) -> bool:
	var level := clampi(int(result.get("level", 1)), 1, 100)
	var spawn := {"species_id": str(result.get("species_id", "")), "min_level": level, "max_level": level}
	return _start_battle(spawn, minf(randf(), 0.99999999), str(result.get("npc_id", "")))


# {
#   責務: [_battle_blocked: 戦闘を始めてはいけない状態かを返します]
#   処理: [1: 戦闘中・マップ未読込・暗号入力中・他のモーダル表示中のどれかなら真を返します]
#   引数: []
#   戻り値: [result: 戦闘を始められない場合はtrue（bool）]
# }
func _battle_blocked() -> bool:
	if battle_scene != null or session.world.is_empty() or password_session.active:
		return true
	return (
		roster_view.visible
		or party_view.visible
		or preset_view.visible
		or skill_view.visible
		or chrome.menu.visible
		or chrome.choices_open()
	)


# {
#   責務: [_start_battle: 選んだ出現項目の敵一体と、保存済みパーティの先頭四体で戦闘を始めます]
#   処理: [
#     1: パーティが空なら始めず、未保存のHP・MPの更新があれば1回だけ書き直します
#     2: 戦える仲間がいなければ「戦える仲間がいません。」を出して始めません
#     3: 出現項目と地図の文脈から敵の個体レコードを作ります
#     4: 固定モブとの戦闘なら、その個体IDを覚えておきます（勝利後の消滅の判定に使います）
#   ]
#   引数: [
#     spawn: 敵の種族とレベル範囲を持つ出現項目（Dictionary）
#     level_roll: レベルを選ぶ0以上1未満の乱数値（float）
#     fixed_mob_id: 固定モブとの戦闘なら、その個体ID。野生なら空（String）
#   ]
#   戻り値: [result: 戦闘を始めた場合はtrue（bool）]
# }
func _start_battle(spawn: Dictionary, level_roll: float, fixed_mob_id: String) -> bool:
	var allies: Array = _party_records()
	if allies.is_empty():
		return false
	# 書けなくても、所有個体一覧には未保存の値が重なっているので戦闘の結果は変わりません。
	if persistence != null:
		_pending_resources.flush(persistence)
	# 全員が倒れたまま戦闘に入ると即敗北して全快するため、宿屋を通らずに起き上がれないようここで止めます。
	if not _has_standing_ally(allies):
		status.text = "戦える仲間がいません。"
		return false
	var context := str(session.world.get("encounter_context", "normal"))
	var species: Dictionary = repository.load_species(str(spawn.get("species_id", "")))
	var built: Dictionary = WildEncounter.build_enemy(
		spawn, species, allies, context, level_roll, "wild_%d" % Time.get_ticks_usec()
	)
	if not built["ok"]:
		return false
	var battle := BattleSessionApplication.new(repository)
	# Python版は一ラウンド目の参加者をshuffleしてから速度順に並べるため、同速の先後を乱数で決めます。
	var roll := func() -> float: return randf()
	var order: Array = []
	for entry: Dictionary in allies:
		order.append({"side": "allies", "id": entry["monster"]["id"]})
	order.append({"side": "enemies", "id": built["record"]["monster"]["id"]})
	# 戦闘中のラウンド更新と同じFisher-Yatesで、受け取った乱数関数だけを使って入れ替えます。
	for index in range(order.size() - 1, 0, -1):
		var other := clampi(int(float(roll.call()) * (index + 1)), 0, index)
		var held: Dictionary = order[index]
		order[index] = order[other]
		order[other] = held
	if not battle.start_for_play(allies, [built["record"]], order)["ok"]:
		return false
	# 保存されている現在HP・MPがある味方は、開始直後にその値へ反映します（無い味方は全快のままです）。
	if not battle.apply_initial_resources(owned_snapshot.get("party_resources", {}))["ok"]:
		return false
	battle_scene = load(BATTLE_SCENE).instantiate()
	add_child(battle_scene)
	# 敵の絵は、読込済みの種族定義から取り出します。敵の種族を画像一覧へ登録してから取得元を渡します。
	images.species[str(spawn.get("species_id", ""))] = species
	battle_scene.set_portrait_source(Callable(images, "portrait_texture"))
	# 条件付き戦闘セリフの判定に使うため、参加する味方・敵の種族定義を戦闘画面へ渡します。
	var battle_species: Dictionary = {str(species.get("id", spawn.get("species_id", ""))): species}
	for ally_entry: Dictionary in allies:
		var ally_species_id := str(ally_entry.get("monster", {}).get("species_id", ""))
		if not ally_species_id.is_empty() and not battle_species.has(ally_species_id):
			var loaded_ally_species: Dictionary = repository.load_species(ally_species_id)
			if not loaded_ally_species.is_empty():
				battle_species[ally_species_id] = loaded_ally_species
	battle_scene.set_species_data(battle_species)
	# 決着後も戦闘画面は残し、利用者の戻る操作でフィールドへ戻します。
	battle_scene.return_requested.connect(_on_wild_battle_return_requested)
	battle_scene.battle_halted.connect(_on_wild_battle_halted)
	# 逃走は勝敗の経路を通さず、敗北の処理も呼びません。
	battle_scene.battle_escaped.connect(_on_wild_battle_escaped.bind(battle))
	# 味方の現在HP・MPは、決着した時点で保存します（戻る操作を待たず、保存し忘れを防ぎます）。
	# 敵のレベルと種族の経験値設定は戦闘の状態に含まれないため、敵のidで引ける形にして渡します。
	var enemy_record: Dictionary = built["record"]["monster"]
	var enemy_details := {enemy_record["id"]: {"level": enemy_record["level"], "reward": species.get("experience_reward")}}
	# 仲間を書く保存先がある時だけ、種族の設定を渡して「スカウト」を出せるようにします。
	if persistence != null:
		battle_scene.set_recruits({species["id"]: species.get("recruit")})
		battle_scene.battle_scouted.connect(_on_wild_battle_scouted.bind(battle, species, enemy_record["level"]))
	battle_scene.battle_finished.connect(_on_wild_battle_finished.bind(battle, enemy_details))
	# start()が同期的に終了を通知しても結果の文言を上書きしないよう、開始前に文言を設定します。
	var previous_status: String = status.text
	status.text = "%s が現れた。" % built["record"]["monster"]["name"]
	# 道具の消費は、探索位置と同じ保存先のプロファイルへ書きます。
	var inventory: RefCounted = null
	if persistence != null:
		inventory = Inventory.new(persistence.store, persistence.profile_name)
	# 道具の使用に果物カタログが要るため、読めた場合だけ戦闘へ渡します。読めなければ単体回復は拒否されます。
	var fruits: Dictionary = FruitCatalog.load_file(repository.root.path_join(FruitCatalog.FRUITS_PATH))
	if fruits.get("ok", false) and fruits.get("items") is Dictionary:
		battle_scene.set_fruit_catalog(fruits["items"])
	# 勝利時のドロップ表と固定の報酬はdata/items/drops.jsonから読みます。読めなければ空の表で戦闘を続けます。
	var drops: Dictionary = DropTable.load_file(repository.root.path_join(DropTable.DROPS_PATH))
	battle_scene.set_rewards(drops["tables"], drops["fixed"], Callable(), drops["gold"])
	battle_scene.set_item_names(_item_names())
	# 敵の行動は、こうげき・ぼうぎょ・覚えた特技から性格に従って選びます。特技の定義は戦闘開始時に一度だけ読みます。
	var enemy_ai: Dictionary = built["record"]["ai"]
	var skill_document: Dictionary = repository.load_skills().get("value", {})
	var enemy_skill := func(state: Dictionary, ticket: Dictionary) -> String:
		return EnemyAction.choose(
			state, ticket, battle, enemy_ai, skill_document, bool(ticket.get("non_attack_used", false)), roll
		)
	var started: Dictionary = battle_scene.start(battle, enemy_skill, roll, inventory)
	if not started["ok"]:
		_close_battle_scene()
		status.text = previous_status
		return false
	# 戦闘が始まった時点で、野生の種族を図鑑の戦った記録にします。書くのはこの時と保存の成功時だけです。
	monster_book_session.record(str(spawn.get("species_id", "")), MonsterBook.BATTLED)
	monster_book_session.flush()
	_battle_fixed_mob_id = fixed_mob_id
	return true


# {
#   責務: [_party_records: 保存済みパーティの先頭四体を、戦闘Sessionへ渡す個体レコード（monsterとai）にして返します]
#   処理: [1: 所有個体一覧のパーティ項目の先頭四件から、レコードが存在するものだけを取り出します]
#   引数: []
#   戻り値: [result: monsterとaiを持つ辞書の配列（Array）]
# }
func _party_records() -> Array:
	var records: Array = []
	for entry: Dictionary in owned_snapshot.get("party", []).slice(0, 4):
		var record: Variant = entry.get("record")
		if record is Dictionary:
			var member := {"monster": record["monster"].duplicate(true), "ai": record["ai"].duplicate(true)}
			records.append(member)
	return records


# {
#   責務: [_party_species_ids: 編成にいる仲間の種族IDを、_party_recordsの順に配列で返します。仲間で変わる文の判定に使います]
#   処理: [
#     1: _party_recordsの各個体のmonsterからspecies_idを取り出します。取れない個体は飛ばします
#   ]
#   引数: []
#   戻り値: [result: 種族IDの文字列の配列（Array）]
# }
func _party_species_ids() -> Array:
	var species_ids: Array = []
	for member: Dictionary in _party_records():
		var monster: Variant = member.get("monster")
		if monster is Dictionary and monster.get("species_id") is String:
			species_ids.append(monster["species_id"])
	return species_ids


# {
#   責務: [_has_standing_ally: 戦闘に出る仲間に、戦闘不能でない個体が一体でもいるかを返します]
#   処理: [1: 保存値がないか、保存されたHPが1以上の仲間がいれば真にします]
#   引数: [allies: _party_recordsが返した個体レコードの配列（Array）]
#   戻り値: [result: 立っている仲間がいれば真（bool）]
# }
func _has_standing_ally(allies: Array) -> bool:
	var resources: Dictionary = owned_snapshot.get("party_resources", {})
	for entry: Dictionary in allies:
		var saved: Variant = resources.get(entry["monster"]["id"])
		if not saved is Dictionary or int(saved["hp"]) > 0:
			return true
	return false


# {
#   責務: [_on_wild_battle_finished: 決着した戦闘の結果を保存します。勝利では経験値とレベルも保存します]
#   処理: [
#     1: 勝利でなければ、味方の現在HP・MPだけを保存します（敗北は経験値を渡しません）
#     2: 勝利では、書き込む値を一度だけ計算し、HP・MPと個体の順に保存して、失敗した分を戻る時の再試行へ残します
#     3: セーブ未作成（HP・MPの更新が無い）なら、未保存の残りも捨てます
#     4: 個体を保存できた場合は、所有個体一覧を読み直します
#   ]
#   引数: [
#     winner: 勝った陣営（allies/enemies）
#     battle: 決着した戦闘Session application
#     enemy_details: 敵の個体idから{level, reward}への辞書
#   ]
#   戻り値: [result: なし。保存と表示用状態を更新します。]
# }
func _on_wild_battle_finished(winner: String, battle: RefCounted, enemy_details: Dictionary = {}) -> void:
	if winner != "allies":
		_save_battle_resources(battle, winner)
		return
	_resource_save_error = ""
	if persistence == null:
		return
	_victory = VictoryProgress.new(repository, persistence)
	var updates: Dictionary = _victory.prepare(battle.snapshot()["teams"], enemy_details)
	if updates.is_empty():
		_pending_resources.clear()
	else:
		_pending_resources.add(updates)
		_flush_resources_after_battle()
	if _victory.save_pending():
		_refresh_owned_snapshot()


# {
#   責務: [_save_battle_resources: 戦闘Sessionの味方の現在HP・MPを保存し、失敗を表示用に保持します]
#   処理: [
#     1: 保存先がない場合は何もしません
#     2: 勝者（逃走は空）に応じた更新を未保存の残りへ加え、1回書きます
#   ]
#   引数: [
#     battle: 戦闘Session application
#     winner: 勝った陣営（allies/enemies）。逃走は空文字
#   ]
#   戻り値: [result: なし。保存と表示用状態を更新します。]
# }
func _save_battle_resources(battle: RefCounted, winner: String) -> void:
	_resource_save_error = ""
	if persistence == null:
		return
	var allies: Array = battle.snapshot()["teams"]["allies"]
	_pending_resources.add(SaveContract.battle_updates(allies, winner))
	_flush_resources_after_battle()


# {
#   責務: [_flush_resources_after_battle: 戦闘後のHP・MPの残りを1回書き、失敗の理由を表示用に保持します]
#   処理: [
#     1: 残りを1回書きます。書けたら所有個体一覧を読み直します
#     2: セーブ未作成（not_found）は保存対象がないので無視します
#     3: それ以外の失敗は理由を保持し、今の所有個体一覧へ未保存の値を重ねます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _flush_resources_after_battle() -> void:
	_resource_save_error = ""
	var result: Dictionary = _pending_resources.flush(persistence)
	if result["ok"]:
		_refresh_owned_snapshot()
	elif result.get("error") != "not_found":
		_resource_save_error = str(result["message"])
		_overlay_pending_resources()


# {
#   責務: [_on_wild_battle_return_requested: 決着後に利用者が戻ると、残った保存を再試行してから戦闘シーンを閉じ、勝敗の文言をフィールドへ出します]
#   処理: [
#     1: HP・MPの残りがあれば、続けて勝利の個体の保存に失敗した分があれば、戦闘シーンを閉じる前に1回だけ書き直します
#     2: 戦闘シーンを取り除きます
#     3: 全滅（enemies）なら復活地点を選び、使えれば移動して復活の文言を、使えなければ移動せず理由つきの敗北の文言を設定します
#     4: 勝利（allies）なら勝利の文言に、手に入れた経験値とレベル上昇を続けます
#     5: 保存できなかった内容があれば文言の末尾へ追記して表示を更新します
#   ]
#   引数: [winner: 勝った陣営（allies/enemies）]
#   戻り値: [result: なし。画面状態と保存内容を更新します。]
# }
func _on_wild_battle_return_requested(winner: String) -> void:
	var earned := ""
	var failed := ""
	# 戦闘シーンを閉じると消えるため、固定モブとの戦闘かどうかを先に控えます。
	var fixed_mob_id := _battle_fixed_mob_id
	if persistence != null and not _pending_resources.is_empty():
		_flush_resources_after_battle()
	if _victory != null:
		if _victory.has_pending() and _victory.save_pending():
			_refresh_owned_snapshot()
		earned = _victory.message()
		failed = _victory.error_text()
	_close_battle_scene()
	if winner == "enemies":
		_return_after_defeat()
	else:
		status.text = "戦闘に勝利しました。" + earned
		# 勝利した固定モブに消滅の設定があれば、Python版と同じくフィールドへ戻る時に取り除きます。
		_despawn_after_victory(fixed_mob_id)
	if not _resource_save_error.is_empty():
		status.text += "（HP・MPの保存失敗: " + _resource_save_error + "）"
	status.text += failed
	_refresh_view()


# {
#   責務: [_despawn_after_victory: 勝利した固定モブに消滅の設定があれば、フィールドから取り除きます]
#   処理: [
#     1: 固定モブとの戦闘でなければ何もしません
#     2: このマップの固定モブから同じ個体IDを探し、無ければ何もしません
#     3: 消滅の設定がある個体だけ、会話後の消滅と同じ入口で取り除きます
#   ]
#   引数: [npc_id: 戦った固定モブの個体ID。野生との戦闘なら空（String）]
#   戻り値: [result: なし（void）]
# }
func _despawn_after_victory(npc_id: String) -> void:
	if npc_id.is_empty():
		return
	var npc: Dictionary = {}
	for candidate: Dictionary in session.fixed_mobs.npcs:
		if str(candidate.get("id", "")) == npc_id:
			npc = candidate
			break
	if npc.is_empty():
		return
	if not bool(npc.get("despawn_after_interaction", npc.get("despawn_after_talk", false))):
		return
	_apply_despawn(npc_id)


# {
#   責務: [_return_after_defeat: 全滅の後、保存された復活地点へ移し、復活の文言を設定します。使えない時は移動せず敗北の文言に理由を足します]
#   処理: [
#     1: DefeatReturnで復活地点を選びます
#     2: 失敗なら移動せず、「戦闘に敗北しました。」に理由を足して終えます
#     3: 成功なら復活地点のマップへ移動し、移動後に「全滅しました。（地点名）から復活しました。」を設定します
#     4: 復活地点を近くへ移した時だけ、同じ文言の後ろに1行の知らせを足します
#   ]
#   引数: []
#   戻り値: [result: なし。画面状態を更新します。]
# }
func _return_after_defeat() -> void:
	var revive: Dictionary = DefeatReturn.resolve(persistence, repository, blocks)
	if not revive["ok"]:
		status.text = "戦闘に敗北しました。（" + str(revive["message"]) + "）"
		return
	_enter_world(revive["world"], revive["entry"])
	# _enter_worldが文言を変えることがあるため、移動の後に文言を設定します。
	status.text = "全滅しました。%sから復活しました。" % revive["name"]
	if revive.get("relocated", false):
		status.text += " " + str(revive["notice"])


# {
#   責務: [_on_wild_battle_escaped: 味方が逃げ切った戦闘のシーンを閉じ、逃走の文言をフィールドへ出します]
#   処理: [
#     1: 逃走時点の味方の現在HP・MPを保存します（敗北の処理は通しません）
#     2: 保存できなければ、フィールドへ戻る時に1回だけ書き直します
#     3: 戦闘シーンを取り除き、逃走の文言を設定して表示を更新します
#   ]
#   引数: [battle: 逃走した戦闘Session application]
#   戻り値: [result: なし（void）]
# }
func _on_wild_battle_escaped(battle: RefCounted) -> void:
	_save_battle_resources(battle, "")
	if not _resource_save_error.is_empty():
		_flush_resources_after_battle()
	_close_battle_scene()
	status.text = "戦闘から逃げ切った。"
	if not _resource_save_error.is_empty():
		status.text += "（HP・MPの保存失敗: " + _resource_save_error + "）"
	_refresh_view()


# {
#   責務: [_on_wild_battle_scouted: スカウトに成功した戦闘の結果を保存し、戦闘シーンを閉じて結果の文をフィールドへ出します]
#   処理: [
#     1: 味方の現在HP・MPを未保存の更新へ加えます
#     2: 個体の作成と編成の保存を試し、残れば戦闘シーンを閉じる前に1回だけ試し直します
#     3: 編成と一緒に書けなかったHP・MPは、戦闘後の保存と同じ経路で書きます
#     4: 所有個体一覧と図鑑を読み直し、戦闘シーンを閉じて結果の文を出します
#   ]
#   引数: [
#     battle: 戦闘Session application
#     species: 仲間にする敵の種族定義（Dictionary）
#     level: 仲間にする敵のレベル（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _on_wild_battle_scouted(battle: RefCounted, species: Dictionary, level: int) -> void:
	_resource_save_error = ""
	_pending_resources.add(SaveContract.battle_updates(battle.snapshot()["teams"]["allies"], ""))
	var scout := ScoutProgress.new(persistence, species, level, _pending_resources)
	scout.commit()
	if scout.has_pending():
		scout.commit()
	if not _pending_resources.is_empty():
		_flush_resources_after_battle()
	# セーブが無い時に読み直すと、今の一覧が空になるため、読める時だけ読み直します。
	if persistence.load_position()["ok"]:
		_refresh_owned_snapshot()
		monster_book_session.flush()
	_close_battle_scene()
	status.text = scout.message()
	if not _resource_save_error.is_empty():
		status.text += "（HP・MPの保存失敗: " + _resource_save_error + "）"
	_refresh_view()


# {
#   責務: [_on_wild_battle_halted: 戦闘が進行できなくなった場合に戦闘シーンを閉じてフィールドへ戻します]
#   処理: [1: 戦闘シーンを取り除き、理由を表示します]
#   引数: [reason: 停止の理由]
#   戻り値: [result: なし。画面状態を更新します。]
# }
func _on_wild_battle_halted(reason: String) -> void:
	_close_battle_scene()
	status.text = "戦闘を中断しました: " + reason
	_refresh_view()


# {
#   責務: [_close_battle_scene: 開いている戦闘シーンを取り除きます]
#   処理: [1: 戦闘シーンを解放してnullへ戻し、その戦闘の個体の保存の残りも捨てます。HP・MPの残りは持ち続けます]
#   引数: []
#   戻り値: [result: なし。]
# }
func _close_battle_scene() -> void:
	_victory = null
	_battle_fixed_mob_id = ""
	if battle_scene != null:
		battle_scene.queue_free()
		battle_scene = null


# {
#   責務: [register_church: 他のモーダルが閉じている場合だけ教会サービスへ復活地点登録を要求し、結果を表示します。]
#   処理: [1: 他のモーダルが閉じている場合だけ教会サービスへ復活地点登録を要求し、結果を表示します。]
#   引数: [
#     revive: マップの教会イベントが指定する復活地点
#   ]
#   戻り値: [result: 登録の成功・失敗と利用者向け説明を持つDictionary]
# }
func register_church(revive: Variant) -> Dictionary:
	if password_session.active or roster_view.visible or party_view.visible or preset_view.visible:
		return {"ok": false, "error": "modal_active", "message": "画面を閉じてから教会を調べてください。"}
	church_result = church_registration.register(revive)
	status.text = church_result["message"]
	return church_result


# {
#   責務: [open_password_input: 取得サービスの開始状態を確保し、探索入力をリセットして暗号入力画面を開きます。]
#   処理: [1: 取得サービスの開始状態を確保し、探索入力をリセットして暗号入力画面を開きます。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func open_password_input() -> void:
	chrome.dialogue.hide()
	ghost_request = ghost_acquisition.begin()
	acquisition_result = {}
	password_session.open()
	password_outcome = {}
	keyboard.reset()
	password_view.show_snapshot(password_session.snapshot(), true)


# {
#   責務: [append_password: 確定した文字を暗号セッションへ渡し、7文字枠の表示を更新します。]
#   処理: [1: 確定した文字を暗号セッションへ渡し、7文字枠の表示を更新します。]
#   引数: [
#     character: IMEまたは仮想キーで確定した1文字
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func append_password(character: String) -> void:
	password_session.append(character)
	password_view.show_snapshot(password_session.snapshot())


# {
#   責務: [backspace_password: 暗号セッションへ末尾文字の削除を要求し、7文字枠の表示を更新します。]
#   処理: [1: 暗号セッションへ末尾文字の削除を要求し、7文字枠の表示を更新します。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func backspace_password() -> void:
	password_session.backspace()
	password_view.show_snapshot(password_session.snapshot())


# {
#   責務: [submit_password: 暗号セッションへ一致判定を要求し、成功した場合だけ暗号完了シグナルを通知します。]
#   処理: [1: 暗号セッションへ一致判定を要求し、成功した場合だけ暗号完了シグナルを通知します。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func submit_password() -> void:
	if not password_session.submit():
		password_view.show_snapshot(password_session.snapshot())
		return
	_finish_password({"kind": "password_matched"}, "あいことばは一致しました。")


# {
#   責務: [cancel_password: 暗号セッションへ取消を要求し、保存を実行せず入力画面を閉じます。]
#   処理: [1: 暗号セッションへ取消を要求し、保存を実行せず入力画面を閉じます。]
#   引数: []
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func cancel_password() -> void:
	password_session.cancel()
	_finish_password({"kind": "password_cancelled"}, "あいことばの入力をやめました。保存データは変更していません。")


# {
#   責務: [_finish_password: 暗号画面を閉じて移動入力をリセットし、独立コピーの完了結果を通知します。]
#   処理: [1: 暗号画面を閉じて移動入力をリセットし、独立コピーの完了結果を通知します。]
#   引数: [
#     result: 暗号一致または取消の結果
#     text: 暗号画面を閉じた後に表示する結果説明
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _finish_password(result: Dictionary, text: String) -> void:
	password_view.hide()
	keyboard.reset()
	password_outcome = result
	status.text = text
	password_finished.emit(result.duplicate())


# {
#   責務: [_on_password_finished: 暗号が一致した場合だけ取得サービスへ仲間の追加を要求し、保存結果と台帳を更新します。]
#   処理: [1: 暗号が一致した場合だけ取得サービスへ仲間の追加を要求し、保存結果と台帳を更新します。]
#   引数: [
#     result: 暗号完了シグナルが通知した独立コピーの結果
#   ]
#   戻り値: [result: なし。画面状態または要求先を更新します。]
# }
func _on_password_finished(result: Dictionary) -> void:
	if result["kind"] != "password_matched":
		return
	acquisition_result = ghost_acquisition.acquire(ghost_request)
	status.text = acquisition_result["message"]
	_refresh_owned_snapshot()  # Publish verified additions, including explicit partial success.


# {
#   責務: [_refresh_view: 地名と描画用の位置スナップショットを表示層へ渡します。]
#   処理: [
#     1: 変更された地名だけを更新します
#     2: 補間済みのキャラクター位置を描画層へ渡します。
#   ]
#   引数: []
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _refresh_view() -> void:
	# 補間位置は毎フレーム変わるため、地名の再レイアウトだけを抑止します。
	var map_title := str(session.world.get("display_name", ""))
	if title.text != map_title:
		title.text = map_title
	var warning := "" if session.fixed_mobs.warnings.is_empty() else str(session.fixed_mobs.warnings[0])
	if title.tooltip_text != warning:
		title.tooltip_text = warning
	(
		view
		. show_snapshot(
			{
				"map": session.world,
				"blocks": blocks,
				"characters": session.character_snapshot(),
				"player": {"species_id": "hero", "x": session.x, "y": session.y, "direction": session.direction},
				"markers": field_markers,
				"object_definitions": object_definitions,
			},
			images
		)
	)
