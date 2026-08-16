Set-StrictMode -Version 2.0

$script:RootPath = Split-Path -Parent $PSScriptRoot
$script:CatalogPath = Join-Path $script:RootPath "content\catalog.json"
$script:DataPath = Join-Path $script:RootPath "data"
$script:WordLibraryPath = Join-Path $script:DataPath "words"
$script:ReadingLibraryPath = Join-Path $script:DataPath "readings\squad.jsonl"
$script:DictionaryPath = Join-Path $script:DataPath "sources\ecdict.csv"
$script:MetadataPath = Join-Path $script:DataPath "metadata.json"
$script:Catalog = $null
$script:OpenDataMetadata = $null
$script:WordLibraryCache = @{}
$script:ExitRequested = $false
$script:TrackNames = @{
    "ielts"    = "IELTS 雅思"
    "toeic"    = "TOEIC 托业"
    "business" = "商务英语"
}

function Get-UtcStamp {
    return [DateTime]::UtcNow.ToString("o")
}

function Get-DefaultDataPath {
    if (-not [string]::IsNullOrWhiteSpace($env:WORKNOTE_DATA)) {
        return $env:WORKNOTE_DATA
    }

    $basePath = $env:LOCALAPPDATA
    if ([string]::IsNullOrWhiteSpace($basePath)) {
        $basePath = [Environment]::GetFolderPath("LocalApplicationData")
    }
    $directory = Join-Path $basePath "WorkNote"
    $currentPath = Join-Path $directory "workspace-cache.json"
    $legacyPath = Join-Path $directory "progress.json"
    if (-not (Test-Path -LiteralPath $currentPath) -and (Test-Path -LiteralPath $legacyPath)) {
        return $legacyPath
    }
    return $currentPath
}

function Get-Catalog {
    if ($null -eq $script:Catalog) {
        if (-not (Test-Path -LiteralPath $script:CatalogPath)) {
            throw "找不到学习内容：$($script:CatalogPath)"
        }
        $raw = Get-Content -LiteralPath $script:CatalogPath -Raw -Encoding UTF8
        $script:Catalog = $raw | ConvertFrom-Json
    }
    return $script:Catalog
}

function Get-OpenDataMetadata {
    if ($null -eq $script:OpenDataMetadata -and (Test-Path -LiteralPath $script:MetadataPath)) {
        try {
            $raw = Get-Content -LiteralPath $script:MetadataPath -Raw -Encoding UTF8
            $script:OpenDataMetadata = $raw | ConvertFrom-Json
        }
        catch { }
    }
    return $script:OpenDataMetadata
}

function Get-TrackWords {
    param([Parameter(Mandatory = $true)][string]$Track)

    if ($script:WordLibraryCache.ContainsKey($Track)) {
        return $script:WordLibraryCache[$Track]
    }

    $combined = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($word in @((Get-Catalog).words | Where-Object { $_.track -eq $Track })) {
        $key = ([string]$word.word).Trim().ToLowerInvariant()
        if (-not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            [void]$combined.Add($word)
        }
    }

    $libraryPath = Join-Path $script:WordLibraryPath "$Track.json"
    if (Test-Path -LiteralPath $libraryPath) {
        try {
            $raw = Get-Content -LiteralPath $libraryPath -Raw -Encoding UTF8
            $libraryWords = $raw | ConvertFrom-Json
            foreach ($word in $libraryWords) {
                $key = ([string]$word.word).Trim().ToLowerInvariant()
                if (-not [string]::IsNullOrWhiteSpace($key) -and -not $seen.ContainsKey($key)) {
                    $seen[$key] = $true
                    [void]$combined.Add($word)
                }
            }
        }
        catch {
            throw "开放词库无法读取：$libraryPath。可运行 tools\import-open-data.ps1 重新生成。"
        }
    }

    $result = $combined.ToArray()
    $script:WordLibraryCache[$Track] = $result
    return $result
}

function New-Progress {
    return [PSCustomObject]@{
        version        = 1
        activeTrack    = "ielts"
        dailyGoal      = 10
        createdAt      = Get-UtcStamp
        lastStudyAt    = $null
        totalReviews   = 0
        correctAnswers = 0
        reviewState    = [PSCustomObject]@{}
        readingDone    = @()
        sessions       = @()
    }
}

function Repair-Progress {
    param([Parameter(Mandatory = $true)]$Progress)

    $defaults = New-Progress
    foreach ($property in $defaults.PSObject.Properties) {
        if ($null -eq $Progress.PSObject.Properties[$property.Name]) {
            $Progress | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value
        }
    }
    if ($null -eq $Progress.reviewState) {
        $Progress.reviewState = [PSCustomObject]@{}
    }
    if ($null -eq $Progress.readingDone) {
        $Progress.readingDone = @()
    }
    if ($null -eq $Progress.sessions) {
        $Progress.sessions = @()
    }
    return $Progress
}

function Read-Progress {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return New-Progress
    }
    try {
        $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
        if ([string]::IsNullOrWhiteSpace($raw)) {
            return New-Progress
        }
        return Repair-Progress ($raw | ConvertFrom-Json)
    }
    catch {
        $backup = "$Path.broken-$([DateTime]::Now.ToString('yyyyMMdd-HHmmss'))"
        Copy-Item -LiteralPath $Path -Destination $backup -Force
        throw "学习记录无法读取，已备份到 $backup。请检查 JSON 格式后重试。"
    }
}

function Save-Progress {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $directory = Split-Path -Parent $Path
    if ([string]::IsNullOrWhiteSpace($directory)) {
        $directory = (Get-Location).Path
        $Path = Join-Path $directory $Path
    }
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $json = $Progress | ConvertTo-Json -Depth 10
    $tempPath = "$Path.tmp"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tempPath, $json, $utf8)
    Move-Item -LiteralPath $tempPath -Destination $Path -Force
}

