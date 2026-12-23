# {
#   責務: [monster_portrait: 種族の戦闘用の絵を、枠の空きに収まる整数倍（最大3倍）で中央に描く表示部品です。枠を押し広げません。]
#   フィールド: [
#     MAX_SCALE: 整数倍の上限（int）
#     texture: 描く絵（Texture2D）。nullの時は何も描きません
#   ]
# }
extends Control

const MAX_SCALE := 3
var texture: Texture2D


# {
#   責務: [_init: 描く絵を受け取り、枠を押し広げない設定にします。]
#   処理: [
#     1: 絵を保持します
#     2: 最小サイズを0にし、縦横とも枠の空きへ広げ、マウス入力を無視し、最近傍法で描くように設定します
#     3: 大きさが変わったら描き直すよう接続します
#   ]
#   引数: [
#     source: 描く絵（Texture2D）。nullなら描きません
#   ]
#   戻り値: [result: なし（void）]
# }
func _init(source: Texture2D = null) -> void:
	texture = source
	# 最小サイズを0にして、絵のために親の枠を広げないようにします。
	custom_minimum_size = Vector2.ZERO
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ドット絵を滲ませないため、拡大は最近傍法にします。
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(queue_redraw)


# {
#   責務: [scale_for: 絵の大きさが、空きの大きさに収まる最大の整数倍（1から MAX_SCALE）を返します。]
#   処理: [
#     1: 絵が空でなければ、MAX_SCALEから1へ順に、幅と高さの両方が空きに収まる倍率を探します
#     2: 最初に収まった倍率を返します。1倍にも収まらなければ0を返します
#   ]
#   引数: [
#     picture_size: 絵の大きさ（ドット）（Vector2i）
#     area: 枠の空きの大きさ（ピクセル）（Vector2）
#   ]
#   戻り値: [result: 整数倍の倍率。描けない場合は0（int）]
# }
static func scale_for(picture_size: Vector2i, area: Vector2) -> int:
	if picture_size.x <= 0 or picture_size.y <= 0:
		return 0
	# 半端な倍率はドットの大きさが不ぞろいになるため、整数倍の大きい方から試します。
	for factor in range(MAX_SCALE, 0, -1):
		if picture_size.x * factor <= area.x and picture_size.y * factor <= area.y:
			return factor
	return 0


# {
#   責務: [_draw: 空きに収まる整数倍で絵を中央へ描きます。1倍にも収まらない時や絵がない時は描きません。]
#   処理: [
#     1: 絵がなければ終わります
#     2: 空きに収まる倍率を求め、0なら描かずに終わります
#     3: 絵を中央に置き、整数の座標へ丸めて描きます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _draw() -> void:
	if texture == null:
		return
	var factor := scale_for(Vector2i(texture.get_size()), size)
	if factor == 0:
		return
	var drawn := texture.get_size() * factor
	# 座標を整数に丸めて、拡大した1ドットがにじんで欠けないようにします。
	var origin := ((size - drawn) / 2.0).floor()
	draw_texture_rect(texture, Rect2(origin, drawn), false)
