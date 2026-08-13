extends SceneTree

## 生成《灰冠档案》合集剧情：灯塔与圣像 → 深渊序曲 → 第七牢房 → 静默哨站
## 中间插入档案归档转场，把四条线索串起来；终章按证据分层给结局。

const SEGMENTS := [
	"res://data/events/judgement_chain.json",
	"res://data/events/abyss_overture.json",
	"res://data/events/cell_seven.json",
	"res://data/events/silent_outpost.json",
]

func _init() -> void:
	var all_nodes: Array = []
	for path in SEGMENTS:
		var nodes: Array = _read_nodes(path)
		if nodes.is_empty():
			push_error("读取失败：%s" % path)
			quit(1)
			return
		all_nodes.append_array(nodes)

	# 修改原有节点跳转：各段结局改为章节收尾事件
	_retarget(all_nodes, "icon_warden_battle", "next", "gc_epilogue_1")
	_retarget(all_nodes, "icon_choir_battle", "next", "gc_epilogue_1")
	_retarget(all_nodes, "ovt_fight", "next", "gc_epilogue_2")
	_retarget_choice(all_nodes, "ovt_act3", "ovt_ending", "gc_epilogue_2")
	_retarget_choice(all_nodes, "cel_choice", "cel_ending", "gc_epilogue_3")
	_retarget(all_nodes, "out_cleanup", "next", "gc_epilogue_4")

	# 灯塔段：检视仪式残留给 1 点证据（线索归档价值）
	_bump_evidence(all_nodes, "lt_epilogue", "检视仪式残留", 1)
	# 第七牢房：听卡恩说完（烙印）给 1 点证据
	_bump_evidence(all_nodes, "cel_night", "A. 听他说完", 1)

	# 移除各段原结局节点（不再可达）
	_remove_nodes(all_nodes, [
		"icon_ending", "ovt_ending", "cel_ending", "out_ending"
	])

	# 追加章节转场与终章
	all_nodes.append_array([
		_epilogue_1(),
		_bridge_1(),
		_epilogue_2(),
		_bridge_2(),
		_epilogue_3(),
		_bridge_3(),
		_epilogue_4(),
		_finale(),
	])

	var story := {
		"id": "grey_crown_archive",
		"title": "灰冠档案",
		"start_node": "n0_prologue",
		"nodes": all_nodes,
	}
	var out_path := "res://data/events/grey_crown_archive.json"
	var err := FileAccess.open(out_path, FileAccess.WRITE)
	if err == null:
		push_error("无法写入：%s" % out_path)
		quit(1)
		return
	err.store_string(JSON.stringify(story, "  "))
	err.close()
	print("OK: 已生成 %s（%d 个节点）" % [out_path, all_nodes.size()])
	quit(0)

func _read_nodes(path: String) -> Array:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return []
	var data: Dictionary = json.data
	return data.get("nodes", [])

func _retarget(nodes: Array, node_id: String, field: String, new_next: String) -> void:
	for node in nodes:
		if str(node.get("id", "")) == node_id:
			node[field] = new_next

func _retarget_choice(nodes: Array, node_id: String, old_next: String, new_next: String) -> void:
	for node in nodes:
		if str(node.get("id", "")) != node_id:
			continue
		for choice in node.get("choices", []):
			if str(choice.get("next", "")) == old_next:
				choice["next"] = new_next

func _bump_evidence(nodes: Array, node_id: String, choice_label: String, amount: int) -> void:
	for node in nodes:
		if str(node.get("id", "")) != node_id:
			continue
		for choice in node.get("choices", []):
			if str(choice.get("label", "")).begins_with(choice_label):
				var outcome: Dictionary = choice.get("outcome", {})
				outcome["evidence"] = int(outcome.get("evidence", 0)) + amount
				choice["outcome"] = outcome

func _remove_nodes(nodes: Array, ids: Array) -> void:
	for i in range(nodes.size() - 1, -1, -1):
		if ids.has(str(nodes[i].get("id", ""))):
			nodes.remove_at(i)

func _epilogue_1() -> Dictionary:
	return {
		"id": "gc_epilogue_1",
		"type": "event",
		"title": "圣像章 · 归档",
		"image": "res://assets/art/story/gc_epilogue_1.png",
		"text": "灰烬礼拜堂的事到此为止。离开前，你把从舵手室带回的徽记、从圣像夹层滑出的信笺各留一件，用布包好，像把两件不该带走的东西藏进怀里。\n\n治安官目送你离开，眼神像在清点货物。",
		"choices": [
			{
				"label": "归档，接受新任务",
				"next": "gc_bridge_1",
				"flavor": "你给牛皮纸袋写上一个代号。袋口没有署名——暂时没有。"
			}
		]
	}

func _bridge_1() -> Dictionary:
	return {
		"id": "gc_bridge_1",
		"type": "event",
		"title": "灰冠档案 · 壹",
		"image": "res://assets/art/story/gc_bridge_1.png",
		"text": "夜深后，你的私人档案柜里多了一个牛皮纸袋，封口上你写了两个字：灰冠。\n\n里面躺着两件东西——一枚纹样陌生的旧徽记，一张空白抬头的信笺。它们来自两桩看似互不相干的案子。\n\n你把它们并排放在灯下，总觉得少了点什么。",
		"choices": [
			{
				"label": "翻开下一案卷",
				"next": "ovt_briefing",
				"flavor": "歌剧院「共鸣宫」今晚首演。邀请函是两张。"
			}
		]
	}