function Resolve-Track {
    param(
        [string]$Track,
        [string]$Fallback = "ielts"
    )

    if ([string]::IsNullOrWhiteSpace($Track)) {
        return $Fallback
    }
    $key = $Track.Trim().ToLowerInvariant()
    $aliases = @{
        "1" = "ielts"; "雅思" = "ielts"; "ielts" = "ielts"
        "2" = "toeic"; "托业" = "toeic"; "toeic" = "toeic"
        "3" = "business"; "商务" = "business"; "business" = "business"; "biz" = "business"
    }
    if ($aliases.ContainsKey($key)) {
        return $aliases[$key]
    }
    throw "未知学习路线 '$Track'。可选：ielts、toeic、business。"
}

function Get-TrackLabel {
    param([Parameter(Mandatory = $true)][string]$Track)
    if ($script:TrackNames.ContainsKey($Track)) {
        return $script:TrackNames[$Track]
    }
    return $Track
}

function Get-CovertTrackLabel {
    param([Parameter(Mandatory = $true)][string]$Track)
    $labels = @{
        "ielts" = "academic-docs"
        "toeic" = "client-ops"
        "business" = "corporate-materials"
    }
    if ($labels.ContainsKey($Track)) { return $labels[$Track] }
    return "local-index"
}

function Set-DynamicProperty {
    param(
        [Parameter(Mandatory = $true)]$Object,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)]$Value
    )

    if ($null -eq $Object.PSObject.Properties[$Name]) {
        $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
    }
    else {
        $Object.$Name = $Value
    }
}

function Get-ReviewEntry {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$WordId
    )
    $property = $Progress.reviewState.PSObject.Properties[$WordId]
    if ($null -eq $property) {
        return $null
    }
    return $property.Value
}

function Update-ReviewState {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$WordId,
        [Parameter(Mandatory = $true)][ValidateSet("again", "hard", "good", "easy")] [string]$Rating,
        [DateTime]$Now = [DateTime]::UtcNow
    )

    $entry = Get-ReviewEntry -Progress $Progress -WordId $WordId
    if ($null -eq $entry) {
        $entry = [PSCustomObject]@{
            repetitions = 0
            intervalDays = 0.0
            ease         = 2.3
            dueAt        = $Now.ToString("o")
            lastRating   = $null
        }
    }

    $repetitions = [int]$entry.repetitions
    $interval = [double]$entry.intervalDays
    $ease = [double]$entry.ease

    switch ($Rating) {
        "again" {
            $repetitions = 0
            $interval = 0.007
            $ease = [Math]::Max(1.3, $ease - 0.20)
        }
        "hard" {
            $repetitions += 1
            $interval = if ($interval -lt 1.0) { 1.0 } else { [Math]::Max(1.0, $interval * 1.2) }
            $ease = [Math]::Max(1.3, $ease - 0.05)
        }
        "good" {
            $repetitions += 1
            if ($repetitions -eq 1) { $interval = 1.0 }
            elseif ($repetitions -eq 2) { $interval = 3.0 }
            else { $interval = [Math]::Max(4.0, $interval * $ease) }
            $ease = [Math]::Min(3.0, $ease + 0.05)
        }
        "easy" {
            $repetitions += 1
            if ($repetitions -eq 1) { $interval = 3.0 }
            elseif ($repetitions -eq 2) { $interval = 7.0 }
            else { $interval = [Math]::Max(8.0, $interval * $ease * 1.3) }
            $ease = [Math]::Min(3.0, $ease + 0.15)
        }
    }

    $entry.repetitions = $repetitions
    $entry.intervalDays = [Math]::Round($interval, 3)
    $entry.ease = [Math]::Round($ease, 2)
    $entry.dueAt = $Now.AddDays($interval).ToString("o")
    $entry.lastRating = $Rating
    Set-DynamicProperty -Object $Progress.reviewState -Name $WordId -Value $entry
    return $entry
}

function Get-WordQueue {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$Track,
        [int]$Count = 5,
        [DateTime]$Now = [DateTime]::UtcNow,
        [switch]$ReviewOnly,
        [switch]$NewOnly
    )

    if ($ReviewOnly -and $NewOnly) { throw "ReviewOnly and NewOnly cannot be used together." }

    $words = @(Get-TrackWords -Track $Track)
    $due = New-Object System.Collections.ArrayList
    $new = New-Object System.Collections.ArrayList
    foreach ($word in $words) {
        $entry = Get-ReviewEntry -Progress $Progress -WordId $word.id
        if ($null -eq $entry) {
            [void]$new.Add($word)
        }
        else {
            try { $dueAt = [DateTime]::Parse($entry.dueAt).ToUniversalTime() }
            catch { $dueAt = [DateTime]::MinValue }
            if ($dueAt -le $Now) {
                [void]$due.Add($word)
            }
        }
    }

    $result = New-Object System.Collections.ArrayList
    if (-not $NewOnly) {
        $dueTake = [Math]::Min($Count, $due.Count)
        if ($dueTake -gt 0) {
            $orderedDue = @($due | Sort-Object {
                $state = Get-ReviewEntry -Progress $Progress -WordId $_.id
                try { [DateTime]::Parse($state.dueAt).ToUniversalTime() }
                catch { [DateTime]::MinValue }
            })
            foreach ($word in @($orderedDue | Select-Object -First $dueTake)) { [void]$result.Add($word) }
        }
    }
    if (-not $ReviewOnly) {
        $remaining = $Count - $result.Count
        $newTake = [Math]::Min($remaining, $new.Count)
        if ($newTake -gt 0) {
            foreach ($word in @($new | Get-Random -Count $newTake)) { [void]$result.Add($word) }
        }
    }
    return $result.ToArray()
}

function Get-WordAvailability {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$Track,
        [DateTime]$Now = [DateTime]::UtcNow
    )

    $newCount = 0
    $dueCount = 0
    foreach ($word in @(Get-TrackWords -Track $Track)) {
        $entry = Get-ReviewEntry -Progress $Progress -WordId $word.id
        if ($null -eq $entry) {
            $newCount += 1
            continue
        }
        try { $dueAt = [DateTime]::Parse($entry.dueAt).ToUniversalTime() }
        catch { $dueAt = [DateTime]::MinValue }
        if ($dueAt -le $Now) { $dueCount += 1 }
    }
    return [PSCustomObject]@{ new = $newCount; due = $dueCount }
}

