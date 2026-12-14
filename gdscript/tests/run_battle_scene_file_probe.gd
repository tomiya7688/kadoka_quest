# {
#   責務: [run_battle_scene_file_probe: 本体の戦闘シーンファイルを読み込み、戦闘Sessionを開始して画面が操作できる状態になることを確認します]
#   フィールド: []
# }
extends SceneTree

const Repository = preload("res://data/content_repository.gd")
const SessionApplication = preload("res://application/battle_session_application.gd")
const Style = preload("res://ui/pixel_theme.gd")
const BATTLE_SCENE := "res://scenes/battle.tscn"


# {
#   責務: [_initialize: 戦闘シーンを生成し、一人ずつの味方と敵で開始した結果を標準出力へ出します]
#   処理: [
#     1: scenes/battle.tscn を読み込み、ルートへ追加する
#     2: 本体と同じSessionの開始手順で、味方一人と敵一人の戦闘を開始する
#     3: 開始結果と画面の有無をまとめて出力する
#   ]
#   引数: []
#   戻り値: [result: なし（void）。失敗時は非ゼロで終了します]
# }
func _initialize() -> void:
	var scene: Control = load(BATTLE_SCENE).instantiate()
	root.add_child(scene)
	# 追加直後は_readyが実行されないため、一フレーム待って画面部品を組み立てます。
	await process_frame
	var session := SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var started: Dictionary = session.start([_record("a1", 5)], [_record("e1", 5)], order)
	var shown: Dictionary = {"ok": false, "reason": "not_started"}
	if started.get("ok", false):
		shown = scene.start(
			session, func(_state: Dictionary, _ticket: Dictionary) -> String: return "attack", func() -> float: return 0.5
		)
	# 背面のフィールドを隠すため、最初の子は黒の不透明な背景でなければなりません。
	var backdrop := scene.get_child(0) as ColorRect
	var backdrop_ok: bool = backdrop != null and backdrop.color == Style.INK and backdrop.color.a == 1.0
	var ok: bool = started.get("ok", false) and shown.get("ok", false) and scene.view != null and backdrop_ok
	print(
		(
			"KADOKA_BATTLE_SCENE_FILE="
			+ (
				"ok"
				if ok
				else (
					"fail:shown="
					+ str(shown.get("ok"))
					+ " reason="
					+ str(shown.get("reason"))
					+ " view="
					+ str(scene.view != null)
					+ " backdrop_ok="
					+ str(backdrop_ok)
				)
			)
		)
	)
	quit(0 if ok else 1)


# {
#   責務: [_record: 検査用の保存個体を作ります]
#   処理: [1: 指定のidとレベルのスライムを組み立てます]
#   引数: [
#     id: 個体id（str）
#     level: レベル（int）
#   ]
#   戻り値: [result: monsterとaiを持つ辞書（Dictionary）]
# }
func _record(id: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": "slime",
			"name": id,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null
		},
		"ai": {"schema_version": 1},
	}
