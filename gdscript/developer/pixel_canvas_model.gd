# {
#   責務: [pixel_canvas_model: 任意の幅・高さに対応するドット絵キャンバス状態と描画・補間・履歴・PNG入出力を管理する純粋モデルです]
#   フィールド: [
#     _width: 現在のキャンバス幅（ピクセル数）
#     _height: 現在のキャンバス高さ（ピクセル数）
#     _image: RGBA8形式で画素を保持するImage
#     _undo_stack: Undo用のスナップショット履歴配列
#     _redo_stack: Redo用のスナップショット履歴配列
#   ]
# }
class_name PixelCanvasModel
extends RefCounted

var _width: int = 16
var _height: int = 16
var _image: Image
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []


# {
#   責務: [_init: 既定サイズ16x16の透明キャンバスで初期化します]
#   処理: [1: setupを呼び出してRGBA8 Imageを生成します]
#   引数: []
#   戻り値: [result: なし]
# }
func _init() -> void:
	setup(16, 16, Color(0, 0, 0, 0))


# {
#   責務: [setup: 指定サイズのRGBA8キャンバスを新規生成し、履歴を初期化します]
#   処理: [
#     1: 幅・高さが1以上であることを検証します（上限は設けません）
#     2: 指定色で塗りつぶしたImageを生成し、Undo/Redoスタックを空にします
#   ]
#   引数: [
#     new_width: キャンバス幅（int）
#     new_height: キャンバス高さ（int）
#     fill_color: 初期塗りつぶし色（Color）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func setup(new_width: int, new_height: int, fill_color: Color = Color(0, 0, 0, 0)) -> Dictionary:
	if new_width < 1 or new_height < 1:
		return {
			"ok": false,
			"error": "キャンバスサイズは幅・高さとも1以上である必要があります。",
		}
	_width = new_width
	_height = new_height
	_image = Image.create(_width, _height, false, Image.FORMAT_RGBA8)
	_image.fill(fill_color)
	_undo_stack.clear()
	_redo_stack.clear()
	return {"ok": true, "error": ""}


# {
#   責務: [get_width: 現在のキャンバス幅を返します]
#   処理: [1: _widthを返します]
#   引数: []
#   戻り値: [result: キャンバス幅（int）]
# }
func get_width() -> int:
	return _width


# {
#   責務: [get_height: 現在のキャンバス高さを返します]
#   処理: [1: _heightを返します]
#   引数: []
#   戻り値: [result: キャンバス高さ（int）]
# }
func get_height() -> int:
	return _height


# {
#   責務: [is_in_bounds: 指定座標がキャンバス範囲内か判定します]
#   処理: [1: 0<=x<_widthかつ0<=y<_heightを返します]
#   引数: [
#     x: X座標（int）
#     y: Y座標（int）
#   ]
#   戻り値: [result: 範囲内ならtrue（bool）]
# }
func is_in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < _width and y < _height


# {
#   責務: [get_pixel: 指定座標のピクセル色を取得します]
#   処理: [1: 範囲内ならImage.get_pixel、範囲外なら透明色を返します]
#   引数: [
#     x: X座標（int）
#     y: Y座標（int）
#   ]
#   戻り値: [result: 該当座標の色（Color）]
# }
func get_pixel(x: int, y: int) -> Color:
	if not is_in_bounds(x, y):
		return Color(0, 0, 0, 0)
	return _image.get_pixel(x, y)


# {
#   責務: [pick_color: スポイト操作として指定座標の色を取得します]
#   処理: [1: get_pixelへ委譲して色を返します]
#   引数: [
#     x: X座標（int）
#     y: Y座標（int）
#   ]
#   戻り値: [result: 採取した色（Color）]
# }
func pick_color(x: int, y: int) -> Color:
	return get_pixel(x, y)


# {
#   責務: [set_pixel: 指定座標へ色を描画し、必要に応じてUndo履歴を記録します]
#   処理: [
#     1: 範囲外または同色の場合は何もしません
#     2: record_undoが真ならスナップショットを保存してRedoを破棄します
#     3: ピクセルを更新してtrueを返します
#   ]
#   引数: [
#     x: X座標（int）
#     y: Y座標（int）
#     color: 描画色（Color）
#     record_undo: 変更前にUndoスナップショットを積むか（bool）
#   ]
#   戻り値: [result: 画素が変化したか（bool）]
# }
func set_pixel(x: int, y: int, color: Color, record_undo: bool = true) -> bool:
	if not is_in_bounds(x, y):
		return false
	if _colors_equal(_image.get_pixel(x, y), color):
		return false
	if record_undo:
		push_undo_snapshot()
	_image.set_pixel(x, y, color)
	return true


