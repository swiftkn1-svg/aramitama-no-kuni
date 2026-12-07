# 世界の進行役：時計・イベント・NPC・主人公をまとめて1時間ずつ進める
# 画面（main.gd）とは切り離してあるので、テストからも同じものを動かせる
class_name WorldSim
extends RefCounted

signal logged(text: String)  # 出来事の記録が増えたときに知らせる

var data: Dictionary = {}           # イベントの設定（data/event_kando.json の中身）
var clock := WorldClock.new()       # 世界の時計
var brain := NpcBrain.new()         # NPC の頭脳
var rng := RandomNumberGenerator.new()

var stage_index: int = 0            # 今の段階の番号（0から数える）
var progress: Dictionary = {}       # 段階ごとの進み具合（0〜100）
var work_total: float = 0.0         # 全部の仕事量
var work_quality: float = 0.0       # 仕事量 × 出来の良さ（格の計算に使う）
var player_work: float = 0.0        # 主人公がした仕事量
var finished: bool = false          # イベントが終わったか
var finish_label: String = ""       # 終わった日時
var town_harm: int = 0              # 門前に黒い霧が届いた夜の数
var injured: Dictionary = {}        # 怪我をしている NPC と残りの日数
var npc_place: Dictionary = {}      # NPC の今いる場所
var npc_job: Dictionary = {}        # NPC の今の仕事（無ければ空文字）
var assignments: Array = []         # この1時間の仕事の割り当て（役・NPC・効き目）
var log_lines: Array = []           # 出来事の記録

# 主人公の状態
var player_place: String = "monzen" # 今いる場所（"away" は旅に出ていて不在）
var player_helping: bool = false    # 手伝う構えでいるか
var travel_to: String = ""          # 移動先（移動中でなければ空文字）
var travel_left: int = 0            # 到着までの残り時間

var _fought_today: bool = false     # 今日、荒魂と戦ったか
var _player_fought_today: bool = false
var _force_injured: Dictionary = {} # テスト用：ずっと怪我をしている NPC


# 設定を読み込んで、最初の状態にする
func setup(event_data: Dictionary, seed_value: int = 1) -> void:
	data = event_data
	rng.seed = seed_value
	clock.day = int(data["start"]["day"])
	clock.hour = int(data["start"]["hour"])
	player_place = data["start"]["player_place"]
	for stage in data["stages"]:
		progress[stage["id"]] = 0.0
	for npc in data["npcs"]:
		npc_place[npc["id"]] = npc["home"]
		npc_job[npc["id"]] = ""
	_log("%sの出来事が始まった。期限は%d日目の%d時（%s）。" % [data["event_name"], int(data["deadline"]["day"]), int(data["deadline"]["hour"]), data["deadline"]["label"]])


# ---------- 1時間ぶん世界を進める ----------

func advance_hour() -> void:
	if finished:
		return
	clock.advance_hour()
	_move_player()
	if clock.hour == 0:
		_on_midnight()
	_assign_npcs()
	_work_on_stage()
	_check_deadline()
	if clock.hour == 18:
		_on_evening()


# 主人公の移動を1時間進める
func _move_player() -> void:
	if travel_to == "":
		return
	travel_left -= 1
	if travel_left <= 0:
		player_place = travel_to
		travel_to = ""
		_log("主人公が%sに着いた。" % place_name(player_place))


# 真夜中の処理：荒ぶりの再燃と怪我の回復
func _on_midnight() -> void:
	var stage: Dictionary = current_stage()
	if not stage.is_empty() and stage.has("nightly_regen") and progress[stage["id"]] > 0.0:
		# 期限を過ぎたら戻りを弱める（必ず決着させるための決まり）
		var scale: float = float(data["deadline"]["after"]["nightly_regen_scale"]) if town_harm > 0 else 1.0
		var regen: float = float(stage["nightly_regen"]) * scale
		if regen > 0.0:
			progress[stage["id"]] = maxf(0.0, progress[stage["id"]] - regen)
			_log("夜のあいだに%sの荒ぶりが戻った（-%d）。" % [stage["name"], int(regen)])
	for npc_id in injured.keys():
		injured[npc_id] -= 1
		if injured[npc_id] <= 0 and not _force_injured.has(npc_id):
			injured.erase(npc_id)
			_log("%sの怪我が治った。" % npc_name(npc_id))


