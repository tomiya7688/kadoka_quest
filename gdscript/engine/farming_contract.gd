# {
#   責務: [farming_contract: 花壇・畑の栽培システムに関する純粋ロジック契約。ファイルI/Oや描画は行いません]
#   フィールド: []
# }
extends RefCounted

const CROPS_PATH := "data/farming/crops.json"
const PLOTS_KEY := "farming_plots"
const EVENT_KIND := "farming_plot"
const DEFAULT_BED_TYPE := "field"


# {
#   責務: [parse_crops: 栽培データのJSON文書を検証・正規化し、利用可能な作物定義一覧を返します]
#   処理: [
#     1: 文書とcrops辞書を確認し、不正な行は警告を記録して読み飛ばします
#     2: 必須項目（seed_item_id・harvest_item_id・数量範囲・成長秒数・段階数・適性区画）を検証して正規化します
#   ]
#   引数: [document: 読み込んだcrops.json相当の値（Variant）]
#   戻り値: [result: ok・crops（正規化済み作物辞書）・warnings（警告一覧）（Dictionary）]
# }
static func parse_crops(document: Variant) -> Dictionary:
	var crops := {}
	var warnings: Array[String] = []
	if not document is Dictionary:
		warnings.append("crops文書が辞書ではありません。")
		return {"ok": false, "crops": crops, "warnings": warnings}
	var raw_crops: Variant = document.get("crops")
	if not raw_crops is Dictionary:
		warnings.append("crops辞書が見つかりません。")
		return {"ok": false, "crops": crops, "warnings": warnings}
	for crop_id: Variant in raw_crops:
		if not crop_id is String or str(crop_id).is_empty():
			warnings.append("空または非文字列の作物IDを無視しました。")
			continue
		var entry: Variant = raw_crops[crop_id]
		var normalized := _normalize_crop(str(crop_id), entry)
		if not normalized["ok"]:
			warnings.append(str(normalized["message"]))
			continue
		crops[str(crop_id)] = normalized["crop"]
	return {"ok": true, "crops": crops, "warnings": warnings}


# {
#   責務: [_normalize_crop: 1件の作物定義を検証・正規化します]
#   処理: [1: 種ID・収穫物ID・数量範囲・成長時間・段階数・適性区画・水やり係数を検証します]
#   引数: [
#     crop_id: 作物ID（String）
#     entry: 定義候補（Variant）
#   ]
#   戻り値: [result: ok=trueとcrop、またはok=falseとmessage（Dictionary）]
# }
static func _normalize_crop(crop_id: String, entry: Variant) -> Dictionary:
	if not entry is Dictionary:
		return {"ok": false, "message": "作物定義が辞書ではありません: " + crop_id}
	var seed_id: Variant = entry.get("seed_item_id")
	var harvest_id: Variant = entry.get("harvest_item_id")
	if not seed_id is String or str(seed_id).is_empty():
		return {"ok": false, "message": "seed_item_idが不正です: " + crop_id}
	if not harvest_id is String or str(harvest_id).is_empty():
		return {"ok": false, "message": "harvest_item_idが不正です: " + crop_id}
	var qty_min: Variant = entry.get("harvest_qty_min", 1)
	var qty_max: Variant = entry.get("harvest_qty_max", qty_min)
	if not _positive_integer(qty_min) or not _positive_integer(qty_max) or int(qty_max) < int(qty_min):
		return {"ok": false, "message": "収穫数範囲が不正です: " + crop_id}
	var growth_seconds: Variant = entry.get("growth_seconds")
	if not _positive_number(growth_seconds):
		return {"ok": false, "message": "growth_secondsが不正です: " + crop_id}
	var stages: Variant = entry.get("stages", 1)
	if not _positive_integer(stages):
		return {"ok": false, "message": "stagesが不正です: " + crop_id}
	var raw_beds: Variant = entry.get("bed_types", [DEFAULT_BED_TYPE])
	var bed_types: Array[String] = []
	if raw_beds is Array:
		for bed: Variant in raw_beds:
			if bed is String and not str(bed).is_empty():
				bed_types.append(str(bed))
	if bed_types.is_empty():
		return {"ok": false, "message": "bed_typesが不正です: " + crop_id}
	var speed_bonus: Variant = entry.get("water_speed_bonus", 1.5)
	if not _finite_number(speed_bonus) or float(speed_bonus) < 1.0:
		speed_bonus = 1.0
	var yield_bonus: Variant = entry.get("water_yield_bonus", 0)
	if not _non_negative_integer(yield_bonus):
		yield_bonus = 0
	var crop := {
		"id": crop_id,
		"name": str(entry.get("name", crop_id)),
		"seed_item_id": str(seed_id),
		"harvest_item_id": str(harvest_id),
		"harvest_qty_min": int(qty_min),
		"harvest_qty_max": int(qty_max),
		"growth_seconds": float(growth_seconds),
		"stages": int(stages),
		"bed_types": bed_types,
		"water_speed_bonus": float(speed_bonus),
		"water_yield_bonus": int(yield_bonus),
		"withers": false,
	}
	return {"ok": true, "crop": crop}


