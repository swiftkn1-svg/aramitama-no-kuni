# 台詞係：NPC に話しかけたときの台詞を返す
# 今は表から選ぶ。将来ここを AI（言語モデル）に差し替える
# 差し替えるときも get_line の形（NPC と状況を受け取り、文字を返す）は変えない
class_name DialogueProvider
extends RefCounted

var _lines: Dictionary = {}


# 台詞の表を読み込む
func load_table(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	_lines = JSON.parse_string(text)


# 台詞を1つ返す（今の段階の台詞 → 無ければ普段の台詞）
func get_line(npc_id: String, sim) -> String:
	var table: Dictionary = _lines.get(npc_id, {})
	if sim.is_injured(npc_id):
		return table.get("injured", "……すまぬ、今は傷が痛む。")
	var key: String = "done" if sim.finished else sim.current_stage_id()
	var choices: Array = table.get(key, table.get("default", ["……"]))
	return choices[sim.clock.day % choices.size()]