function Get-TodayReviewCount {
    param([Parameter(Mandatory = $true)]$Progress)
    $today = [DateTime]::Now.ToString("yyyy-MM-dd")
    return @($Progress.sessions | Where-Object { $_.date -eq $today -and $_.type -eq "words" } | ForEach-Object { [int]$_.count } | Measure-Object -Sum).Sum
}

function Add-Session {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$Type,
        [Parameter(Mandatory = $true)][string]$Track,
        [int]$Count,
        [int]$Correct
    )

    $session = [PSCustomObject]@{
        at      = Get-UtcStamp
        date    = [DateTime]::Now.ToString("yyyy-MM-dd")
        type    = $Type
        track   = $Track
        count   = $Count
        correct = $Correct
    }
    $Progress.sessions = @($Progress.sessions) + @($session)
    if (@($Progress.sessions).Count -gt 100) {
        $Progress.sessions = @($Progress.sessions | Select-Object -Last 100)
    }
    $Progress.lastStudyAt = $session.at
}

function Test-HideCommand {
    param([string]$Value)
    if ($null -eq $Value) { return $false }
    return @("h", "hide", "隐藏") -contains $Value.Trim().ToLowerInvariant()
}

function Test-QuitCommand {
    param([string]$Value)
    if ($null -eq $Value) { return $false }
    return @("q", "quit", "exit", "退出") -contains $Value.Trim().ToLowerInvariant()
}

function Clear-WorkNoteScreen {
    try {
        if ([Console]::IsOutputRedirected) { return }
    }
    catch { }
    try {
        Clear-Host -ErrorAction Stop
    }
    catch { }
}

function Enable-WorkspaceTheme {
    if (-not (Test-InteractiveConsole)) { return $null }
    if ([string]::Equals($env:WORKNOTE_THEME, "dark", [StringComparison]::OrdinalIgnoreCase)) { return $null }
    try {
        $state = [PSCustomObject]@{
            background = $Host.UI.RawUI.BackgroundColor
            foreground = $Host.UI.RawUI.ForegroundColor
        }
        $Host.UI.RawUI.BackgroundColor = [ConsoleColor]::White
        $Host.UI.RawUI.ForegroundColor = [ConsoleColor]::Black
        Clear-WorkNoteScreen
        return $state
    }
    catch { return $null }
}

function Restore-WorkspaceTheme {
    param($State)
    if ($null -eq $State) { return }
    try {
        $Host.UI.RawUI.BackgroundColor = $State.background
        $Host.UI.RawUI.ForegroundColor = $State.foreground
        if ($script:ExitRequested) { Clear-WorkNoteScreen }
    }
    catch { }
}

function Test-InteractiveConsole {
    try { return -not [Console]::IsInputRedirected }
    catch { return $false }
}

function Get-AutoHideSeconds {
    $seconds = 90
    if (-not [string]::IsNullOrWhiteSpace($env:WORKNOTE_AUTO_HIDE_SECONDS)) {
        $configured = 0
        if ([int]::TryParse($env:WORKNOTE_AUTO_HIDE_SECONDS, [ref]$configured) -and $configured -ge 0) {
            $seconds = $configured
        }
    }
    return $seconds
}

function Read-ConsoleKeyWithTimeout {
    if (-not (Test-InteractiveConsole)) { return $null }
    $timeoutSeconds = Get-AutoHideSeconds
    $started = [DateTime]::UtcNow
    while ($true) {
        try {
            if ([Console]::KeyAvailable) { return [Console]::ReadKey($true) }
        }
        catch { return $null }
        if ($timeoutSeconds -gt 0 -and ([DateTime]::UtcNow - $started).TotalSeconds -ge $timeoutSeconds) {
            return "__timeout__"
        }
        Start-Sleep -Milliseconds 75
    }
}

function Show-CoverScreen {
    Clear-WorkNoteScreen
    $stamp = [DateTime]::Now.ToString("yyyy-MM-dd HH:mm")
    $customCover = $env:WORKNOTE_COVER_FILE
    if (-not [string]::IsNullOrWhiteSpace($customCover) -and (Test-Path -LiteralPath $customCover)) {
        Get-Content -LiteralPath $customCover -TotalCount 60 | ForEach-Object { Write-Host $_ }
    }
    else {
        Write-Host "Windows PowerShell"
        Write-Host "Copyright (C) Microsoft Corporation. All rights reserved."
        Write-Host ""
        Write-Host "PS C:\Workspace\current> Get-Content .\status\summary.txt"
        Write-Host "workspace     local"
        Write-Host "configuration release"
        Write-Host "checks        passed"
        Write-Host "updated       $stamp"
        Write-Host "pending       0"
        Write-Host ""
        Write-Host "PS C:\Workspace\current> " -NoNewline
    }

    if (Test-InteractiveConsole) {
        while ($true) {
            $key = [Console]::ReadKey($true)
            $character = ([string]$key.KeyChar).ToLowerInvariant()
            if ($key.Key -eq [ConsoleKey]::F12 -or $character -eq "h") {
                Clear-WorkNoteScreen
                return "resume"
            }
            if (($key.Modifiers -band [ConsoleModifiers]::Control) -and $key.Key -eq [ConsoleKey]::Q) {
                $script:ExitRequested = $true
                return "quit"
            }
            if ($character -eq "q") {
                $script:ExitRequested = $true
                return "quit"
            }
            if ($key.Key -eq [ConsoleKey]::Enter) {
                Clear-WorkNoteScreen
                return (Show-CoverScreen)
            }
        }
    }

    while ($true) {
        $answer = Read-Host "cover"
        if (Test-QuitCommand $answer) {
            $script:ExitRequested = $true
            return "quit"
        }
        if ([string]::IsNullOrWhiteSpace($answer) -or (Test-HideCommand $answer)) {
            Clear-WorkNoteScreen
            return "resume"
        }
    }
}