func _epilogue_2() -> Dictionary:
	return {
		"id": "gc_epilogue_2",
		"type": "event",
		"title": "歌剧院 · 谢幕",
		"image": "res://assets/art/story/gc_epilogue_2.png",
		"text": "《深渊序曲》的夜晚结束了——无论以哪种方式。散场后的后台静得能听见自己的呼吸，你从总谱夹层里取出的那张调拨单，也进了牛皮纸袋。",
		"choices": [
			{
				"label": "归档",
				"next": "gc_bridge_2",
				"flavor": "调拨单的抬头是空白的，一角暗红火漆。"
			}
		]
	}

func _bridge_2() -> Dictionary:
	return {
		"id": "gc_bridge_2",
		"type": "event",
		"title": "灰冠档案 · 贰",
		"image": "res://assets/art/story/gc_bridge_2.png",
		"text": "袋子里现在有三件东西。你借着灯看那张调拨单——上面的火漆，和信笺上那枚，是同一种红。\n\n你没有证据，但手心开始发凉：这不是巧合。新案卷已经摆在案头，一名通敌者正在押送途中。",
		"choices": [
			{
				"label": "翻开下一案卷",
				"next": "cel_briefing",
				"flavor": "第七牢房的门开了。卡恩抬起头，比你想象中平静。"
			}
		]
	}

func _epilogue_3() -> Dictionary:
	return {
		"id": "gc_epilogue_3",
		"type": "event",
		"title": "押送 · 结案",
		"image": "res://assets/art/story/gc_epilogue_3.png",
		"text": "卡恩的事，按你的方式结束了。荒漠的风替你处理了大部分痕迹。\n\n你记得那条烙印的纹样——和火漆、信笺，是同一种语言。你不想承认自己看懂了。",
		"choices": [
			{
				"label": "归档",
				"next": "gc_bridge_3",
				"flavor": "你在档案边缘写下那串编号。写完后，又把它划掉了。"
			}
		]
	}

func _bridge_3() -> Dictionary:
	return {
		"id": "gc_bridge_3",
		"type": "event",
		"title": "灰冠档案 · 叁",
		"image": "res://assets/art/story/gc_bridge_3.png",
		"text": "袋子越来越沉。第七牢房的编号、腕上的烙印、空白的签发人……它们彼此不认识，却指向同一个方向。\n\n最后一份案卷也到了：边境哨站「曙光-7」失联。命令只写收尸、取证、写报告，没提「活口」两个字。",
		"choices": [
			{
				"label": "翻开最后一案卷",
				"next": "out_briefing",
				"flavor": "废墟里，有人正在打扫。"
			}
		]
	}

func _epilogue_4() -> Dictionary:
	return {
		"id": "gc_epilogue_4",
		"type": "event",
		"title": "哨站 · 证词",
		"image": "res://assets/art/story/gc_epilogue_4.png",
		"text": "曙光-7 的事结束了。你写完报告，署上名，故意留了一页空白。\n\n雷恩最后那句话还在你耳边。你把它锁进牛皮纸袋，和另外几件东西放在一起。",
		"choices": [
			{
				"label": "合上档案",
				"next": "gc_finale",
				"flavor": "档案柜的锁落下的声音，比枪声轻。"
			}
		]
	}

func _finale() -> Dictionary:
	return {
		"id": "gc_finale",
		"type": "ending",
		"title": "灰冠档案 · 终章",
		"variants": [
			{
				"title": "灰冠的影子",
				"image": "res://assets/art/story/gc_finale_shadow.png",
				"corruption_min": 15,
				"text": "你发现自己正在成为档案的一部分。最近一份调拨单上，你的名字开始出现在「经办人」一栏。\n\n你合上牛皮纸袋，封条上写了两个字。写完后你才意识到——那是你第一次，写出灰冠的名字。"
			},
			{
				"title": "灰冠的轮廓",
				"image": "res://assets/art/story/gc_finale_outline.png",
				"evidence_min": 12,
				"text": "你把几件东西并排放在灯下：一枚纹样陌生的徽记、一张空白抬头的信笺、一张抬头空白的调拨单、一串擦不掉的编号。\n\n火漆、烙印、签发人——它们指向同一个存在。你不知道 TA 的名字，不知道 TA 的脸。你只知道，从灯塔到哨站，每一步都有人替 TA 提前清扫。\n\n你把档案锁进保险柜。封条上，你写了两个字：灰冠。"
			},
			{
				"title": "档案残缺",
				"image": "res://assets/art/story/gc_finale_partial.png",
				"evidence_min": 6,
				"text": "袋子里只有零星几件。你知道有一个大人物，却拼不出 TA 的形状。\n\n你写了结案报告，留了一页空白——那一页，写给未来某个还会翻开档案的自己。"
			},
			{
				"title": "一页空白",
				"image": "res://assets/art/story/gc_finale_blank.png",
				"default": true,
				"text": "袋子几乎空的。你合上档案，锁好。\n\n有些事不知道，也许是圣裁局对你的「保护」。你睡觉时总觉得有人在看你整理档案——第二天，袋子的位置似乎动过。"
			}
		]
	}