# 夕方の処理：戦いで怪我人が出たかを決める
func _on_evening() -> void:
	var stage: Dictionary = current_stage()
	if _fought_today and not stage.is_empty() and stage.has("injury"):
		var rule: Dictionary = stage["injury"]
		var chance: float = rule["chance_with_player"] if _player_fought_today else rule["chance_without_player"]
		if rng.randf() < chance:
			var role: String = rule["roles"][rng.randi() % rule["roles"].size()]
			var npc_id: String = role_chain(role)[0]["npc"]
			if not injured.has(npc_id):
				injured[npc_id] = int(rule["days"])
				_log("%sが戦いで怪我をした（%d日休む）。代わりの者が役を継ぐ。" % [npc_name(npc_id), int(rule["days"])])
	_fought_today = false
	_player_fought_today = false


# ---------- 代役ルール：役ごとに、手の空いている一番手を選ぶ ----------

# NPC を仕事に割り当てる。ここはイベントを必ず進めるための決まったルール
func _assign_npcs() -> void:
	for npc_id in npc_job.keys():
		npc_job[npc_id] = ""
	assignments.clear()
	var stage: Dictionary = current_stage()
	if stage.is_empty() or not _window_open(stage, player_is_working_at(stage)):
		_place_idle_npcs()
		return
	for worker in stage["workers"]:
		var pick: Dictionary = _pick_worker(worker["role"])
		if pick.is_empty():
			continue
		npc_job[pick["npc"]] = worker["role"]
		npc_place[pick["npc"]] = stage["place"]
		assignments.append({"role": worker["role"], "npc": pick["npc"], "eff": float(pick["eff"]), "rate": float(worker["rate"])})
	_place_idle_npcs()


# 役の一番手から順に見て、怪我をしておらず手の空いている者を選ぶ
func _pick_worker(role: String) -> Dictionary:
	for candidate in role_chain(role):
		var npc_id: String = candidate["npc"]
		if is_injured(npc_id):
			continue
		# 「門前の衆」は大勢いるので何役でも同時に引き受けられる
		if npc_job[npc_id] != "" and npc_id != "monzen_shu":
			continue
		return candidate
	return {}


# 仕事のない NPC の居場所を頭脳に選ばせる
func _place_idle_npcs() -> void:
	for npc in data["npcs"]:
		if npc_job[npc["id"]] != "":
			continue
		var options: Array = [npc["home"]]
		npc_place[npc["id"]] = brain.choose_idle_place(npc, options, self)


# ---------- 段階の作業を進める ----------

func _work_on_stage() -> void:
	var stage: Dictionary = current_stage()
	if stage.is_empty():
		return
	var player_here: bool = player_is_working_at(stage)
	if not _window_open(stage, player_here):
		return
	var quality_rule: Dictionary = data["quality"]
	var gained: float = 0.0
	# NPC の仕事を足す（代役は効き目と出来が下がる）
	for job in assignments:
		var amount: float = job["rate"] * job["eff"]
		var q: float = float(quality_rule["npc"])
		if job["eff"] < 1.0:
			q *= float(quality_rule["substitute_scale"])
		gained += amount
		work_total += amount
		work_quality += amount * q
	# 主人公の仕事を足す
	if player_here:
		var p_amount: float = float(stage["player_rate"])
		gained += p_amount
		work_total += p_amount
		work_quality += p_amount * float(quality_rule["player"])
		player_work += p_amount
		if stage["id"] == "subdue":
			_player_fought_today = true
	if gained > 0.0 and stage["id"] == "subdue":
		_fought_today = true
	progress[stage["id"]] = minf(float(stage["need"]), progress[stage["id"]] + gained)
	if progress[stage["id"]] >= float(stage["need"]):
		_complete_stage(stage)


# 段階が終わったら次の段階へ進む
func _complete_stage(stage: Dictionary) -> void:
	_log("【%s】が終わった。" % stage["name"])
	stage_index += 1
	if stage_index >= data["stages"].size():
		finished = true
		finish_label = clock.label()
		_log("里結びが成った！ 結界の格は「%s」。" % grade())
	else:
		_log("次は【%s】（%s）。" % [current_stage()["name"], place_name(current_stage()["place"])])