function Read-StudyInput {
    param([Parameter(Mandatory = $true)][string]$Prompt)

    if (-not (Test-InteractiveConsole)) {
        $value = Read-Host $Prompt
        if (Test-HideCommand $value) {
            $coverResult = Show-CoverScreen
            if ($coverResult -eq "quit") { return "__quit__" }
            return "__resume__"
        }
        if (Test-QuitCommand $value) {
            $script:ExitRequested = $true
            return "__quit__"
        }
        return $value.Trim()
    }

    Write-Host "$Prompt`: " -NoNewline
    $builder = New-Object System.Text.StringBuilder
    while ($true) {
        $key = Read-ConsoleKeyWithTimeout
        if ($key -eq "__timeout__" -or ($null -ne $key -and $key.Key -eq [ConsoleKey]::F12)) {
            $coverResult = Show-CoverScreen
            if ($coverResult -eq "quit") { return "__quit__" }
            return "__resume__"
        }
        if ($null -eq $key) { return "" }
        if (($key.Modifiers -band [ConsoleModifiers]::Control) -and $key.Key -eq [ConsoleKey]::Q) {
            $script:ExitRequested = $true
            Clear-WorkNoteScreen
            return "__quit__"
        }
        if ($key.Key -eq [ConsoleKey]::Enter) {
            [Console]::WriteLine()
            $value = $builder.ToString().Trim()
            if (Test-HideCommand $value) {
                $coverResult = Show-CoverScreen
                if ($coverResult -eq "quit") { return "__quit__" }
                return "__resume__"
            }
            if (Test-QuitCommand $value) {
                $script:ExitRequested = $true
                Clear-WorkNoteScreen
                return "__quit__"
            }
            return $value
        }
        if ($key.Key -eq [ConsoleKey]::Backspace) {
            if ($builder.Length -gt 0) {
                $builder.Length -= 1
                [Console]::Write("`b `b")
            }
            continue
        }
        if (-not [char]::IsControl($key.KeyChar)) {
            [void]$builder.Append($key.KeyChar)
            [Console]::Write($key.KeyChar)
        }
    }
}

function Read-QuickAction {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [string[]]$ValidKeys = @(),
        [switch]$AllowEnter
    )

    if (-not (Test-InteractiveConsole)) {
        return Read-StudyInput -Prompt $Prompt
    }
    Write-Host "$Prompt " -NoNewline
    while ($true) {
        $key = Read-ConsoleKeyWithTimeout
        if ($key -eq "__timeout__" -or ($null -ne $key -and $key.Key -eq [ConsoleKey]::F12)) {
            $coverResult = Show-CoverScreen
            if ($coverResult -eq "quit") { return "__quit__" }
            return "__resume__"
        }
        if ($null -eq $key) { return "" }
        $character = ([string]$key.KeyChar).ToLowerInvariant()
        if (($key.Modifiers -band [ConsoleModifiers]::Control) -and $key.Key -eq [ConsoleKey]::Q) {
            $script:ExitRequested = $true
            Clear-WorkNoteScreen
            return "__quit__"
        }
        if ($key.Key -eq [ConsoleKey]::Enter -and $AllowEnter) {
            [Console]::WriteLine()
            return ""
        }
        if ($character -eq "h") {
            $coverResult = Show-CoverScreen
            if ($coverResult -eq "quit") { return "__quit__" }
            return "__resume__"
        }
        if ($character -eq "q") {
            $script:ExitRequested = $true
            Clear-WorkNoteScreen
            return "__quit__"
        }
        if ($ValidKeys -contains $character) {
            [Console]::WriteLine($character)
            return $character
        }
    }
}

function Show-WordReviewScreen {
    param(
        [Parameter(Mandatory = $true)]$Word,
        [Parameter(Mandatory = $true)][int]$Position,
        [Parameter(Mandatory = $true)][int]$Total,
        [Parameter(Mandatory = $true)][string]$Track,
        [switch]$ShowMeaning,
        [switch]$ShowHelp
    )
    Clear-WorkNoteScreen
    Write-Host "TERMINOLOGY AUDIT / RECORD $Position OF $Total"
    Write-Host "context  $(Get-CovertTrackLabel $Track)"
    Write-Host "------------------------------------------------------------"
    Write-Host "term     $($Word.word)"
    if (-not [string]::IsNullOrWhiteSpace([string]$Word.phonetic)) {
        Write-Host "meta     $($Word.phonetic)"
    }
    if ($null -ne $Word.PSObject.Properties["definition"] -and -not [string]::IsNullOrWhiteSpace([string]$Word.definition)) {
        Write-Host "detail   $($Word.definition)"
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Word.example)) {
        Write-Host "sample   $($Word.example)"
    }
    if ($ShowMeaning) {
        Write-Host "local    $($Word.meaning)"
    }
    Write-Host ""
    if ($ShowHelp) {
        Write-Host "commands Enter=accept  R=retry  D=defer  C=close  M=local  ?=help"
        Write-Host "         F12=cover    Q=quit"
        Write-Host ""
    }
}