# {
#   責務: [is_farming_plot: マップイベントが栽培可能区画かどうか判定します]
#   処理: [1: kindまたはtypeがfarming_plotで、非空のplot_idを持つか確認します]
#   引数: [event: 判定対象のイベント候補（Variant）]
#   戻り値: [result: 栽培可能区画ならtrue、それ以外false（bool）]
# }
static func is_farming_plot(event: Variant) -> bool:
	if not event is Dictionary:
		return false
	var kind_match: bool = event.get("kind") == EVENT_KIND or event.get("type") == EVENT_KIND
	var plot_id: Variant = event.get("plot_id")
	return kind_match and plot_id is String and not str(plot_id).is_empty()


# {
#   責務: [plot_info: 栽培区画イベントから区画IDと区画種別を取り出します]
#   処理: [1: plot_idとbed_type（省略時はfield）を返します]
#   引数: [event: 栽培区画イベント（Dictionary）]
#   戻り値: [result: plot_idとbed_typeを持つ辞書（Dictionary）]
# }
static func plot_info(event: Dictionary) -> Dictionary:
	var bed: Variant = event.get("bed_type", DEFAULT_BED_TYPE)
	var bed_type := str(bed) if bed is String and not str(bed).is_empty() else DEFAULT_BED_TYPE
	return {
		"plot_id": str(event.get("plot_id", "")),
		"bed_type": bed_type,
	}


# {
#   責務: [normalize_plots: セーブデータのfarming_plotsから妥当な区画状態だけを取り出します]
#   処理: [1: 辞書でない場合は空辞書を返し、妥当なcrop_idとplanted_atを持つ区画だけを複製します]
#   引数: [value: state.jsonのfarming_plots候補（Variant）]
#   戻り値: [result: 正規化済みの区画状態辞書（Dictionary）]
# }
static func normalize_plots(value: Variant) -> Dictionary:
	var plots := {}
	if not value is Dictionary:
		return plots
	for plot_id: Variant in value:
		if not plot_id is String or str(plot_id).is_empty():
			continue
		var entry: Variant = value[plot_id]
		if not entry is Dictionary:
			continue
		var crop_id: Variant = entry.get("crop_id")
		var planted_at: Variant = entry.get("planted_at")
		if not crop_id is String or str(crop_id).is_empty() or not _finite_number(planted_at):
			continue
		var bed: Variant = entry.get("bed_type", DEFAULT_BED_TYPE)
		var bed_type := str(bed) if bed is String and not str(bed).is_empty() else DEFAULT_BED_TYPE
		plots[str(plot_id)] = {
			"crop_id": str(crop_id),
			"bed_type": bed_type,
			"planted_at": float(planted_at),
			"watered": entry.get("watered", false) == true,
		}
	return plots


