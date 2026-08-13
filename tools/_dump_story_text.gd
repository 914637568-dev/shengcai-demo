extends SceneTree

## 导出全部剧情文字为 Markdown（docs/剧情文字全稿_2026-08-13.md）。
## 主体为灰冠档案合集完整流程；附录为各独立故事未被合集收录的结局变体。

const MAIN_STORY := "res://data/events/grey_crown_archive.json"
const APPENDIX_STORIES := [
	"res://data/events/lighthouse_story.json",
	"res://data/events/twin_icon_story.json",
	"res://data/events/abyss_overture.json",
	"res://data/events/cell_seven.json",
	"res://data/events/silent_outpost.json",
]

func _init() -> void:
	var out := PackedStringArray()
	out.append("# 剧情文字全稿（2026-08-13）")
	out.append("")
	out.append("## 一、灰冠档案（主流程合集）")
	out.append("")
	_dump_story(MAIN_STORY, out)
	out.append("---")
	out.append("")
	out.append("## 二、独立故事结局变体（合集未收录，供审阅）")
	out.append("")
	for path in APPENDIX_STORIES:
		_dump_endings(path, out)

	var f := FileAccess.open("res://docs/剧情文字全稿_2026-08-13.md", FileAccess.WRITE)
	if f == null:
		push_error("无法写入文档")
		quit(1)
		return
	f.store_string("\n".join(out))
	f.close()
	print("OK: 已导出 docs/剧情文字全稿_2026-08-13.md")
	quit(0)

func _dump_story(path: String, out: PackedStringArray) -> void:
	var story := _load(path)
	if story.is_empty():
		out.append("（加载失败：%s）" % path)
		return
	out.append("### 故事：%s" % story.get("title", ""))
	out.append("")
	for node in story.get("nodes", []):
		_dump_node(node, out)

func _dump_node(node: Dictionary, out: PackedStringArray) -> void:
	var nid := str(node.get("id", ""))
	var ntype := str(node.get("type", ""))
	var ntitle := str(node.get("title", ""))
	out.append("#### %s · %s（%s）" % [nid, ntitle, _type_label(ntype)])
	out.append("")
	var text := str(node.get("text", ""))
	if not text.is_empty():
		out.append("> %s" % text.replace("\n", "\n> "))
		out.append("")
	match ntype:
		"event":
			for choice in node.get("choices", []):
				out.append("- **%s**" % str(choice.get("label", "")))
				out.append("  - 前往：%s" % str(choice.get("next", "")))
				var oc := _outcome_text(choice.get("outcome", {}))
				if not oc.is_empty():
					out.append("  - 后果：%s" % oc)
				var flavor := str(choice.get("flavor", ""))
				if not flavor.is_empty():
					out.append("  - 反馈：%s" % flavor)
			out.append("")
		"battle":
			var enemies := PackedStringArray()
			for entry in node.get("enemies", []):
				enemies.append("%s×%d" % [entry.get("id", ""), int(entry.get("count", 1))])
			out.append("- 敌人：%s" % "、".join(enemies))
			out.append("- 战斗胜利后：%s" % str(node.get("next", "")))
			out.append("")
		"ending":
			for variant in node.get("variants", []):
				var cond := _variant_condition(variant)
				out.append("- **%s**%s" % [str(variant.get("title", "")), cond])
				out.append("")
				out.append("  %s" % str(variant.get("text", "")).replace("\n", "\n  "))
				out.append("")

func _dump_endings(path: String, out: PackedStringArray) -> void:
	var story := _load(path)
	if story.is_empty():
		return
	out.append("### 《%s》（独立版）" % story.get("title", ""))
	out.append("")
	for node in story.get("nodes", []):
		if str(node.get("type", "")) != "ending":
			continue
		for variant in node.get("variants", []):
			var cond := _variant_condition(variant)
			out.append("- **%s**%s" % [str(variant.get("title", "")), cond])
			out.append("")
			out.append("  %s" % str(variant.get("text", "")).replace("\n", "\n  "))
			out.append("")

func _load(path: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	var data: Variant = json.data
	return data if data is Dictionary else {}

func _type_label(t: String) -> String:
	match t:
		"event":
			return "事件"
		"battle":
			return "战斗"
		"ending":
			return "结局"
	return t

func _outcome_text(o: Dictionary) -> String:
	if o.is_empty():
		return ""
	var parts := PackedStringArray()
	if o.has("corruption_delta"):
		parts.append("腐化 %+d" % int(o["corruption_delta"]))
	if o.has("evidence"):
		parts.append("证据 %+d" % int(o["evidence"]))
	if o.has("intel"):
		parts.append("情报 %+d" % int(o["intel"]))
	if o.has("influence"):
		parts.append("影响力 %+d" % int(o["influence"]))
	if o.has("faith"):
		parts.append("信仰 %+d" % int(o["faith"]))
	if o.has("opening_block"):
		parts.append("下战开场格挡 +%d" % int(o["opening_block"]))
	if o.get("reveal_intent", false):
		parts.append("获得敌方意图情报")
	if o.get("boss_buff", false):
		parts.append("Boss 强化")
	if o.has("add_curse"):
		parts.append("获得诅咒卡")
	if o.has("add_card"):
		parts.append("获得特殊卡")
	for flag in o.get("flags", []):
		parts.append("标记「%s」" % str(flag))
	return "、".join(parts)

func _variant_condition(v: Dictionary) -> String:
	var conds := PackedStringArray()
	if v.has("evidence_min"):
		conds.append("证据 ≥%d" % int(v["evidence_min"]))
	if v.has("evidence_max"):
		conds.append("证据 ≤%d" % int(v["evidence_max"]))
	if v.has("corruption_min"):
		conds.append("腐化 ≥%d" % int(v["corruption_min"]))
	if v.has("corruption_max"):
		conds.append("腐化 ≤%d" % int(v["corruption_max"]))
	if v.has("flag"):
		conds.append("标记「%s」" % str(v["flag"]))
	if v.has("not_flag"):
		conds.append("无标记「%s」" % str(v["not_flag"]))
	if v.get("default", false):
		conds.append("默认")
	return "（" + "，".join(conds) + "）" if not conds.is_empty() else ""
