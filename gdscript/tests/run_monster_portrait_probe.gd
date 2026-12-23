# {
#   責務: [run_monster_portrait_probe: 敵の絵の倍率計算・表示・画像なしの扱い・絵を足しても画面の下端が変わらないことを、実Godotで検証します。]
#   フィールド: [failures: 失敗した期待動作の説明一覧]
# }
extends SceneTree

const Style = preload("res://ui/pixel_theme.gd")
const MonsterPortrait = preload("res://ui/monster_portrait.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します。]
#   処理: [1: 検査本体を遅延実行します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_member: 検査用の個体snapshotを、種族idを指定して作ります。]
#   処理: [1: 指定の値でidentity・stats・hp・mp・fled・aliveを組み立てます。]
#   引数: [
#     id: 個体id
#     species_id: 種族id（絵の取得に使う）
#     member_name: 表示名
#     hp: 現在HP
#     fled: 逃走済みか
#   ]
#   戻り値: [result: 個体snapshot]
# }
func _member(id: String, species_id: String, member_name: String, hp: int, fled: bool = false) -> Dictionary:
	return {
		"identity": {"id": id, "species_id": species_id, "name": member_name},
		"stats": {"hp": 30, "mp": 10},
		"hp": hp,
		"mp": 5,
		"fled": fled,
		"alive": hp > 0 and not fled,
	}


# {
#   責務: [_picture: 検査用の64×64の絵を作ります。]
#   処理: [1: 不透明な単色の画像を作り、テクスチャにします。]
#   引数: []
#   戻り値: [result: 検査用のテクスチャ（ImageTexture）]
# }
func _picture() -> ImageTexture:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.6, 0.9, 1.0))
	return ImageTexture.create_from_image(image)


# {
#   責務: [_build: 戦闘画面を960×540の表示域へ置き、取得元が有効なら渡します。]
#   処理: [
#     1: 作業用の面を作り、テーマと戦闘画面を追加します
#     2: 取得元が有効な時だけ絵の取得元を渡します
#   ]
#   引数: [
#     source: 絵の取得元（Callable）。無効なら渡しません
#   ]
#   戻り値: [result: 作業用の面と戦闘画面の組（Dictionary）]
# }
func _build(source: Callable) -> Dictionary:
	var surface := Control.new()
	root.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.theme = Style.create()
	var view = load("res://ui/battle_view.gd").new()
	surface.add_child(view)
	if source.is_valid():
		view.set_portrait_source(source)
	return {"surface": surface, "view": view}


# {
#   責務: [_settle: 配置が確定するまで数フレーム待ちます。]
#   処理: [1: 2フレーム待ちます。]
#   引数: []
#   戻り値: [result: なし]
# }
func _settle() -> void:
	await process_frame
	await process_frame


# {
#   責務: [_portraits: 枠の子孫にある絵の表示部品を、見つけた順に集めます。]
#   処理: [1: 子孫を順にたどり、MonsterPortraitの表示部品を集めます。]
#   引数: [node: 探す枠]
#   戻り値: [result: 絵の表示部品の一覧]
# }
func _portraits(node: Node) -> Array:
	var found: Array = []
	for child in node.get_children():
		if child is MonsterPortrait:
			found.append(child)
		found.append_array(_portraits(child))
	return found


