# NPC の頭脳：手の空いた NPC がどこで過ごすかを決める
# 今は決まったルールで選ぶ。将来ここを AI に差し替える
# 大事な決まり：イベントの仕事の割り当ては world_sim.gd 側が行う
# この頭脳は「仕事がない時間の過ごし方」だけを選ぶので、ここが変な判断をしてもイベントは止まらない
class_name NpcBrain
extends RefCounted


# 仕事がない NPC の居場所を選ぶ（options は選んでよい場所の一覧）
func choose_idle_place(npc: Dictionary, options: Array, _sim) -> String:
	# ルール：家にいられるなら家にいる
	if options.has(npc["home"]):
		return npc["home"]
	return options[0]