# {
#   責務: [draw_line: Bresenhamアルゴリズムで2点間を連続ピクセル補間描画します]
#   処理: [
#     1: 始点から終点までの整数グリッド座標をBresenham法で列挙します
#     2: 実際に変化した画素がある場合のみUndoスナップショットを1回記録します
#     3: 変化した画素数を返します
#   ]
#   引数: [
#     x0: 始点X座標（int）
#     y0: 始点Y座標（int）
#     x1: 終点X座標（int）
#     y1: 終点Y座標（int）
#     color: 描画色（Color）
#     record_undo: 描画前にUndoスナップショットを積むか（bool）
#   ]
#   戻り値: [result: 塗り替えた画素数（int）]
# }
func draw_line(x0: int, y0: int, x1: int, y1: int, color: Color, record_undo: bool = true) -> int:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var cx := x0
	var cy := y0
	var changed := 0
	var snapshot_saved := false
	while true:
		if is_in_bounds(cx, cy) and not _colors_equal(_image.get_pixel(cx, cy), color):
			if record_undo and not snapshot_saved:
				push_undo_snapshot()
				snapshot_saved = true
			_image.set_pixel(cx, cy, color)
			changed += 1
		if cx == x1 and cy == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			cx += sx
		if e2 <= dx:
			err += dx
			cy += sy
	return changed


# {
#   責務: [flood_fill: 開始座標と同色の連結領域を反復探索で塗りつぶします]
#   処理: [
#     1: 開始点が範囲外、または対象色と塗り色が同じなら0を返します
#     2: スタックベースの4近傍探索で対象画素を塗り替えます（再帰オーバーフローを回避）
#     3: 塗り替えた画素数を返します
#   ]
#   引数: [
#     start_x: 開始X座標（int）
#     start_y: 開始Y座標（int）
#     fill_color: 塗りつぶし色（Color）
#     record_undo: 変更前にUndoスナップショットを積むか（bool）
#   ]
#   戻り値: [result: 塗り替えた画素数（int）]
# }
func flood_fill(start_x: int, start_y: int, fill_color: Color, record_undo: bool = true) -> int:
	if not is_in_bounds(start_x, start_y):
		return 0
	var target_color := _image.get_pixel(start_x, start_y)
	if _colors_equal(target_color, fill_color):
		return 0
	if record_undo:
		push_undo_snapshot()
	var stack: Array[Vector2i] = [Vector2i(start_x, start_y)]
	var changed := 0
	while not stack.is_empty():
		var pt: Vector2i = stack.pop_back()
		if not is_in_bounds(pt.x, pt.y):
			continue
		if not _colors_equal(_image.get_pixel(pt.x, pt.y), target_color):
			continue
		_image.set_pixel(pt.x, pt.y, fill_color)
		changed += 1
		stack.append(Vector2i(pt.x + 1, pt.y))
		stack.append(Vector2i(pt.x - 1, pt.y))
		stack.append(Vector2i(pt.x, pt.y + 1))
		stack.append(Vector2i(pt.x, pt.y - 1))
	return changed


# {
#   責務: [clear: キャンバス全体を指定色で塗りつぶします]
#   処理: [
#     1: record_undoが真なら現在のスナップショットを保存します
#     2: Image.fillで全体を塗りつぶします
#   ]
#   引数: [
#     fill_color: 塗りつぶし色（Color）
#     record_undo: 変更前にUndoスナップショットを積むか（bool）
#   ]
#   戻り値: [result: なし]
# }
func clear(fill_color: Color = Color(0, 0, 0, 0), record_undo: bool = true) -> void:
	if record_undo:
		push_undo_snapshot()
	_image.fill(fill_color)


