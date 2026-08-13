extends Node
## 全局背景音乐管理器：主菜单 / 剧情 / 战斗共用同一个播放器。
## 场景切换时音乐不中断；同一曲目不重复重启（章节内剧情与战斗无缝延续）。

## 章节 BGM 映射：按剧情节点 id 前缀选择（lt_* 灯塔 / icon_* 圣像）
const STORY_BGM_BY_PREFIX := {
	"lt_": "res://assets/audio/music/lighthouse_story_bgm",
	"icon_": "res://assets/audio/music/twin_icon_story_bgm",
	"ovt_": "res://assets/audio/music/ovt_story_bgm",
	"cel_": "res://assets/audio/music/cel_story_bgm",
	"out_": "res://assets/audio/music/out_story_bgm",
}
## 主菜单背景音乐（当前策略：主菜单静音，进入剧情后播放；如需恢复开场音乐可直接启用）
const MENU_BGM_PATH := "res://assets/audio/music/lighthouse_story_bgm"
const BGM_VOLUME_DB := -12.0
## 渐变参数：淡入时长 / 淡出时长 / 静音参考音量
const FADE_IN_SECONDS := 1.2
const FADE_OUT_SECONDS := 0.6
const MUTE_DB := -40.0

var _bgm_player: AudioStreamPlayer
var _current_path := ""
var _fade_tween: Tween

func _ready() -> void:
	_bgm_player = AudioStreamPlayer.new()
	# 从静音音量起步，保证首次播放是淡入而非"哐"地出声
	_bgm_player.volume_db = MUTE_DB
	add_child(_bgm_player)

## 播放主菜单背景音乐（文件缺失时静默跳过）
func play_menu_bgm() -> void:
	play_bgm(MENU_BGM_PATH)

## 按剧情节点 id 播放对应章节背景音乐；无匹配章节时保持当前音乐（如卡组选择节点）
func play_story_bgm(node_id: String) -> void:
	var base_path := ""
	for p in STORY_BGM_BY_PREFIX:
		if node_id.begins_with(p):
			base_path = STORY_BGM_BY_PREFIX[p]
			break
	if base_path.is_empty():
		return
	play_bgm(base_path)

## 播放指定 BGM（base_path 不含扩展名）；同曲目播放中不重启，找不到文件静默跳过
func play_bgm(base_path: String) -> void:
	if base_path.is_empty():
		return
	var stream_path := ""
	for ext in ["ogg", "mp3", "wav"]:
		var candidate := "%s.%s" % [base_path, ext]
		if ResourceLoader.exists(candidate):
			stream_path = candidate
			break
	if stream_path.is_empty():
		return
	if _current_path == stream_path and _bgm_player.playing:
		return
	_current_path = stream_path
	# 有旧曲在播：先淡出再淡入新曲；无旧曲：直接淡入
	if _bgm_player.playing and _bgm_player.stream != null:
		_kill_fade()
		_fade_tween = create_tween()
		_fade_tween.tween_property(_bgm_player, "volume_db", MUTE_DB, FADE_OUT_SECONDS)
		_fade_tween.tween_callback(_start_stream.bind(stream_path))
	else:
		_start_stream(stream_path)

## 停止并清空当前音乐（需要安静场景时调用）
func stop_bgm() -> void:
	_current_path = ""
	if not _bgm_player.playing or _bgm_player.stream == null:
		return
	# 淡出后停止，避免戛然而止
	_kill_fade()
	_fade_tween = create_tween()
	_fade_tween.tween_property(_bgm_player, "volume_db", MUTE_DB, FADE_OUT_SECONDS)
	_fade_tween.tween_callback(func() -> void:
		_bgm_player.stop()
		_bgm_player.volume_db = MUTE_DB
	)

## 加载新曲并淡入；旧曲已由调用方安排淡出
func _start_stream(stream_path: String) -> void:
	var stream := load(stream_path) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	_bgm_player.stream = stream
	_bgm_player.volume_db = MUTE_DB
	_bgm_player.play()
	_kill_fade()
	_fade_tween = create_tween()
	_fade_tween.tween_property(_bgm_player, "volume_db", BGM_VOLUME_DB, FADE_IN_SECONDS)
	print("[BGM] 播放 %s" % stream_path)

func _kill_fade() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null