function Read-WordReviewAction {
    param(
        [Parameter(Mandatory = $true)]$Word,
        [Parameter(Mandatory = $true)][int]$Position,
        [Parameter(Mandatory = $true)][int]$Total,
        [Parameter(Mandatory = $true)][string]$Track
    )

    $ratingMap = @{
        "r" = "again"
        "1" = "again"
        "d" = "hard"
        "2" = "hard"
        "3" = "good"
        "c" = "easy"
        "4" = "easy"
    }

    while ($true) {
        if (-not (Test-InteractiveConsole)) {
            $value = Read-StudyInput -Prompt "action"
            if ($value -eq "__quit__") { return "__quit__" }
            if ($value -eq "__resume__") {
                Show-WordReviewScreen -Word $Word -Position $Position -Total $Total -Track $Track
                continue
            }
            $value = ([string]$value).Trim().ToLowerInvariant()
            if ([string]::IsNullOrWhiteSpace($value)) { return "good" }
            if ($ratingMap.ContainsKey($value)) { return $ratingMap[$value] }
            if ($value -eq "m") {
                Show-WordReviewScreen -Word $Word -Position $Position -Total $Total -Track $Track -ShowMeaning
                continue
            }
            if ($value -eq "?") {
                Show-WordReviewScreen -Word $Word -Position $Position -Total $Total -Track $Track -ShowHelp
                continue
            }
            Write-Host "invalid action"
            continue
        }

        Write-Host "action> " -NoNewline
        $key = Read-ConsoleKeyWithTimeout
        if ($key -eq "__timeout__" -or ($null -ne $key -and $key.Key -eq [ConsoleKey]::F12)) {
            $coverResult = Show-CoverScreen
            if ($coverResult -eq "quit") { return "__quit__" }
            Show-WordReviewScreen -Word $Word -Position $Position -Total $Total -Track $Track
            continue
        }
        if ($null -eq $key) { return "good" }
        if (($key.Modifiers -band [ConsoleModifiers]::Control) -and $key.Key -eq [ConsoleKey]::Q) {
            $script:ExitRequested = $true
            Clear-WorkNoteScreen
            return "__quit__"
        }
        if ($key.Key -eq [ConsoleKey]::Enter) {
            [Console]::WriteLine()
            return "good"
        }

        $character = ([string]$key.KeyChar).ToLowerInvariant()
        if ($character -eq "h") {
            $coverResult = Show-CoverScreen
            if ($coverResult -eq "quit") { return "__quit__" }
            Show-WordReviewScreen -Word $Word -Position $Position -Total $Total -Track $Track
            continue
        }
        if ($character -eq "q") {
            $script:ExitRequested = $true
            Clear-WorkNoteScreen
            return "__quit__"
        }
        if ($character -eq "m") {
            [Console]::WriteLine("m")
            Show-WordReviewScreen -Word $Word -Position $Position -Total $Total -Track $Track -ShowMeaning
            continue
        }
        if ($character -eq "?") {
            [Console]::WriteLine("?")
            Show-WordReviewScreen -Word $Word -Position $Position -Total $Total -Track $Track -ShowHelp
            continue
        }
        if ($ratingMap.ContainsKey($character)) {
            [Console]::WriteLine($character)
            return $ratingMap[$character]
        }
    }
}

function Start-WordStudy {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$DataPath,
        [Parameter(Mandatory = $true)][string]$Track,
        [int]$Count = 5,
        [ValidateSet("mixed", "review", "new")][string]$Mode = "mixed"
    )

    $queueParameters = @{ Progress = $Progress; Track = $Track; Count = $Count }
    if ($Mode -eq "review") { $queueParameters.ReviewOnly = $true }
    if ($Mode -eq "new") { $queueParameters.NewOnly = $true }
    $queue = @(Get-WordQueue @queueParameters)
    if ($queue.Count -eq 0) {
        Write-Host ""
        if ($Mode -eq "review") { Write-Host "No records are due for review in the current dataset." }
        elseif ($Mode -eq "new") { Write-Host "No unseen records remain in the current dataset." }
        else { Write-Host "No pending records in the current dataset." }
        return
    }

    $completed = 0
    $accepted = 0
    foreach ($word in $queue) {
        Show-WordReviewScreen -Word $word -Position ($completed + 1) -Total $queue.Count -Track $Track
        $rating = Read-WordReviewAction -Word $word -Position ($completed + 1) -Total $queue.Count -Track $Track
        if ($rating -eq "__quit__") {
            if ($completed -gt 0) {
                Add-Session -Progress $Progress -Type "words" -Track $Track -Count $completed -Correct $accepted
                Save-Progress -Progress $Progress -Path $DataPath
            }
            return
        }

        [void](Update-ReviewState -Progress $Progress -WordId $word.id -Rating $rating)
        $isAccepted = $rating -eq "good" -or $rating -eq "easy"
        if ($isAccepted) { $accepted += 1 }
        $completed += 1
        $Progress.totalReviews = [int]$Progress.totalReviews + 1
        if ($isAccepted) { $Progress.correctAnswers = [int]$Progress.correctAnswers + 1 }
        Save-Progress -Progress $Progress -Path $DataPath
    }

    Add-Session -Progress $Progress -Type "words" -Track $Track -Count $completed -Correct $accepted
    Save-Progress -Progress $Progress -Path $DataPath
    Write-Host ""
    Write-Host "batch complete  processed=$completed  accepted=$accepted"
    [void](Read-QuickAction -Prompt "continue:" -AllowEnter)
}

function Get-RandomLargeReading {
    param([Parameter(Mandatory = $true)]$Progress)

    if (-not (Test-Path -LiteralPath $script:ReadingLibraryPath)) { return $null }
    $completed = @{}
    foreach ($id in @($Progress.readingDone)) { $completed[[string]$id] = $true }
    $file = Get-Item -LiteralPath $script:ReadingLibraryPath
    if ($file.Length -le 0) { return $null }
    $utf8 = New-Object System.Text.UTF8Encoding($false)

    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        $offset = Get-Random -Minimum 0 -Maximum ([int]$file.Length)
        $stream = New-Object System.IO.FileStream($file.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        $reader = $null
        try {
            [void]$stream.Seek($offset, [System.IO.SeekOrigin]::Begin)
            $reader = New-Object System.IO.StreamReader($stream, $utf8, $true, 4096, $false)
            if ($offset -gt 0) { [void]$reader.ReadLine() }
            $line = $reader.ReadLine()
            if ($null -eq $line) {
                [void]$stream.Seek(0, [System.IO.SeekOrigin]::Begin)
                $reader.DiscardBufferedData()
                $line = $reader.ReadLine()
            }
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $reading = $line | ConvertFrom-Json
            if (-not $completed.ContainsKey([string]$reading.id)) { return $reading }
        }
        catch { }
        finally {
            if ($null -ne $reader) { $reader.Dispose() }
            else { $stream.Dispose() }
        }
    }
    return $null
}

function Show-DocumentScreen {
    param([Parameter(Mandatory = $true)]$Passage)
    Clear-WorkNoteScreen
    Write-Host "LOCAL WORKSPACE / DOCUMENT"
    Write-Host "title    $($Passage.title)"
    Write-Host "------------------------------------------------------------"
    Write-Host $Passage.text
    Write-Host "------------------------------------------------------------"
}

