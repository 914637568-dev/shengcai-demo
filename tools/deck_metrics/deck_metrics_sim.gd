## 卡组构筑验证工具 CLI（headless 运行）：
##   Godot_console.exe --headless --path . -s tools/deck_metrics/deck_metrics_sim.gd -- --action report
## 用法详见 tools/deck_metrics/README.md
extends SceneTree

const Core := preload("res://tools/deck_metrics/deck_metrics_core.gd")

func _initialize() -> void:
	var opts := _parse_args()
	if opts.has("help") or opts.is_empty():
		_print_help()
		quit(0)
		return
	var sim = Core.new()
	match str(opts.get("action", "report")):
		"list":
			_print_list(sim)
		"combo":
			_print_combo(sim, str(opts.get("combo", "")), opts)
		"deck":
			_print_deck(sim, opts)
		_:
			_print_report(sim, opts)
	quit(0)

func _parse_args() -> Dictionary:
	var args := OS.get_cmdline_user_args()
	var opts := {}
	var i := 0
	while i < args.size():
		var a := args[i]
		if a.begins_with("--"):
			var key := a.substr(2)
			var val := "true"
			if i + 1 < args.size() and not args[i + 1].begins_with("--"):
				val = args[i + 1]
				i += 1
			opts[key] = val
		i += 1
	return opts

func _print_help() -> void:
	print("卡组构筑验证工具（设计文档 3.4.5）")
	print("用法：Godot_console.exe --headless --path . -s tools/deck_metrics/deck_metrics_sim.gd -- [选项]")
	print("  --action report        全量报告：所有连击的基线与成型模拟（默认）")
	print("  --action combo --combo <id>   单个连击报告")
	print("  --action deck --combo <id> --deck \"id:数量,...\"   指定卡组指标")
	print("  --action list          列出卡池 / 连击 / 锚点")
	print("  --runs N              成型模拟局数（默认取 run_config.json）")
	print("  --threshold X          成型判定阈值，如 0.25")
	print("  --max-battles N       最多模拟战斗场数")
	print("  --help                本帮助")

func _print_list(sim) -> void:
	print("== 卡池：%d 张 ==" % sim.cards_by_id.size())
	var ids: Array = sim.cards_by_id.keys()
	ids.sort()
	print("  " + ", ".join(ids))
	print("")
	print("== 连击定义 ==")
	for combo_id in sim.combo_defs.keys():
		var combo: Dictionary = sim.combo_defs[combo_id]
		print("  %s（锚点 %s）：%s" % [combo_id, combo["anchor"], combo["name"]])
	print("")
	print("== 锚点 ==")
	var anchors: Dictionary = sim.config.get("anchors", {})
	for anchor_id in anchors.keys():
		var cfg: Dictionary = anchors[anchor_id]
		print("  %s：%s" % [anchor_id, cfg.get("name", anchor_id)])

func _print_baseline(sim, combo_id: String) -> void:
	var starter: Array = sim.starter_deck()
	var detail: Dictionary = sim.deck_detail_stats(starter, combo_id)
	print("  基线（起始卡组 %d 张）" % starter.size())
	print("    连击达成率：%.1f%%　可打出去：%.1f%%　卡手率：%.1f%%" % [
		detail["combo_rate"] * 100.0,
		detail["playable_rate"] * 100.0,
		detail["dead_rate"] * 100.0,
	])