# {
#   責務: [resize: 既存の左上画素を保持したままキャンバスサイズを変更します]
#   処理: [
#     1: 新しい幅・高さが1以上であることを検証します
#     2: 変更前スナップショットを保存し、新Imageへ重なり領域をblit_rectで転写します
#   ]
#   引数: [
#     new_width: 新しいキャンバス幅（int）
#     new_height: 新しいキャンバス高さ（int）
#     fill_color: 拡張領域の背景色（Color）
#     record_undo: 変更前にUndoスナップショットを積むか（bool）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func resize(new_width: int, new_height: int, fill_color: Color = Color(0, 0, 0, 0), record_undo: bool = true) -> Dictionary:
	if new_width < 1 or new_height < 1:
		return {
			"ok": false,
			"error": "リサイズ後のサイズは幅・高さとも1以上である必要があります。",
		}
	if record_undo:
		push_undo_snapshot()
	var next_img := Image.create(new_width, new_height, false, Image.FORMAT_RGBA8)
	next_img.fill(fill_color)
	var copy_w := mini(_width, new_width)
	var copy_h := mini(_height, new_height)
	next_img.blit_rect(_image, Rect2i(0, 0, copy_w, copy_h), Vector2i(0, 0))
	_width = new_width
	_height = new_height
	_image = next_img
	return {"ok": true, "error": ""}


# {
#   責務: [push_undo_snapshot: 現在のサイズと画素データをUndoスタックへ保存しRedoスタックをクリアします]
#   処理: [1: _make_snapshotの結果を_undo_stackへ追記し、_redo_stackを空にします]
#   引数: []
#   戻り値: [result: なし]
# }
func push_undo_snapshot() -> void:
	_undo_stack.append(_make_snapshot())
	_redo_stack.clear()


# {
#   責務: [can_undo: Undo可能な履歴が存在するか返します]
#   処理: [1: _undo_stackが非空かを返します]
#   引数: []
#   戻り値: [result: Undo可能ならtrue（bool）]
# }
func can_undo() -> bool:
	return not _undo_stack.is_empty()


# {
#   責務: [can_redo: Redo可能な履歴が存在するか返します]
#   処理: [1: _redo_stackが非空かを返します]
#   引数: []
#   戻り値: [result: Redo可能ならtrue（bool）]
# }
func can_redo() -> bool:
	return not _redo_stack.is_empty()


# {
#   責務: [undo: 直前のスナップショットへキャンバス状態を巻き戻します]
#   処理: [
#     1: Undo履歴が空ならfalseを返します
#     2: 現在状態をRedoスタックへ積み、Undo末尾を復元します
#   ]
#   引数: []
#   戻り値: [result: 復元できたらtrue（bool）]
# }
func undo() -> bool:
	if _undo_stack.is_empty():
		return false
	_redo_stack.append(_make_snapshot())
	var prev: Dictionary = _undo_stack.pop_back()
	_restore_snapshot(prev)
	return true


# {
#   責務: [redo: Undoで戻したスナップショットを再度適用します]
#   処理: [
#     1: Redo履歴が空ならfalseを返します
#     2: 現在状態をUndoスタックへ積み、Redo末尾を復元します
#   ]
#   引数: []
#   戻り値: [result: 再適用できたらtrue（bool）]
# }
func redo() -> bool:
	if _redo_stack.is_empty():
		return false
	_undo_stack.append(_make_snapshot())
	var next_state: Dictionary = _redo_stack.pop_back()
	_restore_snapshot(next_state)
	return true


# {
#   責務: [to_image: 現在のキャンバス内容を複製したGodot Imageを返します]
#   処理: [1: _image.duplicate()を返します]
#   引数: []
#   戻り値: [result: 複製されたRGBA8 Image（Image）]
# }
func to_image() -> Image:
	return _image.duplicate()


# {
#   責務: [load_from_image: 既存のGodot ImageをRGBA8へ変換してキャンバスへ読み込みます]
#   処理: [
#     1: nullや幅・高さ0以下の画像を拒否します
#     2: 必要ならUndoスナップショットを保存し、RGBA8形式へ変換して取り込みます
#   ]
#   引数: [
#     source_image: 取り込み元のImage（Image）
#     record_undo: 変更前にUndoスナップショットを積むか（bool）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func load_from_image(source_image: Image, record_undo: bool = true) -> Dictionary:
	if source_image == null or source_image.get_width() < 1 or source_image.get_height() < 1:
		return {"ok": false, "error": "無効な画像です。"}
	var converted: Image = source_image.duplicate()
	if converted.get_format() != Image.FORMAT_RGBA8:
		converted.convert(Image.FORMAT_RGBA8)
	if record_undo:
		push_undo_snapshot()
	_width = converted.get_width()
	_height = converted.get_height()
	_image = converted
	return {"ok": true, "error": ""}