# {
#   責務: [plots_of: セーブ状態から正規化済みの栽培区画一覧を読み出します]
#   処理: [1: stateにfarming_plotsが無ければ空辞書を返し、あればnormalize_plotsで検証します]
#   引数: [state: セーブ状態（Dictionary）]
#   戻り値: [result: 区画IDごとの状態辞書（Dictionary）]
# }
static func plots_of(state: Dictionary) -> Dictionary:
	return normalize_plots(state.get(PLOTS_KEY))


# {
#   責務: [apply_plots: セーブ状態の写しへfarming_plotsを反映し、他のキーをすべて保持します]
#   処理: [1: stateを複製し、正規化済みのfarming_plotsを設定して返します]
#   引数: [
#     base_state: 元のセーブ状態（Dictionary）
#     plots: 反映する区画状態辞書（Dictionary）
#   ]
#   戻り値: [result: farming_plotsを更新した新しいセーブ状態（Dictionary）]
# }
static func apply_plots(base_state: Dictionary, plots: Dictionary) -> Dictionary:
	var state := base_state.duplicate(true)
	state[PLOTS_KEY] = normalize_plots(plots)
	return state


# {
#   責務: [growth_stage: 経過時間と水やり状態から現在の成長段階と完熟状態を算出します。枯死は発生しません]
#   処理: [
#     1: 現在時刻と植付け時刻の差（0未満は0に丸め）へ水やり速度倍率を掛けます
#     2: 進捗率・現在段階・完熟フラグ・残り秒数を算出します
#   ]
#   引数: [
#     plot: 区画状態（Dictionary）
#     crop: 正規化済み作物定義（Dictionary）
#     now_unix: 現在時刻（Unix秒、float）
#   ]
#   戻り値: [result: stage・stages・progress・ready・watered・withered・elapsed_seconds・effective_elapsed・remaining_seconds（Dictionary）]
# }
static func growth_stage(plot: Dictionary, crop: Dictionary, now_unix: float) -> Dictionary:
	var planted_at := float(plot.get("planted_at", now_unix))
	var elapsed := maxf(0.0, now_unix - planted_at)
	var watered: bool = plot.get("watered", false) == true
	var speed_bonus: float = float(crop.get("water_speed_bonus", 1.0)) if watered else 1.0
	var effective := elapsed * speed_bonus
	var duration := maxf(0.0001, float(crop.get("growth_seconds", 1.0)))
	var stages := maxi(1, int(crop.get("stages", 1)))
	var progress := clampf(effective / duration, 0.0, 1.0)
	var ready := effective >= duration
	# 完熟後はどれだけ時間が経過しても収穫待ちを維持し、枯死しません。
	var stage := stages if ready else mini(stages - 1, int(floor(progress * float(stages))))
	var remaining := 0.0 if ready else maxf(0.0, (duration - effective) / maxf(1.0, speed_bonus))
	return {
		"stage": stage,
		"stages": stages,
		"progress": progress,
		"ready": ready,
		"watered": watered,
		"withered": false,
		"elapsed_seconds": elapsed,
		"effective_elapsed": effective,
		"remaining_seconds": remaining,
	}


# {
#   責務: [can_plant: 指定区画へ作物を植えられるか、区画・空き状況・適性・種の所持数を検査します]
#   処理: [1: 区画判定・空区画・適性・所持種数の順に検証し、不可なら理由付きで拒否します]
#   引数: [
#     event: マップイベント候補（Variant）
#     crop: 正規化済み作物定義（Dictionary）
#     inventory: 現在の所持品辞書（Dictionary）
#     plots: 現在の区画状態辞書（Dictionary）
#   ]
#   戻り値: [result: ok=true、またはok=false・error・message（Dictionary）]
# }
static func can_plant(event: Variant, crop: Dictionary, inventory: Dictionary, plots: Dictionary) -> Dictionary:
	if not is_farming_plot(event):
		return {"ok": false, "error": "not_farming_plot", "message": "栽培できる区画ではありません。"}
	if crop.is_empty():
		return {"ok": false, "error": "unknown_crop", "message": "未知の作物です。"}
	var info := plot_info(event)
	var plot_id: String = info["plot_id"]
	if plots.has(plot_id):
		return {"ok": false, "error": "plot_occupied", "message": "この区画にはすでに作物が植えられています。"}
	var bed_types: Array = crop.get("bed_types", [])
	if info["bed_type"] not in bed_types:
		return {"ok": false, "error": "incompatible_bed", "message": "この区画には合わない作物です。"}
	var seed_id := str(crop.get("seed_item_id", ""))
	if int(inventory.get(seed_id, 0)) < 1:
		return {"ok": false, "error": "missing_seed", "message": "植えるための種がありません。"}
	return {"ok": true}


