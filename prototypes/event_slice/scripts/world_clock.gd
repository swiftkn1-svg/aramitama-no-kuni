# 世界の時計：ゲーム内の日付と時刻を数える
class_name WorldClock
extends RefCounted

var day: int = 1   # 何日目か（1日目から数える）
var hour: int = 8  # 今の時刻（0〜23時）


# 時計を1時間進める（24時になったら次の日へ）
func advance_hour() -> void:
	hour += 1
	if hour >= 24:
		hour = 0
		day += 1


# 「何日目の何時か」を通し番号（時間）にする
func total_hours() -> int:
	return (day - 1) * 24 + hour


# 時刻を画面に出す文字にする
func label() -> String:
	return "%d日目 %02d時" % [day, hour]


# 時刻が [始まり, 終わり) の時間帯に入っているか調べる
func in_window(window: Array) -> bool:
	return hour >= int(window[0]) and hour < int(window[1])
