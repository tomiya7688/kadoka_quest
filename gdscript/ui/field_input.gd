# {
#   責務: [field_input: 物理方向キーを探索の単発移動と長押し反復へ変換し、モーダル操作中の長押しを探索へ持ち越しません。移動に使うキーは利用者の割当と矢印で決めます]
#   フィールド: [
#     held: 探索で直前に受け取った移動方向
#     elapsed: 同じ方向を保持してからの反復待ち時間（秒）
#     awaiting_release: モーダル終了時の方向キーがすべて離されるまで移動を抑止する状態
#     direction_keys: 方向ごとに判定する物理キーの一覧。矢印と、割り当てた移動キーを持ちます（Dictionary）
#   ]
# }
extends RefCounted
## Keyboard adaptation and repeat timing, never gameplay rules.

const KeyBindings = preload("res://engine/key_bindings.gd")
const REPEAT_SECONDS := 0.14
# 同時に押された時の優先順位です。斜め移動を作らないため、左・右・上・下の順を変えません。
const DIRECTION_ORDER := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
# ゲームパッドの十字キーとスティックは、キーの割当に関係なく同じ方向として扱います。
const DIRECTION_UI_ACTIONS := {
	Vector2i.LEFT: "ui_left",
	Vector2i.RIGHT: "ui_right",
	Vector2i.UP: "ui_up",
	Vector2i.DOWN: "ui_down",
}
var held := Vector2i.ZERO
var elapsed := 0.0
var awaiting_release := false
var direction_keys: Dictionary = {}


# {
#   責務: [_init: 生成直後の移動キーを、はじめの割当（WASDと矢印）にします。割当を読む前に探索が呼ばれても動くようにするためです]
#   処理: [
#     1: はじめの割当で移動キーを設定します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _init() -> void:
	set_bindings(KeyBindings.defaults())


# {
#   責務: [set_bindings: 利用者の割当から、方向ごとに判定する物理キーを作って覚えます。割当が変わった時だけ呼び、毎フレームの処理では作り直しません]
#   処理: [
#     1: 移動の4操作のキーを、矢印と合わせて方向ごとに覚えます
#   ]
#   引数: [bindings: 操作IDからキー名への割当（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func set_bindings(bindings: Dictionary) -> void:
	direction_keys = {
		Vector2i.LEFT: [KEY_LEFT, KeyBindings.keycode_of(bindings, "move_left")],
		Vector2i.RIGHT: [KEY_RIGHT, KeyBindings.keycode_of(bindings, "move_right")],
		Vector2i.UP: [KEY_UP, KeyBindings.keycode_of(bindings, "move_up")],
		Vector2i.DOWN: [KEY_DOWN, KeyBindings.keycode_of(bindings, "move_down")],
	}


# {
#   責務: [reset: 探索の移動方向と反復待ち時間を消去し、方向キーの解除待ちは保持します。]
#   処理: [1: 次回の新規方向入力を単発移動として扱えるよう反復状態を初期化します。]
#   引数: []
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func reset() -> void:
	# 画面操作から何度リセットされても、モーダル終了時の解除待ちは破棄しません。
	held = Vector2i.ZERO
	elapsed = 0.0


# {
#   責務: [suppress_held_movement: モーダル終了時に押されている方向キーを、全方向キーの解除まで探索へ渡しません。]
#   処理: [
#     1: 探索の反復状態を消去します。
#     2: 方向キーが押下中の場合だけ解除待ちを開始します。
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func suppress_held_movement() -> void:
	# ボタン移動に使った長押しを、新しい探索移動と誤認しないための境界です。
	reset()
	awaiting_release = _pressed_direction() != Vector2i.ZERO


# {
#   責務: [observe_key_release: 全方向キーを離した入力イベントで解除待ちを終え、同一フレーム内の押し直しを受け付けます。]
#   処理: [1: キー解放時に方向キーが一つも押されていない場合だけ、モーダル終了時の移動抑止を解除します。]
#   引数: [event: Godotが物理キー状態へ反映済みのキーボードイベント]
#   戻り値: [result: なし]
# }
func observe_key_release(event: InputEventKey) -> void:
	# フレーム更新だけの観測では、短時間の解放・再押下を取りこぼすため入力順に記録します。
	if awaiting_release and not event.pressed and _pressed_direction() == Vector2i.ZERO:
		awaiting_release = false


# {
#   責務: [movement_step: 解除待ちでない方向入力を、初回または反復間隔ごとに一歩分の方向へ変換します。]
#   処理: [
#     1: モーダル終了時の長押しが残っている間は移動を返しません。
#     2: 新しい方向は即時に返し、同じ方向は反復間隔に達したときだけ返します。
#   ]
#   引数: [delta: 前回の探索更新からの経過秒数]
#   戻り値: [result: 今回移動する方向。移動しない場合はVector2i.ZERO]
# }
func movement_step(delta: float) -> Vector2i:
	var requested := _pressed_direction()
	# すべての方向キーを離してから、次の押下を探索入力として受け付けます。
	if awaiting_release:
		awaiting_release = requested != Vector2i.ZERO
		return Vector2i.ZERO
	# 押し始めと方向転換は反復待ち時間に依存させません。
	if requested != held:
		held = requested
		elapsed = 0.0
		return requested
	if held == Vector2i.ZERO:
		return Vector2i.ZERO
	# フレーム時間の余りを維持し、長押し時の反復間隔を一定にします。
	elapsed += delta
	if elapsed >= REPEAT_SECONDS:
		elapsed = fmod(elapsed, REPEAT_SECONDS)
		return held
	return Vector2i.ZERO


# {
#   責務: [_pressed_direction: 割り当てた移動キー・矢印・十字キーとスティックの押下から、優先順位が左・右・上・下の一方向を返します。]
#   処理: [
#     1: 左・右・上・下の順に、その方向の物理キーか対応するui_*の操作が押されているかを調べます。
#     2: 最初に該当した一方向だけを返します。複数方向を押している場合も、一方向だけを選びます。
#   ]
#   引数: []
#   戻り値: [result: 押下中の方向。方向キーが押されていない場合はVector2i.ZERO]
# }
func _pressed_direction() -> Vector2i:
	# 斜め移動を生成せず、フィールドの一歩単位の操作へ合わせます。
	for direction in DIRECTION_ORDER:
		for keycode in direction_keys.get(direction, []):
			if keycode != KEY_NONE and Input.is_physical_key_pressed(keycode):
				return direction
		if Input.is_action_pressed(DIRECTION_UI_ACTIONS[direction]):
			return direction
	return Vector2i.ZERO