# {
#   責務: [save_png: 現在のキャンバスを一時ファイル経由でアトミックにPNG保存します]
#   処理: [
#     1: 親ディレクトリを作成します
#     2: .kadoka_tmpへsave_pngし、成功したらrename_absoluteで置換します
#   ]
#   引数: [file_path: 保存先PNGファイルパス（String）]
#   戻り値: [result: ok・error・written_pathを持つ辞書（Dictionary）]
# }
func save_png(file_path: String) -> Dictionary:
	var normalized := file_path.replace("\\", "/")
	if normalized.is_empty():
		return {"ok": false, "error": "保存先パスが空です。", "written_path": ""}
	var parent_dir := normalized.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
	if mk_err != OK:
		return {"ok": false, "error": "ディレクトリを作成できません (%d): %s" % [mk_err, parent_dir], "written_path": ""}
	var tmp_path := "%s.kadoka_tmp" % normalized
	var save_err := _image.save_png(tmp_path)
	if save_err != OK:
		DirAccess.remove_absolute(tmp_path)
		return {"ok": false, "error": "PNG一時保存に失敗しました (%d): %s" % [save_err, tmp_path], "written_path": ""}
	var rename_err := DirAccess.rename_absolute(tmp_path, normalized)
	if rename_err != OK:
		DirAccess.remove_absolute(tmp_path)
		return {"ok": false, "error": "PNGファイルを置換できません (%d): %s" % [rename_err, normalized], "written_path": ""}
	return {"ok": true, "error": "", "written_path": normalized}


# {
#   責務: [load_png: PNGファイルを読み込みキャンバスへ展開します]
#   処理: [
#     1: ファイル存在確認後にImage.loadで読み込みます
#     2: load_from_imageへ委譲してRGBA8で保持します
#   ]
#   引数: [
#     file_path: 読込元PNGファイルパス（String）
#     record_undo: 変更前にUndoスナップショットを積むか（bool）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func load_png(file_path: String, record_undo: bool = true) -> Dictionary:
	var normalized := file_path.replace("\\", "/")
	if normalized.is_empty() or not FileAccess.file_exists(normalized):
		return {"ok": false, "error": "PNGファイルが見つかりません: %s" % normalized}
	var img := Image.new()
	var err := img.load(normalized)
	if err != OK:
		return {"ok": false, "error": "PNG読込に失敗しました (%d): %s" % [err, normalized]}
	return load_from_image(img, record_undo)


# {
#   責務: [_make_snapshot: 現在のサイズと画素バイト列のスナップショット辞書を作成します]
#   処理: [1: width・height・data(PackedByteArray)を返します]
#   引数: []
#   戻り値: [result: スナップショット辞書（Dictionary）]
# }
func _make_snapshot() -> Dictionary:
	return {
		"width": _width,
		"height": _height,
		"data": _image.get_data(),
	}


# {
#   責務: [_restore_snapshot: スナップショット辞書からキャンバスサイズと画素データを復元します]
#   処理: [1: width・height・dataからRGBA8 Imageを再構築して差し替えます]
#   引数: [snapshot: 復元対象のスナップショット辞書（Dictionary）]
#   戻り値: [result: なし]
# }
func _restore_snapshot(snapshot: Dictionary) -> void:
	_width = int(snapshot.get("width", 16))
	_height = int(snapshot.get("height", 16))
	var raw: PackedByteArray = snapshot.get("data", PackedByteArray())
	_image = Image.create_from_data(_width, _height, false, Image.FORMAT_RGBA8, raw)


# {
#   責務: [_colors_equal: 2つのColorをRGBA8量子化単位で等値比較します]
#   処理: [1: 各チャネルをround(c*255)した整数値で一致判定します]
#   引数: [
#     a: 比較色A（Color）
#     b: 比較色B（Color）
#   ]
#   戻り値: [result: 同一RGBA8色ならtrue（bool）]
# }
static func _colors_equal(a: Color, b: Color) -> bool:
	return a.r8 == b.r8 and a.g8 == b.g8 and a.b8 == b.b8 and a.a8 == b.a8
