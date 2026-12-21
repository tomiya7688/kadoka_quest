# {
#   責務: [run_inn_heal_contract_probe: SaveContract.heal_updatesが保存済みの全員を消す更新を作り、未保存・不正な項目に触れないことを確認します]
#   フィールド: []
# }
extends SceneTree

const SaveContract := preload("res://engine/field_save_contract.gd")


# {
#   責務: [_initialize: 純粋関数の結果をbase64のJSONで出力し、終了コード0で終了します]
#   処理: [
#     1: 保存値が二体分ある状態、空の状態、不正な項目だけの状態でheal_updatesを呼びます
#     2: 一体だけ保存値が残る状態へapply_resourcesで反映した結果も記録します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var state := {"party_resources": {"a": {"hp": 1, "mp": 0}, "b": {"hp": 5, "mp": 1}}}
	var result := {
		"all": SaveContract.heal_updates(state),
		"empty": SaveContract.heal_updates({}),
		"invalid_only": SaveContract.heal_updates({"party_resources": {"x": {"hp": -1, "mp": 0}, "y": "z"}}),
		"applied": SaveContract.apply_resources(state, {"a": null}).get("party_resources", {}),
	}
	print("KADOKA_INN_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)