# {
#   責務: [_run: 倍率計算・絵の表示・画像なしの扱い・絵の有無による画面下端の差がないことを確認します。]
#   処理: [
#     1: 倍率の境界を確かめます
#     2: 生きた敵に絵が付き、絵のない敵や画像が読めない時は絵だけが省かれることを確かめます
#     3: 味方4体・敵2体で、絵あり・なしの画面下端が同じで960×540に収まることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)

	_check(MonsterPortrait.scale_for(Vector2i(64, 64), Vector2(200, 100)) == 1, "高さ100では1倍")
	_check(MonsterPortrait.scale_for(Vector2i(64, 64), Vector2(191, 191)) == 2, "191×191では2倍（3倍は192で入らない）")
	_check(MonsterPortrait.scale_for(Vector2i(64, 64), Vector2(192, 192)) == 3, "192×192で3倍")
	_check(MonsterPortrait.scale_for(Vector2i(64, 64), Vector2(1000, 1000)) == 3, "空きが大きくても最大3倍")
	_check(MonsterPortrait.scale_for(Vector2i(64, 64), Vector2(63, 500)) == 0, "1倍にも入らない時は描かない（0）")
	_check(MonsterPortrait.scale_for(Vector2i(0, 0), Vector2(100, 100)) == 0, "大きさ0の絵は描かない")
	_check(MonsterPortrait.scale_for(Vector2i(32, 16), Vector2(96, 40)) == 2, "非正方形の絵は幅と高さの両方で判断する")

	var picture := _picture()
	var with_picture := func(species_id: String) -> Variant: return picture if species_id == "slime" else null
	var built := _build(with_picture)
	var view = built["view"]
	await _settle()
	(
		view
		. show_state(
			{
				"teams":
				{
					"enemies":
					[_member("e1", "slime", "スライム", 30), _member("e2", "slime", "スライム", 0), _member("e3", "ghost", "おばけ", 30)],
					"allies": [_member("a1", "hero", "ゆうしゃ", 30)],
				},
			},
			{},
			["こうげき"],
			[],
		)
	)
	await _settle()
	_check(view.enemy_cards.size() == 3, "敵3体を表示")
	var first_portraits := _portraits(view.enemy_cards[0])
	_check(first_portraits.size() == 1, "生きた敵に絵が1つ付く")
	if first_portraits.size() == 1:
		var portrait: Control = first_portraits[0]
		_check(portrait.size.x > 0.0 and portrait.size.y > 0.0, "絵の表示部品が枠の空きを使う")
		_check(portrait.modulate.a == 1.0, "生きた敵の絵は薄くしない")
	var fallen := _portraits(view.enemy_cards[1])
	_check(fallen.size() == 1 and is_equal_approx(fallen[0].modulate.a, 0.35), "倒れた敵の絵は薄く描く")
	_check(_portraits(view.enemy_cards[2]).is_empty(), "絵のない種族の敵は絵を省く")
	_check(_portraits(view.ally_rows[0]).is_empty(), "味方には絵を出さない")
	built["surface"].queue_free()
	await process_frame

	# 画像が読めない（取得元がnullを返す）場合も、戦闘画面は敵と味方の枠を表示します。
	var unreadable := _build(func(_species_id: String) -> Variant: return null)
	var none_view = unreadable["view"]
	await _settle()
	(
		none_view
		. show_state(
			{"teams": {"enemies": [_member("e1", "slime", "スライム", 30)], "allies": [_member("a1", "hero", "ゆうしゃ", 30)]}},
			{},
			["こうげき", "にげる"],
			[],
		)
	)
	await _settle()
	_check(none_view.enemy_cards.size() == 1 and none_view.command_buttons.size() == 2, "画像なしでも敵・コマンドを表示")
	_check(_portraits(none_view.enemy_cards[0]).is_empty(), "画像なしの敵に絵を出さない")
	unreadable["surface"].queue_free()
	await process_frame

	# 味方4体・敵2体（通常の長さの名前）で、絵の有無によって下端が変わらないことを確かめます。
	var crowded := {
		"teams":
		{
			"enemies": [_member("e1", "slime", "スライム", 30), _member("e2", "slime", "スライム", 30)],
			"allies":
			[
				_member("a1", "hero", "ゆうしゃ", 30),
				_member("a2", "hero", "まほう", 30),
				_member("a3", "hero", "せんし", 30),
				_member("a4", "hero", "ぼうけん", 30),
			],
		},
	}
	var bottom_without := await _bottom_edges(Callable(), crowded)
	var bottom_with := await _bottom_edges(with_picture, crowded)
	_check(bottom_without.size() == 3, "絵なしの下端を3か所測る")
	if bottom_without.size() == bottom_with.size():
		for index in bottom_without.size():
			_check(
				is_equal_approx(bottom_without[index], bottom_with[index]),
				"絵を足しても下端の%d番目が変わらない（絵なし%s・絵あり%s）" % [index, bottom_without[index], bottom_with[index]]
			)
	var inside := bottom_with.size() == 3
	for edge in bottom_with:
		inside = inside and edge <= 540.0
	_check(inside, "味方4体・敵2体でも画面の下端が540以内（絵あり%s）" % [bottom_with])

	print(
		"KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"ok": failures.is_empty(), "failures": failures}))
	)
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_bottom_edges: 指定の取得元で戦闘画面を作り、コマンド・味方・ログの下端を測ります。]
#   処理: [
#     1: 取得元つきの戦闘画面を作り、状態を表示します
#     2: 最後のコマンド・最後の味方の枠・ログの下端を測ります
#     3: 面を破棄します
#   ]
#   引数: [
#     source: 絵の取得元（Callable）。無効なら絵を渡しません
#     state: 表示するsnapshot（Dictionary）
#   ]
#   戻り値: [result: 下端の値の一覧（PackedFloat32Array）]
# }
func _bottom_edges(source: Callable, state: Dictionary) -> PackedFloat32Array:
	var built := _build(source)
	var view = built["view"]
	await _settle()
	view.show_state(state, {}, ["こうげき", "ぼうぎょ", "とくぎ", "にげる"], ["1", "2", "3"])
	await _settle()
	var edges := PackedFloat32Array()
	if view.command_buttons.size() == 4 and view.ally_rows.size() == 4:
		edges.append(view.command_buttons[3].get_global_rect().end.y)
		edges.append(view.ally_rows[3].get_global_rect().end.y)
		edges.append(view.log_label.get_global_rect().end.y)
	built["surface"].queue_free()
	await process_frame
	return edges


# {
#   責務: [_check: 条件が偽なら失敗一覧へ説明を追加します。]
#   処理: [1: 偽の時だけ説明を追加します。]
#   引数: [
#     condition: 期待する条件
#     message: 失敗時の説明
#   ]
#   戻り値: [result: なし]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
