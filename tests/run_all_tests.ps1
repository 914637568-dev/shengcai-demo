# 一键运行全部 headless 测试（卡牌加载 / 战斗循环 / 战斗场景 UI）
# 用法：powershell -File tests/run_all_tests.ps1
# 输出用英文：Windows PowerShell 5.1 控制台按 GBK 解析 UTF-8 脚本会导致中文乱码
# 原生程序写 stderr 时不要当终止错误（测试中"故意构造坏 JSON"会输出预期错误）
$PSNativeCommandUseErrorActionPreference = $false

$tests = @(
	"tests/test_card_loader.gd",
	"tests/test_battle_loop.gd",
	"tests/test_battle_scene.gd",
	"tests/test_map_generator.gd",
	"tests/test_deck_metrics.gd",
	"tests/test_deck_presets.gd",
	"tests/test_story_loader.gd",
	"tests/test_new_stories.gd",
	"tests/test_story_reward_flow.gd",
	"tests/test_story_scene.gd",
	"tests/test_story_battle.gd",
	"tests/test_story_images.gd",
	"tests/test_story_layout.gd",
	"tests/test_reward_generator.gd",
	"tests/test_reward_scene.gd",
	"tests/test_blood_flow.gd",
	"tests/test_relics.gd"
)

$failed = @()
foreach ($t in $tests) {
	Write-Host ""
	Write-Host "== Running $t =="
	$output = & Godot_console.exe --headless --path . -s $t 2>&1
	$output | Out-Host
	if ($LASTEXITCODE -ne 0) {
		$failed += $t
	}
}

if ($failed.Count -gt 0) {
	Write-Host ""
	Write-Host "FAILED: $($failed -join ', ')"
	exit 1
}
Write-Host ""
Write-Host "ALL TESTS PASSED"
exit 0