func _print_formation(sim, combo_id: String, opts: Dictionary) -> void:
	var runs := int(opts.get("runs", "-1"))
	var threshold := float(opts.get("threshold", "-1.0"))
	var max_battles := int(opts.get("max-battles", "-1"))
	var r: Dictionary = sim.simulate_formation(combo_id, runs, threshold, max_battles)
	if r.is_empty():
		print("  （无数据）")
		return
	print("  成型模拟：%d 局，阈值 %.0f%%，最多 %d 场战斗" % [
		r["runs"], r["threshold"] * 100.0, r["max_battles"],
	])
	print("    成型率：%.1f%%（%d/%d）" % [
		r["formation_rate"] * 100.0, r["formed_count"], r["runs"],
	])
	print("    成型战斗序号：P10=%.0f　P50=%.0f　P90=%.0f（未成型按 %d 计）" % [
		r["formation_p10"], r["formation_p50"], r["formation_p90"], r["max_battles"] + 1,
	])
	print("    核心件集齐：P50=%.0f　P90=%.0f（第 N 场战斗获得奖励后）" % [
		r["pieces_p50"], r["pieces_p90"],
	])
	print("    方差（P90-P10）：%.0f 场" % r["variance_spread"])
	print("    成型后卡组：达成率 P50=%.1f%%　可打出去均值=%.1f%%　卡手率均值=%.1f%%" % [
		r["final_rate_p50"] * 100.0,
		r["avg_playable_rate"] * 100.0,
		r["avg_dead_rate"] * 100.0,
	])
	print("    成型后卡组规模均值：%.1f 张" % r["avg_final_deck_size"])
	print("    废卡率：%.1f%%（%d/%d 张奖励池卡：出现率 ≥20%% 但选中率 <10%%）" % [
		r["waste_ratio"] * 100.0, r["waste_cards"].size(), r["rewardable_pool_size"],
	])
	if r["waste_cards"].size() > 0:
		print("      废卡：" + ", ".join(r["waste_cards"]))
	var p50 := float(r["formation_p50"])
	var p90 := float(r["formation_p90"])
	var pieces_p50 := float(r["pieces_p50"])
	print("    目标判定：P50≤3 场（%s）｜P90≤5 场精英战前（%s）｜成型后达成率≥40%%（%s）" % [
		"达标" if p50 <= 3.0 else "未达标",
		"达标" if p90 <= 5.0 else "未达标",
		"达标" if float(r["avg_playable_rate"]) >= 0.4 else "未达标",
	])
	print("    启动判定：核心件集齐 P50≤3 场（%s）" % [
		"达标" if pieces_p50 <= 3.0 else "未达标",
	])

func _print_combo(sim, combo_id: String, opts: Dictionary) -> void:
	if not sim.combo_defs.has(combo_id):
		printerr("未知连击：%s（用 --action list 查看）" % combo_id)
		quit(1)
		return
	var combo: Dictionary = sim.combo_defs[combo_id]
	print("== 连击：%s（%s）==" % [combo_id, combo["name"]])
	_print_baseline(sim, combo_id)
	print("")
	_print_formation(sim, combo_id, opts)

func _parse_deck(spec: String) -> Array:
	var deck: Array = []
	for part in spec.split(","):
		var kv := part.split(":")
		if kv.size() != 2:
			printerr("卡组格式错误：%s（应为 id:数量,id:数量）" % part)
			continue
		for i in int(kv[1]):
			deck.append(kv[0].strip_edges())
	return deck

func _print_deck(sim, opts: Dictionary) -> void:
	var combo_id := str(opts.get("combo", ""))
	var spec := str(opts.get("deck", ""))
	if combo_id.is_empty() or spec.is_empty():
		printerr("--action deck 需要 --combo <id> 与 --deck \"id:数量,...\"")
		quit(1)
		return
	var deck := _parse_deck(spec)
	var detail: Dictionary = sim.deck_detail_stats(deck, combo_id)
	print("== 指定卡组（%d 张）：%s ==" % [deck.size(), spec])
	print("  连击达成率：%.1f%%　可打出去：%.1f%%　卡手率：%.1f%%" % [
		detail["combo_rate"] * 100.0,
		detail["playable_rate"] * 100.0,
		detail["dead_rate"] * 100.0,
	])

func _print_report(sim, opts: Dictionary) -> void:
	print("===== 卡组构筑验证报告（设计文档 3.4.5）=====")
	print("卡池：%d 张（含演示卡）｜目标线：普通 ≥40%% ／ 毕业 ≥70%% ／ P90 ≤ 5 场" % sim.cards_by_id.size())
	for combo_id in sim.combo_defs.keys():
		var combo: Dictionary = sim.combo_defs[combo_id]
		print("")
		print("== 连击：%s（%s）==" % [combo_id, combo["name"]])
		_print_baseline(sim, combo_id)
		print("")
		_print_formation(sim, combo_id, opts)