# 主人公がその段階の場所で手伝っているか調べる
func player_is_working_at(stage: Dictionary) -> bool:
	return player_helping and travel_to == "" and player_place == stage["place"]


# 作業できる時間帯か調べる（主人公がいれば時間外も打てる段階がある）
func _window_open(stage: Dictionary, player_here: bool) -> bool:
	if player_here and stage.get("player_extends_hours", false):
		return true
	return clock.in_window(stage["hours"])


# 期限を過ぎた夜は、門前に黒い霧が届く
func _check_deadline() -> void:
	if clock.hour != int(data["deadline"]["hour"]):
		return
	if clock.day >= int(data["deadline"]["day"]):
		town_harm += 1
		_log("黒い霧が門前町まで届いた……（被害 %d 夜目）" % town_harm)
		if town_harm == 1:
			_log(data["deadline"]["after"]["note"])


# ---------- 主人公の操作 ----------

# 行き先を決めて歩き出す
func start_travel(dest: String) -> void:
	if dest == player_place or player_place == "away":
		return
	travel_to = dest
	travel_left = travel_hours(player_place, dest)
	_log("主人公が%sへ向かう（%d時間）。" % [place_name(dest), travel_left])


# 主人公を旅に出す（この出来事に関わらない）／門前へ戻す
func set_player_away(away: bool) -> void:
	if away:
		player_place = "away"
		travel_to = ""
		player_helping = false
		_log("主人公は別の土地へ旅に出た。出来事は NPC だけで進む。")
	else:
		player_place = "monzen"
		_log("主人公が門前町へ戻ってきた。")


# ---------- 調べるための関数 ----------

func current_stage() -> Dictionary:
	if stage_index >= data["stages"].size():
		return {}
	return data["stages"][stage_index]


func current_stage_id() -> String:
	var stage: Dictionary = current_stage()
	return "" if stage.is_empty() else stage["id"]


func role_chain(role: String) -> Array:
	return data["roles"][role]


func is_injured(npc_id: String) -> bool:
	return injured.has(npc_id)


# テスト用：ある NPC をずっと怪我させておく
func force_injury(npc_id: String) -> void:
	_force_injured[npc_id] = true
	injured[npc_id] = 9999


# 結界の格を計算する（出来の平均 → 期限に遅れたら1段下げる）
func grade() -> String:
	var avg: float = 0.0 if work_total <= 0.0 else work_quality / work_total
	var grades: Array = data["grades"]
	var index: int = grades.size() - 1
	for i in grades.size():
		if avg >= float(grades[i]["min"]):
			index = i
			break
	if town_harm > 0:
		index = mini(grades.size() - 1, index + int(data["late_grade_drop"]))
	return grades[index]["name"]


func quality_average() -> float:
	return 0.0 if work_total <= 0.0 else work_quality / work_total


func player_share() -> float:
	return 0.0 if work_total <= 0.0 else player_work / work_total


func place_name(place_id: String) -> String:
	if place_id == "away":
		return "（旅に出ている）"
	for place in data["places"]:
		if place["id"] == place_id:
			return place["name"]
	return place_id


func npc_name(npc_id: String) -> String:
	for npc in data["npcs"]:
		if npc["id"] == npc_id:
			return npc["name"]
	return npc_id


# 2つの場所のあいだの移動時間を、道をたどって求める
func travel_hours(from_id: String, to_id: String) -> int:
	var best: Dictionary = {from_id: 0}
	var queue: Array = [from_id]
	while not queue.is_empty():
		var here: String = queue.pop_front()
		for road in data["roads"]:
			var next_id: String = ""
			if road["a"] == here:
				next_id = road["b"]
			elif road["b"] == here:
				next_id = road["a"]
			if next_id == "":
				continue
			var cost: int = best[here] + int(road["hours"])
			if not best.has(next_id) or cost < best[next_id]:
				best[next_id] = cost
				queue.append(next_id)
	return best.get(to_id, 99)


func _log(text: String) -> void:
	var line := "[%s] %s" % [clock.label(), text]
	log_lines.append(line)
	if log_lines.size() > 300:
		log_lines.pop_front()
	logged.emit(line)