function Show-DocumentQuestion {
    param(
        [Parameter(Mandatory = $true)]$Question,
        [Parameter(Mandatory = $true)][int]$Position,
        [Parameter(Mandatory = $true)][int]$Total
    )
    Clear-WorkNoteScreen
    Write-Host "DOCUMENT CHECK / ITEM $Position OF $Total"
    Write-Host "------------------------------------------------------------"
    Write-Host $Question.prompt
    for ($index = 0; $index -lt @($Question.options).Count; $index++) {
        Write-Host "[$($index + 1)] $($Question.options[$index])"
    }
    Write-Host ""
    Write-Host "[r] Reopen document"
}

function Show-DocumentReference {
    param([Parameter(Mandatory = $true)]$Passage)
    while ($true) {
        Show-DocumentScreen -Passage $Passage
        $back = Read-QuickAction -Prompt "return [Enter]:" -AllowEnter
        if ($back -eq "__quit__") { return "__quit__" }
        if ($back -ne "__resume__") { return "" }
    }
}

function Start-ReadingStudy {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$DataPath,
        [Parameter(Mandatory = $true)][string]$Track
    )

    $passages = @((Get-Catalog).readings | Where-Object { $_.track -eq $Track })
    $unread = @($passages | Where-Object { @($Progress.readingDone) -notcontains $_.id })
    if ($unread.Count -gt 0) {
        $passage = $unread | Select-Object -First 1
    }
    else {
        $passage = Get-RandomLargeReading -Progress $Progress
        if ($null -eq $passage) { $passage = $passages | Get-Random }
    }
    if ($null -eq $passage) {
        Write-Host "No documents are available in the current dataset."
        return
    }

    while ($true) {
        Show-DocumentScreen -Passage $passage
        $ready = Read-QuickAction -Prompt "ready [Enter]:" -AllowEnter
        if ($ready -eq "__quit__") { return }
        if ($ready -ne "__resume__") { break }
    }

    $questions = @($passage.questions)
    if ($questions.Count -gt 3) {
        $questions = @($questions | Get-Random -Count 3)
    }
    $correct = 0
    $answered = 0
    foreach ($question in $questions) {
        Show-DocumentQuestion -Question $question -Position ($answered + 1) -Total $questions.Count
        while ($true) {
            $answer = Read-QuickAction -Prompt "select [1-$(@($question.options).Count) / r document]:" -ValidKeys @("1", "2", "3", "4", "r")
            if ($answer -eq "__quit__") {
                if ($answered -gt 0) {
                    Add-Session -Progress $Progress -Type "reading" -Track $Track -Count $answered -Correct $correct
                    Save-Progress -Progress $Progress -Path $DataPath
                }
                return
            }
            if ($answer -eq "__resume__") {
                Show-DocumentQuestion -Question $question -Position ($answered + 1) -Total $questions.Count
                continue
            }
            if ($answer -eq "r") {
                $referenceResult = Show-DocumentReference -Passage $passage
                if ($referenceResult -eq "__quit__") {
                    if ($answered -gt 0) {
                        Add-Session -Progress $Progress -Type "reading" -Track $Track -Count $answered -Correct $correct
                        Save-Progress -Progress $Progress -Path $DataPath
                    }
                    return
                }
                Show-DocumentQuestion -Question $question -Position ($answered + 1) -Total $questions.Count
                continue
            }
            $choice = 0
            if ([int]::TryParse($answer, [ref]$choice) -and $choice -ge 1 -and $choice -le @($question.options).Count) { break }
            Write-Host "invalid selection"
        }
        $answered += 1
        if (($choice - 1) -eq [int]$question.answer) {
            $correct += 1
            Write-Host "check    accepted"
        }
        else {
            Write-Host "check    update required"
            Write-Host "expected $([int]$question.answer + 1). $($question.options[[int]$question.answer])"
        }
        Write-Host "detail   $($question.explanation)"
        $next = Read-QuickAction -Prompt "continue:" -AllowEnter
        if ($next -eq "__quit__") {
            Add-Session -Progress $Progress -Type "reading" -Track $Track -Count $answered -Correct $correct
            Save-Progress -Progress $Progress -Path $DataPath
            return
        }
    }

    if (@($Progress.readingDone) -notcontains $passage.id) {
        $Progress.readingDone = @($Progress.readingDone) + @($passage.id)
    }
    Add-Session -Progress $Progress -Type "reading" -Track $Track -Count $answered -Correct $correct
    Save-Progress -Progress $Progress -Path $DataPath
    Write-Host "document check complete  matched=$correct/$answered"
    [void](Read-QuickAction -Prompt "continue:" -AllowEnter)
}

function Show-Status {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [string]$Track,
        [switch]$Covert
    )
    if ([string]::IsNullOrWhiteSpace($Track)) { $Track = $Progress.activeTrack }
    $todayCount = Get-TodayReviewCount -Progress $Progress
    if ($null -eq $todayCount) { $todayCount = 0 }
    $reviewedIds = @($Progress.reviewState.PSObject.Properties | ForEach-Object { $_.Name })
    $trackWords = @(Get-TrackWords -Track $Track)
    $learned = @($trackWords | Where-Object { $reviewedIds -contains $_.id }).Count
    $availability = Get-WordAvailability -Progress $Progress -Track $Track
    $accuracy = 0
    if ([int]$Progress.totalReviews -gt 0) {
        $accuracy = [Math]::Round(([int]$Progress.correctAnswers * 100.0) / [int]$Progress.totalReviews)
    }
    if ($Covert) {
        Write-Host "LOCAL WORKSPACE / ACTIVITY"
        Write-Host "------------------------------------------------------------"
        Write-Host ("context       {0}" -f (Get-CovertTrackLabel $Track))
        Write-Host ("today         {0}/{1} records" -f $todayCount, $Progress.dailyGoal)
        Write-Host ("index         referenced {0}/{1}" -f $learned, $trackWords.Count)
        Write-Host ("queue         pending {0} / available {1}" -f $availability.due, $availability.new)
        Write-Host ("checks        {0} total / {1}% matched" -f $Progress.totalReviews, $accuracy)
        Write-Host ("documents     {0} completed" -f @($Progress.readingDone).Count)
        return
    }
    Write-Host "WORKNOTE STATUS"
    Write-Host "------------------------------------------------------------"
    Write-Host ("路线      {0}" -f (Get-TrackLabel $Track))
    Write-Host ("今日      {0}/{1} 个单词" -f $todayCount, $Progress.dailyGoal)
    Write-Host ("词库      已接触 {0}/{1}，到期 {2}，新词 {3}" -f $learned, $trackWords.Count, $availability.due, $availability.new)
    Write-Host ("累计      {0} 次复习，正确率 {1}%" -f $Progress.totalReviews, $accuracy)
    Write-Host ("阅读      完成 {0} 篇" -f @($Progress.readingDone).Count)
}

