# {
#   責務: [fixed_mob_despawn: 会話を終えた固定モブをマップから取り除き、入り直しても消えたままにする記録を保存します。画面には触りません]
#   フィールド: []
# }
# 設計書: docs/GDScript固定モブ会話契約.md（会話後の消滅）
extends RefCounted


# {
#   責務: [apply: 指定した個体IDの固定モブを1体だけ取り除き、必要なら消滅をセーブへ保存します]
#   処理: [
#     1: このマップの固定モブから同じ個体IDの1体を探し、無ければ何も変えずに失敗を返します
#     2: セッションの固定モブ管理から取り除き、入り直しても消えたままの個体は記録します
#     3: 記録した個体だけ、保存先があれば消滅を保存します。保存に失敗しても取り除きは戻しません
#   ]
#   引数: [
#     session: 探索中のセッション（RefCounted）
#     persistence: セーブを書くfield_persistence。無い時はnull（RefCounted）
#     npc_id: 取り除く固定モブの個体ID（String）
#   ]
#   戻り値: [result: 成功時はok・npc_id・key・persistent・saved・message、失敗時はok・message（Dictionary）]
# }
static func apply(session: RefCounted, persistence: RefCounted, npc_id: String) -> Dictionary:
	var npc: Dictionary = _find(session, npc_id)
	if npc.is_empty():
		return {"ok": false, "message": "消す固定モブがこのマップにいません: " + npc_id}
	var removed: Dictionary = session.despawn_fixed_mob(npc)
	if not removed["ok"]:
		return {"ok": false, "message": str(removed.get("message", "固定モブを取り除けません"))}
	if not removed["persistent"]:
		return {"ok": true, "npc_id": npc_id, "key": str(removed["key"]), "persistent": false, "saved": true, "message": ""}
	if persistence == null:
		return {
			"ok": true,
			"npc_id": npc_id,
			"key": str(removed["key"]),
			"persistent": true,
			"saved": false,
			"message": "セーブがまだありません"
		}
	var written: Dictionary = persistence.save_despawned(str(removed["key"]))
	return {
		"ok": true,
		"npc_id": npc_id,
		"key": str(removed["key"]),
		"persistent": true,
		"saved": written["ok"],
		"message": "" if written["ok"] else str(written.get("message", "")),
	}


# {
#   責務: [_find: このマップの固定モブから、指定した個体IDに一致する1体を返します]
#   処理: [1: 固定モブの一覧を順に見て、最初に一致した個体を返します]
#   引数: [
#     session: 探索中のセッション（RefCounted）
#     npc_id: 固定モブの個体ID（String）
#   ]
#   戻り値: [result: 見つかった固定モブの辞書。無ければ空（Dictionary）]
# }
static func _find(session: RefCounted, npc_id: String) -> Dictionary:
	for npc: Dictionary in session.fixed_mobs.npcs:
		if str(npc.get("id", "")) == npc_id:
			return npc
	return {}
