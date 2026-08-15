$ErrorActionPreference = "Stop"
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
$dataRoot = Join-Path $root "data"
$metadata = Get-Content -LiteralPath (Join-Path $dataRoot "metadata.json") -Raw -Encoding UTF8 | ConvertFrom-Json

function Assert-Data {
    param(
        [Parameter(Mandatory = $true)][bool]$Condition,
        [Parameter(Mandatory = $true)][string]$Message
    )
    if (-not $Condition) { throw $Message }
}

Write-Host "Validating word libraries..."
foreach ($track in @("ielts", "toeic", "business")) {
    $path = Join-Path (Join-Path $dataRoot "words") "$track.json"
    $items = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $expected = [int]$metadata.words.$track
    Assert-Data ($items.Count -eq $expected) "$track count mismatch: $($items.Count) != $expected"
    $ids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $words = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $items) {
        Assert-Data (-not [string]::IsNullOrWhiteSpace([string]$item.id)) "$track contains an empty ID"
        Assert-Data (-not [string]::IsNullOrWhiteSpace([string]$item.word)) "$track contains an empty word"
        Assert-Data (-not [string]::IsNullOrWhiteSpace([string]$item.meaning)) "$track contains an empty meaning: $($item.word)"
        Assert-Data ($ids.Add([string]$item.id)) "$track contains duplicate ID: $($item.id)"
        Assert-Data ($words.Add(([string]$item.word).Trim())) "$track contains duplicate word: $($item.word)"
    }
    Write-Host "  ${track}: $($items.Count) valid entries" -ForegroundColor Green
}

Write-Host "Validating every reading and question..."
$readingPath = Join-Path (Join-Path $dataRoot "readings") "squad.jsonl"
$reader = New-Object System.IO.StreamReader($readingPath, [Text.Encoding]::UTF8, $true)
$passageIds = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$questionIds = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$passageCount = 0
$questionCount = 0
$unanswerableCount = 0
try {
    while (($line = $reader.ReadLine()) -ne $null) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $reading = $line | ConvertFrom-Json
        $passageCount += 1
        Assert-Data ($passageIds.Add([string]$reading.id)) "Duplicate passage ID: $($reading.id)"
        Assert-Data (-not [string]::IsNullOrWhiteSpace([string]$reading.text)) "Empty passage: $($reading.id)"
        foreach ($question in $reading.questions) {
            $questionCount += 1
            Assert-Data ($questionIds.Add([string]$question.id)) "Duplicate question ID: $($question.id)"
            Assert-Data ($question.options.Count -eq 4) "Question does not have four options: $($question.id)"
            Assert-Data ([int]$question.answer -ge 0 -and [int]$question.answer -lt 4) "Invalid answer index: $($question.id)"
            $optionSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
            foreach ($option in $question.options) { [void]$optionSet.Add(([string]$option).Trim()) }
            Assert-Data ($optionSet.Count -eq 4) "Question has duplicate options: $($question.id)"
            if ([bool]$question.unanswerable) { $unanswerableCount += 1 }
        }
    }
}
finally {
    $reader.Dispose()
}

Assert-Data ($passageCount -eq [int]$metadata.readings.passages) "Passage count mismatch: $passageCount"
Assert-Data ($questionCount -eq [int]$metadata.readings.questions) "Question count mismatch: $questionCount"
Assert-Data ($unanswerableCount -eq [int]$metadata.readings.unanswerableQuestions) "Unanswerable count mismatch: $unanswerableCount"
Write-Host "  $passageCount passages / $questionCount questions / $unanswerableCount unanswerable" -ForegroundColor Green

Write-Host "Validating source checksums..."
foreach ($source in $metadata.sources) {
    $path = Join-Path $root ([string]$source.file).Replace("/", "\")
    Assert-Data (Test-Path -LiteralPath $path) "Missing source file: $($source.file)"
    $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    Assert-Data ($actual -eq [string]$source.sha256) "Checksum mismatch: $($source.file)"
}
Write-Host "  $(@($metadata.sources).Count) source files match metadata" -ForegroundColor Green
Write-Host ""
Write-Host "Open-data validation passed." -ForegroundColor Green
