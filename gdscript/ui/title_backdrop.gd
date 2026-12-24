# {
#   責務: [title_backdrop: タイトル画面の夜の丘を描きます。空・月・星・起伏のある奥と手前の丘・草の束と、丘の上に立つキャラクターの絵を描きます。クリックとフォーカスは受け取りません]
#   フィールド: [
#     images: 種族の絵を読む窓口（ContentImages）。nullの時はキャラクターを描きません
#     sprites: 描くキャラクターごとの種族ID・絵・画像内の描く範囲・画面上の描く矩形の一覧（Array）
#     drawn_species: 実際に描いた種族IDの一覧（Array）
#     elapsed: 画面を開いてからの経過秒（float）
#     blink_step: 最後に星の明るさを切り替えた秒数（int）
#   ]
# }
extends Control

# 背景は320×180の格子を3倍で描くため、1格子は3pxです。座標と大きさはこの倍数に揃えます。
const CELL := 3
const GRID_COLS := 320
# キャラクターの絵は2倍で描きます。3倍では左右の余白に5人が収まらないためです。絵の1画素は2pxになります。
const SPRITE_SCALE := 2
# 丘の上端の高さを、格子の列ごとに決める折れ点（列、行）です。間は cos の補間で滑らかにつなぎ、整数の行へ丸めます。
# 奥の丘は、左の頂上（列50付近・行118）、谷（列160・行140）、右の頂上（列255付近・行112）の順です。
const BACK_KEYS := [
	Vector2i(0, 128),
	Vector2i(30, 118),
	Vector2i(66, 118),
	Vector2i(160, 140),
	Vector2i(240, 112),
	Vector2i(270, 112),
	Vector2i(319, 124),
]
# 手前の丘は、人物が立つ範囲を平らな台地にします。左の台地は列0〜78、右は列242〜319で、中央は低くなります（列160・行166）。
const FRONT_KEYS := [
	Vector2i(0, 150),
	Vector2i(78, 150),
	Vector2i(160, 166),
	Vector2i(242, 150),
	Vector2i(319, 150),
]
# 7色以内の配色です。空の2段・月・星（暗）と星（明）・奥の丘・手前の丘・手前の丘の縁と草。
const SKY_TOP := Color("#0b1026")
const SKY_LOW := Color("#141b3d")
const MOON := Color("#f4ecc8")
const STAR := Color("#6b7499")
const HILL_BACK := Color("#24365c")
const HILL_FRONT := Color("#17382f")
const GRASS_EDGE := Color("#2f6b4a")
# 空の2段の境目（行60）に入れる市松の行です。上の段の2行と下の段の1行を、1格子おきに入れ替えます。
const SEAM_ROW := 60
const SEAM_ROWS := [58, 59, 60]
# 星は固定の格子の位置に置きます。左上の文字の位置（格子の110〜210列、21〜52行）は避けます。
const STAR_CELLS := [
	Vector2i(6, 5),
	Vector2i(18, 14),
	Vector2i(31, 3),
	Vector2i(44, 24),
	Vector2i(57, 9),
	Vector2i(70, 33),
	Vector2i(83, 6),
	Vector2i(96, 19),
	Vector2i(9, 46),
	Vector2i(25, 58),
	Vector2i(40, 40),
	Vector2i(52, 52),
	Vector2i(64, 64),
	Vector2i(100, 50),
	Vector2i(228, 8),
	Vector2i(244, 20),
	Vector2i(258, 40),
	Vector2i(301, 6),
	Vector2i(314, 30),
	Vector2i(300, 48),
]
# 星のうち、この番号の5個だけが約1秒ごとに明るさを切り替えます。
const BLINK_STARS := [0, 4, 9, 14, 18]
# 月は欠けた三日月にします。明るい円から、右上へずらした円を引きます。
const MOON_CENTER := Vector2i(284, 20)
const MOON_RADIUS := 8
const SHADE_CENTER := Vector2i(288, 17)
const SHADE_RADIUS := 7
# 手前の丘の草の束です。各束は列の位置（左端）で、丘の上端より下の2〜3格子を、縁と同じ色で描きます。
const GRASS_TUFTS := [14, 36, 58, 214, 256, 282, 304]
# キャラクターの置き場所です。leftは絵の左端（px）、groundは足元を乗せる丘（"back"は奥の丘、"front"は手前の丘）です。
# 足元の高さは、絵の中央の列で丘の上端の行を求めて決めます。固定の高さは持ちません。
# 主人公は奥の丘の左の頂上の平らな所に立ち、ゴーストとスライムの間の奥に並びます。頭はパネルの左端（x=220）に掛かりません。
const SLOTS := [
	{"id": "hero", "left": 81, "ground": "back"},
	{"id": "ghost", "left": 9, "ground": "front"},
	{"id": "slime", "left": 123, "ground": "front"},
	{"id": "kadoka", "left": 747, "ground": "front"},
	{"id": "maru", "left": 861, "ground": "front"},
]
var images: RefCounted
var sprites: Array = []
var drawn_species: Array = []
var elapsed := 0.0
var blink_step := 0


