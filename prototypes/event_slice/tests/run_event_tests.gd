# イベント進行のテスト：主人公の関わり方を変えても、出来事が必ず最後まで終わるか確かめる
# 実行: Godot --headless --path <このフォルダ> --script res://tests/run_event_tests.gd
extends SceneTree

const MAX_HOURS := 24 * 40  # 40日たっても終わらなければ失敗とみなす

var _fail_count: int = 0


func _init() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/event_kando.json"))

	# 1. 主人公が一度も関わらない（NPC だけで進む）
	var never := _run(data, 1, "never")
	_report("主人公が関わらない", never)
	_expect(never["finished"], "主人公が関わらなくても終わる")

	# 2. 主人公が最初から全部手伝う
	var full := _run(data, 1, "full")
	_report("主人公が全部手伝う", full)
	_expect(full["finished"], "全部手伝っても終わる")
	_expect(full["hours"] < never["hours"], "手伝ったほうが早く終わる")
	_expect(full["grade"] == "上", "全部手伝うと格は「上」")

	# 3. 途中で旅に出て、6日目に戻ってくる
	var back := _run(data, 1, "return_day6")
	_report("6日目に戻って手伝う", back)
	_expect(back["finished"], "途中で戻っても終わる")

	# 4. 巫女がずっと怪我をしている（社人が代役）
	var no_miko := _run(data, 1, "never", ["miko"])
	_report("巫女がずっと不在（主人公も不在）", no_miko)
	_expect(no_miko["finished"], "巫女がいなくても代役で終わる")

	# 5. 主な NPC が全員いない（門前の衆だけ）
	var nobody := _run(data, 1, "never", ["miko", "shato", "yamadachi", "kusushi", "kajiya", "banjo"])
	_report("主な NPC が全員不在（主人公も不在）", nobody)
	_expect(nobody["finished"], "門前の衆だけでも最後は終わる")

	# 6. 乱数の種を変えて200回、主人公なしで回す
	var days: Array = []
	var all_done := true
	for seed_value in range(1, 201):
		var r := _run(data, seed_value, "never")
		all_done = all_done and r["finished"]
		days.append(r["day"])
	days.sort()
	print("主人公なし×200回: 終わった日 最短%d日目 / 中央%d日目 / 最長%d日目" % [days[0], days[100], days[199]])
	_expect(all_done, "200回すべて終わる")

	print("")
	if _fail_count == 0:
		print("結果: すべて成功")
	else:
		print("結果: %d件失敗" % _fail_count)
	quit(1 if _fail_count > 0 else 0)


# 1回ぶん世界を動かす（policy は主人公の動き方）
func _run(data: Dictionary, seed_value: int, policy: String, absent: Array = []) -> Dictionary:
	var sim := WorldSim.new()
	sim.setup(data, seed_value)
	for npc_id in absent:
		sim.force_injury(npc_id)
	if policy != "full":
		sim.set_player_away(true)
	var hours := 0
	while not sim.finished and hours < MAX_HOURS:
		if policy == "return_day6" and sim.clock.day == 6 and sim.player_place == "away":
			sim.set_player_away(false)
		if policy == "full" or (policy == "return_day6" and sim.player_place != "away"):
			_help(sim)
		sim.advance_hour()
		hours += 1
	return {
		"finished": sim.finished, "hours": hours, "day": sim.clock.day, "when": sim.finish_label,
		"grade": sim.grade(), "quality": sim.quality_average(), "harm": sim.town_harm,
		"share": sim.player_share(),
	}


# 主人公の「全部手伝う」動き：今の段階の場所へ行き、手伝う構えでいる
func _help(sim: WorldSim) -> void:
	var stage: Dictionary = sim.current_stage()
	if stage.is_empty():
		return
	sim.player_helping = true
	if sim.travel_to == "" and sim.player_place != stage["place"]:
		sim.start_travel(stage["place"])


func _report(title: String, r: Dictionary) -> void:
	print("%s: 終わり=%s / 格=%s（出来の平均 %.2f）/ 門前の被害 %d夜 / 主人公の仕事 %d%%" % [
		title, r["when"] if r["finished"] else "終わらず", r["grade"], r["quality"], r["harm"], int(r["share"] * 100)])


func _expect(ok: bool, text: String) -> void:
	print(("  成功: " if ok else "  失敗: ") + text)
	if not ok:
		_fail_count += 1