function Show-Tracks {
    $metadata = Get-OpenDataMetadata
    Write-Host "可用学习路线："
    foreach ($key in @("ielts", "toeic", "business")) {
        $wordCount = @(Get-TrackWords -Track $key).Count
        Write-Host ("  {0,-10} {1,-12} {2} 词" -f $key, (Get-TrackLabel $key), $wordCount)
    }
    if ($null -ne $metadata) {
        Write-Host ""
        Write-Host ("  公共阅读库   {0} 个段落 / {1} 道题" -f $metadata.readings.passages, $metadata.readings.questions)
        Write-Host ("  完整词典     {0} 个词条（可用 lookup 查询）" -f $metadata.ecdictEntries)
    }
}

function Get-DictionaryEntry {
    param([Parameter(Mandatory = $true)][string]$Word)
    if (-not (Test-Path -LiteralPath $script:DictionaryPath)) { return $null }
    $query = $Word.Trim()
    if ([string]::IsNullOrWhiteSpace($query)) { return $null }
    $headers = @("word", "phonetic", "definition", "translation", "pos", "collins", "oxford", "tag", "bnc", "frq", "exchange", "detail", "audio")
    if ($null -eq ("WorkNoteDictionaryReader" -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Text;

public static class WorkNoteDictionaryReader
{
    private static string FirstCsvField(string line)
    {
        if (String.IsNullOrEmpty(line)) return String.Empty;
        if (line[0] != '"')
        {
            int comma = line.IndexOf(',');
            return comma < 0 ? line : line.Substring(0, comma);
        }

        StringBuilder result = new StringBuilder();
        for (int index = 1; index < line.Length; index++)
        {
            if (line[index] == '"')
            {
                if (index + 1 < line.Length && line[index + 1] == '"')
                {
                    result.Append('"');
                    index++;
                    continue;
                }
                break;
            }
            result.Append(line[index]);
        }
        return result.ToString();
    }

    public static string FindLine(string path, string query)
    {
        using (StreamReader reader = new StreamReader(path, Encoding.UTF8, true, 65536))
        {
            reader.ReadLine();
            string line;
            while ((line = reader.ReadLine()) != null)
            {
                if (String.Equals(FirstCsvField(line), query, StringComparison.OrdinalIgnoreCase))
                    return line;
            }
        }
        return null;
    }
}
'@
    }
    $line = [WorkNoteDictionaryReader]::FindLine($script:DictionaryPath, $query)
    if ($null -ne $line) { return $line | ConvertFrom-Csv -Header $headers }
    return $null
}

function Show-DictionaryEntry {
    param([Parameter(Mandatory = $true)][string]$Word)
    Write-Host "Loading local index..."
    $entry = Get-DictionaryEntry -Word $Word
    if ($null -eq $entry) {
        Write-Host "No record found for '$Word'."
        return
    }
    $definition = ([string]$entry.definition).Replace("\n", "; ").Replace("\r", " ")
    $translation = ([string]$entry.translation).Replace("\n", "; ").Replace("\r", " ")
    $exchange = ([string]$entry.exchange).Replace("/", "  ")
    Write-Host ""
    Write-Host "key      $($entry.word)"
    if (-not [string]::IsNullOrWhiteSpace([string]$entry.phonetic)) { Write-Host "meta     /$($entry.phonetic.Trim('/'))/" }
    if (-not [string]::IsNullOrWhiteSpace($translation)) { Write-Host "value    $translation" }
    if (-not [string]::IsNullOrWhiteSpace($definition)) { Write-Host "detail   $definition" }
    if (-not [string]::IsNullOrWhiteSpace($exchange)) { Write-Host "forms    $exchange" }
    $ranks = @()
    if (-not [string]::IsNullOrWhiteSpace([string]$entry.bnc)) { $ranks += "BNC $($entry.bnc)" }
    if (-not [string]::IsNullOrWhiteSpace([string]$entry.frq)) { $ranks += "现代语料 $($entry.frq)" }
    if ($ranks.Count -gt 0) { Write-Host "rank     $($ranks -join ' / ')" }
}

function Show-Help {
    Write-Host "worknote - 低调的命令行英语学习工具"
    Write-Host ""
    Write-Host "用法："
    Write-Host "  worknote.cmd                    进入交互菜单"
    Write-Host "  worknote.cmd study ielts 5      学习 5 个雅思词汇"
    Write-Host "  worknote.cmd review ielts 10    只复习 10 个到期词汇"
    Write-Host "  worknote.cmd reading toeic      做一篇托业阅读"
    Write-Host "  worknote.cmd lookup mitigate     查询完整离线词典"
    Write-Host "  worknote.cmd status             查看进度"
    Write-Host "  worknote.cmd tracks             查看学习路线"
    Write-Host ""
    Write-Host "交互时按 F12 可无回车切换掩护页；在掩护页再次按 F12 恢复。"
    Write-Host "默认 90 秒无操作自动隐藏；设置 WORKNOTE_AUTO_HIDE_SECONDS=0 可关闭。"
    Write-Host "可设置 WORKNOTE_DATA 环境变量改变进度文件位置。"
}

function Select-TrackInteractive {
    param([string]$Current)
    Write-Host "LOCAL WORKSPACE / DATASETS"
    Write-Host "------------------------------------------------------------"
    Write-Host "[1] academic-docs"
    Write-Host "[2] client-ops"
    Write-Host "[3] corporate-materials"
    Write-Host ""
    $answer = Read-QuickAction -Prompt "select [current: $(Get-CovertTrackLabel $Current)]:" -ValidKeys @("1", "2", "3") -AllowEnter
    if ($answer -eq "__quit__") { return $Current }
    if ([string]::IsNullOrWhiteSpace($answer) -or $answer -eq "__resume__") { return $Current }
    try { return Resolve-Track -Track $answer -Fallback $Current }
    catch {
        Write-Host $_.Exception.Message -ForegroundColor Yellow
        return $Current
    }
}

function Start-InteractiveMenu {
    param(
        [Parameter(Mandatory = $true)]$Progress,
        [Parameter(Mandatory = $true)][string]$DataPath
    )

    while ($true) {
        if ($script:ExitRequested) { return }
        Clear-WorkNoteScreen
        $todayCount = Get-TodayReviewCount -Progress $Progress
        if ($null -eq $todayCount) { $todayCount = 0 }
        Write-Host "LOCAL WORKSPACE / INDEX"
        Write-Host "------------------------------------------------------------"
        Write-Host "context: $(Get-CovertTrackLabel $Progress.activeTrack)    today: $todayCount/$($Progress.dailyGoal)"
        Write-Host ""
        Write-Host "  1  Review due records"
        Write-Host "  2  Add new records"
        Write-Host "  3  Inspect document"
        Write-Host "  4  Activity summary"
        Write-Host "  5  Change dataset"
        Write-Host "  6  Find entry"
        Write-Host ""
        Write-Host "  q  Close"
        Write-Host "------------------------------------------------------------"
        $choice = Read-QuickAction -Prompt ">" -ValidKeys @("1", "2", "3", "4", "5", "6")
        if ($choice -eq "__quit__") { return }
        if ($choice -eq "__resume__") { continue }
        switch ($choice.Trim().ToLowerInvariant()) {
            "1" { Start-WordStudy -Progress $Progress -DataPath $DataPath -Track $Progress.activeTrack -Count 5 -Mode review }
            "review" { Start-WordStudy -Progress $Progress -DataPath $DataPath -Track $Progress.activeTrack -Count 5 -Mode review }
            "2" { Start-WordStudy -Progress $Progress -DataPath $DataPath -Track $Progress.activeTrack -Count 5 -Mode new }
            "words" { Start-WordStudy -Progress $Progress -DataPath $DataPath -Track $Progress.activeTrack -Count 5 -Mode new }
            "3" { Start-ReadingStudy -Progress $Progress -DataPath $DataPath -Track $Progress.activeTrack }
            "read" { Start-ReadingStudy -Progress $Progress -DataPath $DataPath -Track $Progress.activeTrack }
            "4" {
                Clear-WorkNoteScreen
                Show-Status -Progress $Progress -Covert
                [void](Read-QuickAction -Prompt "continue:" -AllowEnter)
            }
            "5" {
                Clear-WorkNoteScreen
                $Progress.activeTrack = Select-TrackInteractive -Current $Progress.activeTrack
                Save-Progress -Progress $Progress -Path $DataPath
            }
            "6" {
                $word = Read-StudyInput "find"
                if ($word -eq "__quit__") { return }
                if ($word -ne "__resume__" -and -not [string]::IsNullOrWhiteSpace($word)) {
                    Clear-WorkNoteScreen
                    Show-DictionaryEntry -Word $word
                    [void](Read-QuickAction -Prompt "continue:" -AllowEnter)
                }
            }
            default { }
        }
    }
}

function Start-WorkNote {
    [CmdletBinding()]
    param(
        [string]$Command = "interactive",
        [string]$Track,
        [int]$Count = 5,
        [string]$DataPath
    )

    $script:ExitRequested = $false
    try {
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
        [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
        $windowTitle = $env:WORKNOTE_WINDOW_TITLE
        if ([string]::IsNullOrWhiteSpace($windowTitle)) { $windowTitle = "Windows PowerShell" }
        [Console]::Title = $windowTitle
    }
    catch { }

    $themeState = Enable-WorkspaceTheme
    try {
        if ([string]::IsNullOrWhiteSpace($DataPath)) { $DataPath = Get-DefaultDataPath }
        if ($Command -eq "help") { Show-Help; return }
        if ($Command -eq "tracks") { Show-Tracks; return }
        if ($Command -eq "lookup") {
            if ([string]::IsNullOrWhiteSpace($Track)) { throw "请提供要查询的英文单词，例如：workspace.cmd lookup mitigate" }
            Show-DictionaryEntry -Word $Track
            return
        }

        $progress = Read-Progress -Path $DataPath
        $resolvedTrack = Resolve-Track -Track $Track -Fallback $progress.activeTrack
        if (-not [string]::IsNullOrWhiteSpace($Track)) {
            $progress.activeTrack = $resolvedTrack
            Save-Progress -Progress $progress -Path $DataPath
        }

        switch ($Command) {
            "interactive" { Start-InteractiveMenu -Progress $progress -DataPath $DataPath }
            "status" { Show-Status -Progress $progress -Track $resolvedTrack -Covert }
            "study" { Start-WordStudy -Progress $progress -DataPath $DataPath -Track $resolvedTrack -Count $Count }
            "review" { Start-WordStudy -Progress $progress -DataPath $DataPath -Track $resolvedTrack -Count $Count -Mode review }
            "reading" { Start-ReadingStudy -Progress $progress -DataPath $DataPath -Track $resolvedTrack }
            default { Show-Help }
        }
    }
    finally {
        Restore-WorkspaceTheme -State $themeState
    }
}

Export-ModuleMember -Function Start-WorkNote, New-Progress, Read-Progress, Save-Progress, Resolve-Track, Get-CovertTrackLabel, Get-AutoHideSeconds, Get-Catalog, Get-TrackWords, Get-OpenDataMetadata, Get-WordQueue, Update-ReviewState, Get-DictionaryEntry, Get-RandomLargeReading