# {
#   責務: [_ready: 背景を画面全体へ広げ、クリックとフォーカスを受け取らない設定にします]
#   処理: [
#     1: 画面全体へ広げ、マウスとフォーカスを無視する設定にします
#     2: 絵のピクセルを最近傍で描くようにします
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 背景は操作を受け取らず、Tabのフォーカス先にもなりません。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


# {
#   責務: [setup: 種族の絵を読み、丘の高さから足元を決めて、丘の上に描くキャラクターを決めます。絵が読めない種族は飛ばします]
#   処理: [
#     1: 置き場所の一覧を順に、種族の正面の絵を読みます。絵がない種族は飛ばします
#     2: 絵の不透明な部分の範囲を測り、その範囲だけを2倍の矩形にします
#     3: 絵の中央の列で、乗せる丘の上端の行を求め、足元をその上端に揃えます
#     4: 描いた種族の一覧を更新し、描き直しを要求します
#   ]
#   引数: [source: 種族の絵を読む窓口（ContentImages。nullの時は絵を描きません）]
#   戻り値: [result: なし]
# }
func setup(source: RefCounted) -> void:
	images = source
	sprites.clear()
	drawn_species.clear()
	if images != null:
		for slot: Dictionary in SLOTS:
			var species_id := str(slot["id"])
			var texture: Variant = images.character_texture(species_id, "front")
			if not texture is Texture2D:
				continue
			# 絵の下端には透明な部分があるため、不透明な範囲だけを使って足元を地面に合わせます。
			var used := Rect2i(Vector2i.ZERO, texture.get_size())
			var image: Image = texture.get_image()
			if image != null and not image.is_empty():
				var measured := image.get_used_rect()
				if measured.size.x > 0 and measured.size.y > 0:
					used = measured
			var dest_size := Vector2(used.size) * SPRITE_SCALE
			var left := float(slot["left"])
			# 絵の中央の列の丘の上端を、足元の高さとして使います。
			var center_col := clampi(floori((left + dest_size.x / 2.0) / CELL), 0, GRID_COLS - 1)
			var ground_row := _back_row(center_col) if slot["ground"] == "back" else _front_row(center_col)
			var feet := float(ground_row * CELL)
			var dest := Rect2(left, feet - dest_size.y, dest_size.x, dest_size.y)
			sprites.append({"id": species_id, "texture": texture, "source": Rect2(used), "dest": dest})
			drawn_species.append(species_id)
	queue_redraw()


# {
#   責務: [_process: 星の明るさを約1秒ごとに切り替えるため、経過を数えて切り替わる時だけ描き直します]
#   処理: [
#     1: 経過秒を足します
#     2: 秒の番号が変わった時だけ描き直しを要求します
#   ]
#   引数: [delta: 前のフレームからの経過秒（float）]
#   戻り値: [result: なし]
# }
func _process(delta: float) -> void:
	elapsed += delta
	var step := floori(elapsed)
	if step != blink_step:
		blink_step = step
		queue_redraw()