# {
#   責務: [plant: 所持種を1個消費して栽培区画へ作物を植えた新しい状態を返します]
#   処理: [
#     1: crops辞書から作物定義を取得し、can_plantで事前検証します
#     2: 入力を変更せず、種を減らしたinventoryと区画状態を追加したplotsの写しを返します
#   ]
#   引数: [
#     event: マップイベント候補（Variant）
#     crop_id: 植える作物ID（String）
#     crops: 正規化済み作物定義辞書（Dictionary）
#     inventory: 現在の所持品辞書（Dictionary）
#     plots: 現在の区画状態辞書（Dictionary）
#     now_unix: 植付け時刻（Unix秒、float）
#   ]
#   戻り値: [result: 成功時はok・inventory・plots・plot・seed_consumed、失敗時はok=false・error・message（Dictionary）]
# }
static func plant(
	event: Variant,
	crop_id: String,
	crops: Dictionary,
	inventory: Dictionary,
	plots: Dictionary,
	now_unix: float,
) -> Dictionary:
	var crop: Dictionary = crops.get(crop_id, {})
	var check := can_plant(event, crop, inventory, plots)
	if not check["ok"]:
		return check
	var info := plot_info(event)
	var plot_id: String = info["plot_id"]
	var seed_id := str(crop["seed_item_id"])
	var next_inventory := inventory.duplicate(true)
	var remaining := int(next_inventory.get(seed_id, 0)) - 1
	if remaining <= 0:
		next_inventory.erase(seed_id)
	else:
		next_inventory[seed_id] = remaining
	var next_plots := plots.duplicate(true)
	var plot := {
		"crop_id": crop_id,
		"bed_type": info["bed_type"],
		"planted_at": now_unix,
		"watered": false,
	}
	next_plots[plot_id] = plot
	return {
		"ok": true,
		"inventory": next_inventory,
		"plots": next_plots,
		"plot": plot,
		"seed_consumed": seed_id,
	}


# {
#   責務: [water: 栽培中の区画に水やり済みフラグを付けた新しい区画状態を返します]
#   処理: [1: 区画判定・植付け有無・未水やり状態を確認し、wateredをtrueにした写しを返します]
#   引数: [
#     event: マップイベント候補（Variant）
#     plots: 現在の区画状態辞書（Dictionary）
#   ]
#   戻り値: [result: 成功時はok・plots・plot、失敗時はok=false・error・message（Dictionary）]
# }
static func water(event: Variant, plots: Dictionary) -> Dictionary:
	if not is_farming_plot(event):
		return {"ok": false, "error": "not_farming_plot", "message": "栽培できる区画ではありません。"}
	var info := plot_info(event)
	var plot_id: String = info["plot_id"]
	if not plots.has(plot_id):
		return {"ok": false, "error": "plot_empty", "message": "まだ何も植えられていません。"}
	var next_plots := plots.duplicate(true)
	var plot: Dictionary = next_plots[plot_id]
	if plot.get("watered", false) == true:
		return {"ok": false, "error": "already_watered", "message": "すでに水をやってあります。"}
	plot["watered"] = true
	next_plots[plot_id] = plot
	return {"ok": true, "plots": next_plots, "plot": plot}


