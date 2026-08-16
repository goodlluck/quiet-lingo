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
        Assert-True (@($metadata.sources.name) -contains "Open English WordNet 2025") "缺少 Open English WordNet 例句来源"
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

    Invoke-Test "every runtime word has an example sentence" {
        foreach ($track in @("ielts", "toeic", "business")) {
            $words = @(Get-TrackWords -Track $track)
            $missing = @($words | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.example) })
            Assert-Equal 0 $missing.Count "$track 仍有单词缺少例句"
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
        Assert-True ($menuOutput -match "Review due records") "默认菜单缺少到期复习入口"
        Assert-True ($menuOutput -match "Add new records") "默认菜单缺少新词入口"
        Assert-True ($menuOutput -notmatch "英语|雅思|托业|单词|阅读|学习|词典|WORKNOTE") "默认菜单暴露了学习用途"
    }

    Invoke-Test "vocabulary screen hides local meanings by default" {
        $launcher = Join-Path $root "workspace.ps1"
        $studyPath = Join-Path $testDirectory "covert-vocabulary-progress.json"
        $studyOutput = @("", "") | & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $launcher study ielts 1 -DataPath $studyPath | Out-String
        Assert-True ($studyOutput -match "TERMINOLOGY AUDIT / RECORD 1 OF 1") "单词页面没有使用审阅式标题"
        Assert-True ($studyOutput -match "detail\s+") "单词页面没有显示英文释义"
        Assert-True ($studyOutput -match "sample\s+") "单词页面没有显示例句"
        Assert-True ($studyOutput -notmatch "\[[1-4]\]") "单词页面仍显示数字选项"
        Assert-True ($studyOutput -notmatch "[\u3400-\u9fff]") "单词页面默认显示了中文内容"
    }

    Invoke-Test "local meaning is available on demand" {
        $launcher = Join-Path $root "workspace.ps1"
        $studyPath = Join-Path $testDirectory "meaning-on-demand-progress.json"
        $studyOutput = @("m", "", "") | & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $launcher study ielts 1 -DataPath $studyPath | Out-String
        Assert-True ($studyOutput -match "local\s+") "按 m 后没有显示本地释义"
        Assert-True ($studyOutput -match "[\u3400-\u9fff]") "按 m 后没有显示中文释义"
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

    Invoke-Test "review-only and new-only queues stay separate" {
        $progress = New-Progress
        $now = [DateTime]::Parse("2026-08-16T00:00:00Z").ToUniversalTime()
        $words = @(Get-TrackWords -Track "ielts" | Select-Object -First 3)
        [void](Update-ReviewState -Progress $progress -WordId $words[0].id -Rating "good" -Now $now.AddDays(-2))
        [void](Update-ReviewState -Progress $progress -WordId $words[1].id -Rating "good" -Now $now)

        $reviewQueue = @(Get-WordQueue -Progress $progress -Track "ielts" -Count 10 -Now $now -ReviewOnly)
        Assert-Equal 1 $reviewQueue.Count "到期复习队列数量错误"
        Assert-Equal $words[0].id $reviewQueue[0].id "到期复习队列没有返回已到期单词"

        $newQueue = @(Get-WordQueue -Progress $progress -Track "ielts" -Count 10 -Now $now -NewOnly)
        Assert-Equal 10 $newQueue.Count "新词队列数量错误"
        Assert-True (@($newQueue.id) -notcontains $words[0].id) "新词队列包含已学习单词"
        Assert-True (@($newQueue.id) -notcontains $words[1].id) "新词队列包含尚未到期的已学习单词"

        $mixedQueue = @(Get-WordQueue -Progress $progress -Track "ielts" -Count 2 -Now $now)
        Assert-Equal $words[0].id $mixedQueue[0].id "混合队列没有优先返回到期单词"
    }

    Invoke-Test "reading questions can reopen the document" {
        $launcher = Join-Path $root "workspace.ps1"
        $readingPath = Join-Path $testDirectory "reading-reference-progress.json"
        $readingInput = @("", "r", "", "1", "", "1", "", "1", "", "")
        $readingOutput = $readingInput | & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $launcher reading ielts -DataPath $readingPath | Out-String
        $documentViews = ([regex]::Matches($readingOutput, "LOCAL WORKSPACE / DOCUMENT")).Count
        Assert-True ($documentViews -ge 2) "答题时按 r 没有重新显示文章"
        Assert-True ($readingOutput -match "Reopen document") "阅读题页面没有显示返回文章提示"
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

    Invoke-Test "easy rating schedules a longer interval" {
        $progress = New-Progress
        $now = [DateTime]::Parse("2026-08-15T00:00:00Z").ToUniversalTime()
        $easy = Update-ReviewState -Progress $progress -WordId "ielts-coherent" -Rating "easy" -Now $now
        Assert-Equal 1 $easy.repetitions "轻松掌握后的重复次数错误"
        Assert-Equal 3 $easy.intervalDays "首次轻松掌握应安排三天后复习"
        Assert-Equal "easy" $easy.lastRating "轻松掌握等级没有保存"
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