# {
#   責務: [_draw: 空・星・月・奥の丘・手前の丘・草・キャラクターの順に、背景の全体を描きます]
#   処理: [
#     1: 二段の空と、その境目の市松を描きます
#     2: 星と月を描きます
#     3: 奥の丘、手前の丘（上端の縁つき）、草の束を描きます
#     4: キャラクターの絵を、丘の上へ描きます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _draw() -> void:
	draw_rect(Rect2(0, 0, 960, 180), SKY_TOP)
	draw_rect(Rect2(0, 180, 960, 360), SKY_LOW)
	_draw_sky_seam()
	_draw_stars()
	_draw_moon()
	for col in GRID_COLS:
		var back_top := _back_row(col) * CELL
		draw_rect(Rect2(col * CELL, back_top, CELL, 540 - back_top), HILL_BACK)
	for col in GRID_COLS:
		var front_top := _front_row(col) * CELL
		draw_rect(Rect2(col * CELL, front_top, CELL, CELL), GRASS_EDGE)
		draw_rect(Rect2(col * CELL, front_top + CELL, CELL, 540 - front_top - CELL), HILL_FRONT)
	_draw_tufts()
	for sprite: Dictionary in sprites:
		draw_texture_rect_region(sprite["texture"], sprite["dest"], sprite["source"])


# {
#   責務: [_draw_sky_seam: 空の二段の境目を、1格子おきの市松で馴染ませます]
#   処理: [
#     1: 境目の数行を列ごとに見て、行と列の偶奇で、その段の色か隣の段の色かを選びます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _draw_sky_seam() -> void:
	for row: int in SEAM_ROWS:
		var base := SKY_TOP if row < SEAM_ROW else SKY_LOW
		var other := SKY_LOW if row < SEAM_ROW else SKY_TOP
		for col in GRID_COLS:
			var color := other if (col + row) % 2 == 0 else base
			draw_rect(Rect2(col * CELL, row * CELL, CELL, CELL), color)


# {
#   責務: [_draw_tufts: 手前の丘の草を、縁と同じ色の2〜3格子の小さな束で描きます]
#   処理: [
#     1: 草の束ごとに、丘の上端から2〜3格子下の位置へ、3つの格子を描きます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _draw_tufts() -> void:
	for col: int in GRASS_TUFTS:
		var base := _front_row(col + 1)
		draw_rect(Rect2(col * CELL, (base + 2) * CELL, CELL, CELL), GRASS_EDGE)
		draw_rect(Rect2((col + 1) * CELL, (base + 3) * CELL, CELL, CELL), GRASS_EDGE)
		draw_rect(Rect2((col + 2) * CELL, (base + 2) * CELL, CELL, CELL), GRASS_EDGE)


# {
#   責務: [_draw_stars: 固定の位置の星を描き、選んだ5個だけを秒ごとに明るさを切り替えます]
#   処理: [
#     1: 星の位置を順に、1格子の点で描きます
#     2: 明滅の5個は、秒の番号と番号の偶奇で明るさを決めます。ほかは暗い色のままです
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _draw_stars() -> void:
	for index in STAR_CELLS.size():
		var cell: Vector2i = STAR_CELLS[index]
		var color := STAR
		# 乱数を使わず、番号の偶奇で明るさを順に切り替えます。
		if BLINK_STARS.has(index) and (blink_step + index) % 2 == 0:
			color = MOON
		draw_rect(Rect2(cell.x * CELL, cell.y * CELL, CELL, CELL), color)


# {
#   責務: [_draw_moon: 右上の欠けた三日月を、格子の行ごとの矩形の段で描きます]
#   処理: [
#     1: 月の円の範囲を行ごとに走査し、欠けの円に入らない列を続きの矩形にまとめます
#     2: まとめた矩形を月の色で描きます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _draw_moon() -> void:
	for row in range(-MOON_RADIUS, MOON_RADIUS + 1):
		var run_start := 0
		var in_run := false
		for col in range(-MOON_RADIUS, MOON_RADIUS + 2):
			var lit := col <= MOON_RADIUS and _moon_lit(col, row)
			if lit and not in_run:
				run_start = col
				in_run = true
			elif not lit and in_run:
				_fill_moon_run(row, run_start, col)
				in_run = false