# {
#   責務: [harvest: 完熟した作物を収穫し、所持品へ付与して区画を再植付け可能状態へ戻します]
#   処理: [
#     1: 区画判定・植付け有無・作物定義・完熟状態を検証します
#     2: 乱数値rollと水やりボーナスから収穫数を決定し、inventoryとplotsの写しを返します
#   ]
#   引数: [
#     event: マップイベント候補（Variant）
#     crops: 正規化済み作物定義辞書（Dictionary）
#     inventory: 現在の所持品辞書（Dictionary）
#     plots: 現在の区画状態辞書（Dictionary）
#     now_unix: 現在時刻（Unix秒、float）
#     roll: 収穫数抽選用の乱数（0.0以上1.0未満、float）
#   ]
#   戻り値: [result: 成功時はok・inventory・plots・item_id・quantity・growth、失敗時はok=false・error・message（Dictionary）]
# }
static func harvest(
	event: Variant,
	crops: Dictionary,
	inventory: Dictionary,
	plots: Dictionary,
	now_unix: float,
	roll: float = 0.0,
) -> Dictionary:
	if not is_farming_plot(event):
		return {"ok": false, "error": "not_farming_plot", "message": "栽培できる区画ではありません。"}
	var info := plot_info(event)
	var plot_id: String = info["plot_id"]
	if not plots.has(plot_id):
		return {"ok": false, "error": "plot_empty", "message": "まだ何も植えられていません。"}
	var plot: Dictionary = plots[plot_id]
	var crop: Dictionary = crops.get(str(plot.get("crop_id", "")), {})
	if crop.is_empty():
		return {"ok": false, "error": "unknown_crop", "message": "未知の作物です。"}
	var growth := growth_stage(plot, crop, now_unix)
	if not growth["ready"]:
		return {"ok": false, "error": "not_ready", "message": "まだ収穫できません。", "growth": growth}
	var qty_min := int(crop["harvest_qty_min"])
	var qty_max := int(crop["harvest_qty_max"])
	var span := qty_max - qty_min + 1
	var clamped_roll := clampf(roll, 0.0, 0.99999999)
	var quantity := qty_min + mini(span - 1, int(floor(clamped_roll * float(span))))
	# 水やり済みなら収量ボーナスを加算します。
	if growth["watered"]:
		quantity += int(crop.get("water_yield_bonus", 0))
	var item_id := str(crop["harvest_item_id"])
	var next_inventory := inventory.duplicate(true)
	next_inventory[item_id] = int(next_inventory.get(item_id, 0)) + quantity
	var next_plots := plots.duplicate(true)
	next_plots.erase(plot_id)
	return {
		"ok": true,
		"inventory": next_inventory,
		"plots": next_plots,
		"item_id": item_id,
		"quantity": quantity,
		"growth": growth,
	}


# {
#   責務: [_finite_number: 値が有限な数値か判定します]
#   処理: [1: intまたはfloatでis_finiteが真か確認します]
#   引数: [value: 判定対象（Variant）]
#   戻り値: [result: 有限数値ならtrue（bool）]
# }
static func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


# {
#   責務: [_positive_number: 値が0より大きい有限な数値か判定します]
#   処理: [1: 有限数値かつ0より大きいか確認します]
#   引数: [value: 判定対象（Variant）]
#   戻り値: [result: 正の有限数値ならtrue（bool）]
# }
static func _positive_number(value: Variant) -> bool:
	return _finite_number(value) and float(value) > 0.0


# {
#   責務: [_positive_integer: 値が正の整数か判定します]
#   処理: [1: 有限数値で小数部がなく0より大きいか確認します]
#   引数: [value: 判定対象（Variant）]
#   戻り値: [result: 正の整数ならtrue（bool）]
# }
static func _positive_integer(value: Variant) -> bool:
	return _finite_number(value) and float(value) > 0.0 and float(value) == floorf(float(value))


# {
#   責務: [_non_negative_integer: 値が0以上の整数か判定します]
#   処理: [1: 有限数値で小数部がなく0以上か確認します]
#   引数: [value: 判定対象（Variant）]
#   戻り値: [result: 0以上の整数ならtrue（bool）]
# }
static func _non_negative_integer(value: Variant) -> bool:
	return _finite_number(value) and float(value) >= 0.0 and float(value) == floorf(float(value))
