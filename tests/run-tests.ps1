$ErrorActionPreference = "Stop"
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root "src\WorkNote.psm1") -Force

$script:Passed = 0
$script:Failed = 0

function Assert-True {
    param(
        [Parameter(Mandatory = $true)][bool]$Condition,
        [Parameter(Mandatory = $true)][string]$Message
    )
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param(
        $Expected,
        $Actual,
        [Parameter(Mandatory = $true)][string]$Message
    )
    if ($Expected -ne $Actual) {
        throw "$Message (expected: $Expected, actual: $Actual)"
    }
}

function Invoke-Test {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][ScriptBlock]$Test
    )
    try {
        & $Test
        $script:Passed += 1
        Write-Host "PASS  $Name" -ForegroundColor Green
    }
    catch {
        $script:Failed += 1
        Write-Host "FAIL  $Name" -ForegroundColor Red
        Write-Host "      $($_.Exception.Message)" -ForegroundColor Red
    }
}

$testDirectory = Join-Path $root (".worknote-test-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $testDirectory | Out-Null

try {
    Invoke-Test "catalog contains all tracks" {
        $catalog = Get-Catalog
        Assert-Equal 36 @($catalog.words).Count "词汇总数不正确"
        Assert-Equal 6 @($catalog.readings).Count "阅读总数不正确"
        foreach ($track in @("ielts", "toeic", "business")) {
            Assert-Equal 12 @($catalog.words | Where-Object { $_.track -eq $track }).Count "$track 词汇数不正确"
            Assert-Equal 2 @($catalog.readings | Where-Object { $_.track -eq $track }).Count "$track 阅读数不正确"
        }
    }

    Invoke-Test "catalog IDs and answers are valid" {
        $catalog = Get-Catalog
        $ids = @($catalog.words.id) + @($catalog.readings.id)
        Assert-Equal $ids.Count @($ids | Sort-Object -Unique).Count "内容 ID 必须唯一"
        foreach ($reading in @($catalog.readings)) {
            foreach ($question in @($reading.questions)) {
                Assert-True ($question.answer -ge 0) "答案编号不能小于零"
                Assert-True ($question.answer -lt @($question.options).Count) "答案编号超出选项范围"
            }
        }
    }

    Invoke-Test "open data metadata has complete libraries" {
        $metadata = Get-OpenDataMetadata
        Assert-True ($null -ne $metadata) "缺少开放数据 metadata.json"
        Assert-Equal 770611 ([int]$metadata.ecdictEntries) "ECDICT 词条数不正确"
        Assert-Equal 5040 ([int]$metadata.words.ielts) "IELTS 词库数量不正确"
        Assert-Equal 11154 ([int]$metadata.words.toeic) "TOEIC 词库数量不正确"
        Assert-Equal 1181 ([int]$metadata.words.business) "商务词库数量不正确"
        Assert-Equal 19034 ([int]$metadata.readings.passages) "阅读段落数量不正确"
        Assert-Equal 129572 ([int]$metadata.readings.questions) "阅读题目数量不正确"
    }

    Invoke-Test "large word libraries load without nesting" {
        foreach ($expected in @(
            @{ track = "ielts"; count = 5042 },
            @{ track = "toeic"; count = 11154 },
            @{ track = "business"; count = 1184 }
        )) {
            $words = @(Get-TrackWords -Track $expected.track)
            Assert-Equal $expected.count $words.Count "$($expected.track) 运行时词数不正确"
            Assert-True (@($words | Where-Object { $null -eq $_.id }).Count -eq 0) "$($expected.track) 存在无 ID 词条"
        }
    }

    Invoke-Test "full dictionary lookup returns fields" {
        $entry = Get-DictionaryEntry -Word "mitigate"
        Assert-True ($null -ne $entry) "完整词典未找到 mitigate"
        Assert-Equal "mitigate" $entry.word "词典返回了错误词条"
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$entry.translation)) "词典中文释义为空"
    }

    Invoke-Test "large reading library returns valid questions" {
        $progress = New-Progress
        $reading = Get-RandomLargeReading -Progress $progress
        Assert-True ($null -ne $reading) "无法随机读取大阅读库"
        Assert-True (@($reading.questions).Count -gt 0) "阅读材料没有题目"
        foreach ($question in @($reading.questions)) {
            Assert-Equal 4 @($question.options).Count "开放阅读题不是四选一"
            Assert-True ([int]$question.answer -ge 0 -and [int]$question.answer -lt 4) "开放阅读答案编号无效"
        }
    }

    Invoke-Test "track aliases resolve" {
        Assert-Equal "ielts" (Resolve-Track "雅思") "雅思别名解析失败"
        Assert-Equal "toeic" (Resolve-Track "2") "数字别名解析失败"
        Assert-Equal "business" (Resolve-Track "BIZ") "大小写别名解析失败"
    }

    Invoke-Test "covert labels do not expose study tracks" {
        Assert-Equal "academic-docs" (Get-CovertTrackLabel "ielts") "IELTS 中性标签错误"
        Assert-Equal "client-ops" (Get-CovertTrackLabel "toeic") "TOEIC 中性标签错误"
        Assert-Equal "corporate-materials" (Get-CovertTrackLabel "business") "商务中性标签错误"
    }

    Invoke-Test "default menu uses neutral terminology" {
        $launcher = Join-Path $root "workspace.ps1"
        $menuPath = Join-Path $testDirectory "menu-progress.json"
        $menuOutput = @("q") | & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $launcher interactive -DataPath $menuPath | Out-String
        Assert-True ($menuOutput -match "LOCAL WORKSPACE / INDEX") "默认菜单没有使用中性标题"
        Assert-True ($menuOutput -match "Review records") "默认菜单缺少中性操作项"
        Assert-True ($menuOutput -notmatch "英语|雅思|托业|单词|阅读|学习|词典|WORKNOTE") "默认菜单暴露了学习用途"
    }

    Invoke-Test "status command uses neutral terminology" {
        $launcher = Join-Path $root "workspace.ps1"
        $statusPath = Join-Path $testDirectory "status-progress.json"
        $statusOutput = & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $launcher status -DataPath $statusPath | Out-String
        Assert-True ($statusOutput -match "LOCAL WORKSPACE / ACTIVITY") "状态页没有使用中性标题"
        Assert-True ($statusOutput -notmatch "英语|雅思|托业|单词|阅读|学习|词典|WORKNOTE") "状态页暴露了学习用途"
    }

    Invoke-Test "auto-hide timeout is configurable" {
        $previous = $env:WORKNOTE_AUTO_HIDE_SECONDS
        try {
            $env:WORKNOTE_AUTO_HIDE_SECONDS = "45"
            Assert-Equal 45 (Get-AutoHideSeconds) "自动隐藏秒数配置无效"
            $env:WORKNOTE_AUTO_HIDE_SECONDS = "0"
            Assert-Equal 0 (Get-AutoHideSeconds) "自动隐藏关闭配置无效"
            $env:WORKNOTE_AUTO_HIDE_SECONDS = "invalid"
            Assert-Equal 90 (Get-AutoHideSeconds) "无效配置应回退到默认值"
        }
        finally {
            $env:WORKNOTE_AUTO_HIDE_SECONDS = $previous
        }
    }

    Invoke-Test "new progress yields requested queue" {
        $progress = New-Progress
        $queue = @(Get-WordQueue -Progress $progress -Track "ielts" -Count 5)
        Assert-Equal 5 $queue.Count "首次学习队列长度不正确"
        Assert-Equal 5 @($queue.id | Sort-Object -Unique).Count "队列中不应有重复单词"
    }

    Invoke-Test "review scheduling updates interval" {
        $progress = New-Progress
        $now = [DateTime]::Parse("2026-08-15T00:00:00Z").ToUniversalTime()
        $first = Update-ReviewState -Progress $progress -WordId "ielts-feasible" -Rating "good" -Now $now
        Assert-Equal 1 $first.repetitions "首次记住后的重复次数错误"
        Assert-Equal 1 $first.intervalDays "首次记住后的间隔应为一天"
        $second = Update-ReviewState -Progress $progress -WordId "ielts-feasible" -Rating "good" -Now $now.AddDays(1)
        Assert-Equal 2 $second.repetitions "第二次记住后的重复次数错误"
        Assert-Equal 3 $second.intervalDays "第二次记住后的间隔应为三天"
        $again = Update-ReviewState -Progress $progress -WordId "ielts-feasible" -Rating "again" -Now $now.AddDays(2)
        Assert-Equal 0 $again.repetitions "再来一次应重置重复次数"
        Assert-True ($again.intervalDays -lt 0.01) "再来一次应安排短间隔复习"
    }

    Invoke-Test "progress round trip preserves data" {
        $path = Join-Path $testDirectory "progress.json"
        $progress = New-Progress
        $progress.activeTrack = "toeic"
        $progress.totalReviews = 7
        [void](Update-ReviewState -Progress $progress -WordId "toeic-agenda" -Rating "hard")
        Save-Progress -Progress $progress -Path $path
        $loaded = Read-Progress -Path $path
        Assert-Equal "toeic" $loaded.activeTrack "学习路线未正确保存"
        Assert-Equal 7 $loaded.totalReviews "复习次数未正确保存"
        Assert-True ($null -ne $loaded.reviewState.PSObject.Properties["toeic-agenda"]) "复习状态未正确保存"
    }
}
finally {
    if (Test-Path -LiteralPath $testDirectory) {
        Remove-Item -LiteralPath $testDirectory -Recurse -Force
    }
}

Write-Host ""
Write-Host "$($script:Passed) passed, $($script:Failed) failed"
if ($script:Failed -gt 0) { exit 1 }
