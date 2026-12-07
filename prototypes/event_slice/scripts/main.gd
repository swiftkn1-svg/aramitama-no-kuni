# 試作の画面：地図・時計・段階の進み具合・出来事の記録を表示し、操作を受け付ける
# 世界の進め方そのものは world_sim.gd にある。この画面は「見せる」と「操作を渡す」だけ
extends Node2D

const SPEEDS := [1.0, 4.0, 16.0, 60.0]  # 1秒あたりに進むゲーム内の時間
const MAP_RECT := Rect2(20, 20, 720, 620)
const NPC_COLORS := {
	"yamadachi": Color(0.55, 0.75, 0.35), "kusushi": Color(0.4, 0.8, 0.75),
	"kajiya": Color(0.9, 0.5, 0.25), "banjo": Color(0.75, 0.6, 0.4),
	"miko": Color(0.95, 0.35, 0.4), "shato": Color(0.9, 0.9, 0.9),
	"monzen_shu": Color(0.6, 0.6, 0.65),
}

var sim: WorldSim
var dialogue := DialogueProvider.new()
var event_data: Dictionary = {}

var speed_index: int = 0        # 今の早送りの段階
var paused: bool = false        # 一時停止中か
var time_acc: float = 0.0       # 次の1時間までにたまった秒数
var dest_index: int = 0         # 行き先として選んでいる場所の番号
var talk_index: int = 0         # 話しかける相手の順番
var talk_text: String = ""      # 最後に聞いた台詞

var info_label := Label.new()
var log_label := Label.new()
var help_label := Label.new()
var result_label := Label.new()


func _ready() -> void:
	_setup_input()
	event_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/event_kando.json"))
	dialogue.load_table("res://data/dialogue.json")
	_setup_labels()
	_restart()


# 最初からやり直す
func _restart() -> void:
	sim = WorldSim.new()
	sim.setup(event_data, int(Time.get_unix_time_from_system()))
	speed_index = 0
	paused = false
	talk_text = ""
	dest_index = _place_ids().find(sim.player_place)
	queue_redraw()


# ---------- 毎フレームの処理 ----------

func _process(delta: float) -> void:
	if not paused and not sim.finished:
		time_acc += delta * SPEEDS[speed_index]
		while time_acc >= 1.0 and not sim.finished:
			time_acc -= 1.0
			sim.advance_hour()
	_update_labels()
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("slice_restart"):
		_restart()
		return
	if sim.finished:
		return
	if event.is_action_pressed("slice_prev"):
		dest_index = (dest_index - 1 + _place_ids().size()) % _place_ids().size()
	elif event.is_action_pressed("slice_next"):
		dest_index = (dest_index + 1) % _place_ids().size()
	elif event.is_action_pressed("slice_travel"):
		sim.start_travel(_place_ids()[dest_index])
	elif event.is_action_pressed("slice_help"):
		sim.player_helping = not sim.player_helping
	elif event.is_action_pressed("slice_talk"):
		_talk()
	elif event.is_action_pressed("slice_speed"):
		speed_index = (speed_index + 1) % SPEEDS.size()
	elif event.is_action_pressed("slice_pause"):
		paused = not paused
	elif event.is_action_pressed("slice_away"):
		var going_away: bool = sim.player_place != "away"
		sim.set_player_away(going_away)
		speed_index = SPEEDS.size() - 1 if going_away else 0
		dest_index = _place_ids().find("monzen")


# 同じ場所にいる NPC に順番に話しかける
func _talk() -> void:
	if sim.player_place == "away" or sim.travel_to != "":
		talk_text = "（今は話しかけられる相手がいない）"
		return
	var here: Array = []
	for npc in event_data["npcs"]:
		if sim.npc_place[npc["id"]] == sim.player_place:
			here.append(npc["id"])
	if here.is_empty():
		talk_text = "（ここには誰もいない）"
		return
	var npc_id: String = here[talk_index % here.size()]
	talk_index += 1
	talk_text = "%s「%s」" % [sim.npc_name(npc_id), dialogue.get_line(npc_id, sim)]


