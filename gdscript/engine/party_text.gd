# {
#   責務: [party_text: message イベントの party_texts から、編成にいる種族に合う文を選びます。仲間で変わる文の選択だけを担当します]
#   フィールド: []
# }
# 設計書: docs/忘れもの原っぱ設計.md
extends RefCounted


# {
#   責務: [select: message イベントの本文を、編成の種族に合う party_texts の文へ差し替えて返します。合う項目が無ければ text を返します]
#   処理: [
#     1: eventのtextを既定の文として取ります。無い時や文字列でない時は空文字にします
#     2: party_textsが配列でなければ既定の文を返します
#     3: 項目を先頭から順に見て、辞書で species_id と text がどちらも空でない文字列の項目だけを候補にします。形の違う項目は飛ばし、会話は止めません
#     4: 候補のspecies_idが編成のspecies_idsに含まれる最初の項目のtextを返します。一つも合わなければ既定の文を返します
#   ]
#   引数: [
#     event: message イベントの辞書（Dictionary）
#     species_ids: 編成にいる種族IDの配列（Array）。空でもよい
#   ]
#   戻り値: [result: 表示する文（String）]
# }
static func select(event: Dictionary, species_ids: Array) -> String:
	var raw_text: Variant = event.get("text", "")
	var fallback: String = raw_text if raw_text is String else ""
	var entries: Variant = event.get("party_texts")
	if not entries is Array:
		return fallback
	for entry: Variant in entries:
		# 形の違う項目は飛ばして、次の項目を見ます。
		if not entry is Dictionary:
			continue
		var species_id: Variant = entry.get("species_id")
		var text: Variant = entry.get("text")
		if not species_id is String or species_id.is_empty() or not text is String or text.is_empty():
			continue
		if species_ids.has(species_id):
			return text
	return fallback