# {
#   責務: [_moon_lit: 月の円の中で、欠けの円に隠れていない格子かを判定します]
#   処理: [
#     1: 月の中心からの距離が半径以内かを確かめます
#     2: 欠けの円の中心からの距離が半径より外かを確かめます
#   ]
#   引数: [
#     dx: 月の中心からの列の差（int）
#     dy: 月の中心からの行の差（int）
#   ]
#   戻り値: [result: 三日月の明るい部分ならtrue（bool）]
# }
func _moon_lit(dx: int, dy: int) -> bool:
	var on_disc := dx * dx + dy * dy <= MOON_RADIUS * MOON_RADIUS
	var shade_dx := MOON_CENTER.x + dx - SHADE_CENTER.x
	var shade_dy := MOON_CENTER.y + dy - SHADE_CENTER.y
	var shaded := shade_dx * shade_dx + shade_dy * shade_dy <= SHADE_RADIUS * SHADE_RADIUS
	return on_disc and not shaded


# {
#   責務: [_fill_moon_run: 月の行の続いた格子を、一つの矩形として描きます]
#   処理: [1: 列の範囲を画面の座標へ直して、月の色で塗ります]
#   引数: [
#     row: 月の中心からの行の差（int）
#     start_col: 続きの始まりの列の差（int）
#     end_col: 続きの終わりの次の列の差（int）
#   ]
#   戻り値: [result: なし]
# }
func _fill_moon_run(row: int, start_col: int, end_col: int) -> void:
	draw_rect(
		Rect2((MOON_CENTER.x + start_col) * CELL, (MOON_CENTER.y + row) * CELL, (end_col - start_col) * CELL, CELL), MOON
	)


# {
#   責務: [_back_row: 奥の丘の上端の行を、列ごとに折れ点の間を cos の補間で求めて整数の行へ丸めて返します]
#   処理: [1: BACK_KEYS で列の前後の折れ点を選び、_smooth_row で行を求めます]
#   引数: [col: 格子の列（int）]
#   戻り値: [result: 上端の行（int）]
# }
func _back_row(col: int) -> int:
	return _smooth_row(BACK_KEYS, col)


# {
#   責務: [_front_row: 手前の丘の上端の行を、列ごとに折れ点の間を cos の補間で求めて整数の行へ丸めて返します]
#   処理: [1: FRONT_KEYS で列の前後の折れ点を選び、_smooth_row で行を求めます]
#   引数: [col: 格子の列（int）]
#   戻り値: [result: 上端の行（int）]
# }
func _front_row(col: int) -> int:
	return _smooth_row(FRONT_KEYS, col)


# {
#   責務: [_smooth_row: 折れ点（列、行）の列を滑らかにつないだ、指定列の行を返します]
#   処理: [
#     1: 指定列を含む2つの折れ点を探します。見つからない時は最後の折れ点の行を返します
#     2: 2点の間の割合を cos で緩やかにし、行を線形に補間して、整数の行へ丸めます
#   ]
#   引数: [
#     keys: 折れ点（Vector2i（列、行））の配列（Array）
#     col: 格子の列（int）
#   ]
#   戻り値: [result: 丸めた行（int）]
# }
func _smooth_row(keys: Array, col: int) -> int:
	for index in keys.size() - 1:
		var start: Vector2i = keys[index]
		var end: Vector2i = keys[index + 1]
		if col <= end.x:
			var t := clampf(float(col - start.x) / float(end.x - start.x), 0.0, 1.0)
			var weight := (1.0 - cos(PI * t)) / 2.0
			return roundi(lerpf(float(start.y), float(end.y), weight))
	return keys[keys.size() - 1].y