# ---------- 描画 ----------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(1280, 720)), Color(0.08, 0.09, 0.11))
	draw_rect(MAP_RECT, Color(0.13, 0.16, 0.15))
	var font: Font = ThemeDB.fallback_font
	# 道を描く
	for road in event_data["roads"]:
		var a := _place_pos(road["a"])
		var b := _place_pos(road["b"])
		draw_line(a, b, Color(0.45, 0.42, 0.35), 3.0)
		draw_string(font, (a + b) / 2 + Vector2(6, -4), "%d時間" % int(road["hours"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.6, 0.58, 0.5))
	# 今の段階の場所を光らせる
	var stage: Dictionary = sim.current_stage()
	if not stage.is_empty():
		var open: bool = sim.clock.in_window(stage["hours"])
		draw_circle(_place_pos(stage["place"]), 46, Color(1.0, 0.85, 0.3, 0.25 if open else 0.1))
	# 場所を描く
	var ids := _place_ids()
	for i in ids.size():
		var pos := _place_pos(ids[i])
		var selected: bool = i == dest_index
		draw_circle(pos, 26, Color(0.25, 0.3, 0.28))
		draw_arc(pos, 26, 0, TAU, 32, Color(1, 0.9, 0.5) if selected else Color(0.6, 0.6, 0.55), 3.0 if selected else 1.5)
		draw_string(font, pos + Vector2(-60, -34), sim.place_name(ids[i]), HORIZONTAL_ALIGNMENT_CENTER, 120, 15, Color(0.92, 0.9, 0.85))
	# NPC を描く（同じ場所の NPC は輪のように並べる）
	var count_at: Dictionary = {}
	for npc in event_data["npcs"]:
		var npc_id: String = npc["id"]
		var place: String = sim.npc_place[npc_id]
		var n: int = count_at.get(place, 0)
		count_at[place] = n + 1
		var angle: float = 0.4 + n * TAU / 7.0
		var p := _place_pos(place) + Vector2(cos(angle) * 58, sin(angle) * 44 + 6)
		var color: Color = NPC_COLORS.get(npc_id, Color.WHITE)
		if sim.is_injured(npc_id):
			color = color.darkened(0.6)
		draw_circle(p, 7, color)
		var mark: String = "（怪我）" if sim.is_injured(npc_id) else ("・作業中" if sim.npc_job[npc_id] != "" else "")
		draw_string(font, p + Vector2(10, 5), npc["name"] + mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)
	# 主人公を描く
	if sim.player_place != "away":
		var pp := _place_pos(sim.player_place)
		if sim.travel_to != "":
			var total: float = float(sim.travel_hours(sim.player_place, sim.travel_to))
			var t: float = 1.0 - float(sim.travel_left) / maxf(total, 1.0)
			pp = pp.lerp(_place_pos(sim.travel_to), t)
		draw_circle(pp + Vector2(0, -2), 11, Color(1, 1, 1))
		draw_circle(pp + Vector2(0, -2), 8, Color(0.2, 0.35, 0.8))
		draw_string(font, pp + Vector2(-30, 26), "主人公", HORIZONTAL_ALIGNMENT_CENTER, 60, 13, Color(0.8, 0.88, 1))
	# 段階の進み具合を棒で描く
	var y := 150.0
	for i in event_data["stages"].size():
		var st: Dictionary = event_data["stages"][i]
		var ratio: float = sim.progress[st["id"]] / float(st["need"])
		var col := Color(0.4, 0.75, 0.45) if i < sim.stage_index else (Color(0.95, 0.8, 0.3) if i == sim.stage_index else Color(0.4, 0.4, 0.4))
		draw_string(font, Vector2(770, y), "%d. %s" % [i + 1, st["name"]], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col)
		draw_rect(Rect2(770, y + 6, 480, 12), Color(0.2, 0.2, 0.22))
		draw_rect(Rect2(770, y + 6, 480 * ratio, 12), col)
		draw_string(font, Vector2(770, y + 36), "%s・%d〜%d時　%s" % [sim.place_name(st["place"]), int(st["hours"][0]), int(st["hours"][1]), st["note"]], HORIZONTAL_ALIGNMENT_LEFT, 480, 12, Color(0.65, 0.65, 0.65))
		y += 62


# ---------- 文字の表示 ----------

func _setup_labels() -> void:
	for label in [info_label, log_label, help_label, result_label]:
		label.add_theme_font_size_override("font_size", 15)
		add_child(label)
	info_label.position = Vector2(770, 20)
	info_label.size = Vector2(490, 110)
	log_label.position = Vector2(770, 400)
	log_label.size = Vector2(490, 240)
	log_label.add_theme_font_size_override("font_size", 13)
	log_label.clip_text = true
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_label.position = Vector2(20, 650)
	help_label.size = Vector2(1240, 60)
	help_label.add_theme_font_size_override("font_size", 13)
	help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_label.position = Vector2(120, 220)
	result_label.size = Vector2(520, 240)
	result_label.add_theme_font_size_override("font_size", 20)
	result_label.add_theme_color_override("font_color", Color(1, 0.92, 0.6))
	result_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	result_label.add_theme_constant_override("outline_size", 6)


func _update_labels() -> void:
	var deadline_day: int = int(event_data["deadline"]["day"])
	var days_left: int = deadline_day - sim.clock.day
	var state: String = "旅に出ている（NPC だけで進行中）" if sim.player_place == "away" else (
		"移動中 → %s（あと%d時間）" % [sim.place_name(sim.travel_to), sim.travel_left] if sim.travel_to != "" else sim.place_name(sim.player_place))
	info_label.text = "%s　　速さ ×%d%s\n新月（期限）まで あと%d日　門前の被害 %d夜\n主人公：%s\n手伝う構え：%s　　行き先：%s" % [
		sim.clock.label(), int(SPEEDS[speed_index]), "（一時停止）" if paused else "",
		maxi(days_left, 0), sim.town_harm, state,
		"する" if sim.player_helping else "しない", sim.place_name(_place_ids()[dest_index])]
	var recent: Array = sim.log_lines.slice(maxi(0, sim.log_lines.size() - 12))
	recent.reverse()
	log_label.text = ("%s\n\n" % talk_text if talk_text != "" else "") + "\n".join(recent)
	help_label.text = "←→／十字キー：行き先を選ぶ　Enter／A：向かう　Space／X：手伝う構えの切り替え　T／Y：話しかける　Tab／RB：早送り　P：一時停止\nF／View：主人公を旅に出す・戻す（NPC だけで進むのを確かめる）　R／Menu：最初から"
	if sim.finished:
		result_label.text = "里結びが成った！\n\n終わった日時：%s\n結界の格：%s（出来の平均 %.2f）\n門前の被害：%d夜\n主人公の仕事の割合：%d%%\n\nR／Menu で最初から" % [
			sim.finish_label, sim.grade(), sim.quality_average(), sim.town_harm, int(sim.player_share() * 100)]
	else:
		result_label.text = ""


# ---------- 操作の登録（キーボードとコントローラーの両方） ----------

func _setup_input() -> void:
	_add_action("slice_prev", [KEY_LEFT, KEY_A], [JOY_BUTTON_DPAD_LEFT])
	_add_action("slice_next", [KEY_RIGHT, KEY_D], [JOY_BUTTON_DPAD_RIGHT])
	_add_action("slice_travel", [KEY_ENTER], [JOY_BUTTON_A])
	_add_action("slice_help", [KEY_SPACE], [JOY_BUTTON_X])
	_add_action("slice_talk", [KEY_T], [JOY_BUTTON_Y])
	_add_action("slice_speed", [KEY_TAB], [JOY_BUTTON_RIGHT_SHOULDER])
	_add_action("slice_pause", [KEY_P], [JOY_BUTTON_LEFT_SHOULDER])
	_add_action("slice_away", [KEY_F], [JOY_BUTTON_BACK])
	_add_action("slice_restart", [KEY_R], [JOY_BUTTON_START])


func _add_action(action: String, keys: Array, buttons: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)
	for button in buttons:
		var jb := InputEventJoypadButton.new()
		jb.button_index = button
		InputMap.action_add_event(action, jb)


# ---------- 小さな道具 ----------

func _place_ids() -> Array:
	var ids: Array = []
	for place in event_data["places"]:
		ids.append(place["id"])
	return ids


func _place_pos(place_id: String) -> Vector2:
	for place in event_data["places"]:
		if place["id"] == place_id:
			return Vector2(place["pos"][0], place["pos"][1])
	return Vector2(380, 330)
