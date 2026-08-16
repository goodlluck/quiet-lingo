[CmdletBinding()]
param(
    [switch]$SkipDownload
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version 2.0

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw "The importer requires PowerShell 7. The generated library remains compatible with Windows PowerShell 5.1."
}

$root = Split-Path -Parent $PSScriptRoot
$dataRoot = Join-Path $root "data"
$sourceRoot = Join-Path $dataRoot "sources"
$wordRoot = Join-Path $dataRoot "words"
$readingRoot = Join-Path $dataRoot "readings"
$licenseRoot = Join-Path $dataRoot "licenses"

foreach ($directory in @($dataRoot, $sourceRoot, $wordRoot, $readingRoot, $licenseRoot)) {
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
}

$sources = @(
    [PSCustomObject]@{
        Name = "ECDICT"
        Uri = "https://raw.githubusercontent.com/skywind3000/ECDICT/master/ecdict.csv"
        Path = Join-Path $sourceRoot "ecdict.csv"
        MinimumBytes = 10000000
    },
    [PSCustomObject]@{
        Name = "TOEIC vocabulary"
        Uri = "https://huggingface.co/datasets/kknono668/toeic-vocab-tw/resolve/main/data/toeic_vocabulary.json"
        Path = Join-Path $sourceRoot "toeic_vocabulary.json"
        MinimumBytes = 10000000
    },
    [PSCustomObject]@{
        Name = "SQuAD 2.0"
        Uri = "https://rajpurkar.github.io/SQuAD-explorer/dataset/train-v2.0.json"
        Path = Join-Path $sourceRoot "squad-train-v2.0.json"
        MinimumBytes = 10000000
    },
    [PSCustomObject]@{
        Name = "Business Word List 1"
        Uri = "https://raw.githubusercontent.com/lpmi-13/machine_readable_wordlists/master/Discipline-Specific/BWL1/BWL1.json"
        Path = Join-Path $sourceRoot "BWL1.json"
        MinimumBytes = 1000
    },
    [PSCustomObject]@{
        Name = "Business Word List 2"
        Uri = "https://raw.githubusercontent.com/lpmi-13/machine_readable_wordlists/master/Discipline-Specific/BWL2/BWL2.json"
        Path = Join-Path $sourceRoot "BWL2.json"
        MinimumBytes = 1000
    },
    [PSCustomObject]@{
        Name = "Business English Academic Word List"
        Uri = "https://raw.githubusercontent.com/lpmi-13/machine_readable_wordlists/master/Discipline-Specific/BEAWL/BEAWL.json"
        Path = Join-Path $sourceRoot "BEAWL.json"
        MinimumBytes = 1000
    },
    [PSCustomObject]@{
        Name = "Open English WordNet 2025"
        Uri = "https://en-word.net/downloads/english-wordnet-2025-json.zip"
        Path = Join-Path $sourceRoot "english-wordnet-2025-json.zip"
        MinimumBytes = 5000000
    },
    [PSCustomObject]@{
        Name = "ECDICT license"
        Uri = "https://raw.githubusercontent.com/skywind3000/ECDICT/master/LICENSE"
        Path = Join-Path $licenseRoot "ECDICT-MIT.txt"
        MinimumBytes = 500
    },
    [PSCustomObject]@{
        Name = "TOEIC dataset license"
        Uri = "https://huggingface.co/datasets/kknono668/toeic-vocab-tw/raw/main/LICENSE"
        Path = Join-Path $licenseRoot "TOEIC-CC-BY-SA-4.0.txt"
        MinimumBytes = 500
    },
    [PSCustomObject]@{
        Name = "CC BY-SA 4.0 legal code"
        Uri = "https://creativecommons.org/licenses/by-sa/4.0/legalcode.txt"
        Path = Join-Path $licenseRoot "CC-BY-SA-4.0-LEGALCODE.txt"
        MinimumBytes = 5000
    },
    [PSCustomObject]@{
        Name = "Machine-readable wordlists license"
        Uri = "https://raw.githubusercontent.com/lpmi-13/machine_readable_wordlists/master/LICENSE"
        Path = Join-Path $licenseRoot "WORDLISTS-CC0-1.0.txt"
        MinimumBytes = 500
    },
    [PSCustomObject]@{
        Name = "Open English WordNet license"
        Uri = "https://raw.githubusercontent.com/globalwordnet/english-wordnet/main/LICENSE.md"
        Path = Join-Path $licenseRoot "OPEN-ENGLISH-WORDNET-CC-BY-4.0.md"
        MinimumBytes = 5000
    },
    [PSCustomObject]@{
        Name = "Princeton WordNet license"
        Uri = "https://raw.githubusercontent.com/globalwordnet/english-wordnet/main/WNDB_License.txt"
        Path = Join-Path $licenseRoot "OPEN-ENGLISH-WORDNET-WNDB.txt"
        MinimumBytes = 1000
    }
)

function Receive-SourceFile {
    param([Parameter(Mandatory = $true)]$Source)

    if ($SkipDownload -and (Test-Path -LiteralPath $Source.Path)) { return }
    if (Test-Path -LiteralPath $Source.Path) {
        $existing = Get-Item -LiteralPath $Source.Path
        if ($existing.Length -ge $Source.MinimumBytes) {
            Write-Host "Using cached $($Source.Name): $($existing.Length) bytes"
            return
        }
    }

    Write-Host "Downloading $($Source.Name)..."
    $temporary = "$($Source.Path).download"
    if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
    $oldProgressPreference = $ProgressPreference
    $ProgressPreference = "SilentlyContinue"
    try {
        Invoke-WebRequest -Uri $Source.Uri -OutFile $temporary -MaximumRetryCount 3 -RetryIntervalSec 2
    }
    finally {
        $ProgressPreference = $oldProgressPreference
    }
    $downloaded = Get-Item -LiteralPath $temporary
    if ($downloaded.Length -lt $Source.MinimumBytes) {
        throw "$($Source.Name) download is unexpectedly small: $($downloaded.Length) bytes"
    }
    Move-Item -LiteralPath $temporary -Destination $Source.Path -Force
}

foreach ($source in $sources) { Receive-SourceFile -Source $source }

function Read-JsonFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json -Depth 100
}

function Write-JsonFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Value,
        [int]$Depth = 10
    )
    $json = $Value | ConvertTo-Json -Depth $Depth -Compress
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $json, $encoding)
}

function Normalize-Text {
    param($Value)
    if ($null -eq $Value) { return "" }
    return ([string]$Value).Replace("\r", " ").Replace("\n", "; ").Trim()
}

function Get-ObjectPropertyNames {
    param($Value)
    if ($null -eq $Value) { return @() }
    return @($Value.PSObject.Properties | ForEach-Object { $_.Name })
}

function Get-ExampleMatchPattern {
    param([Parameter(Mandatory = $true)][string]$Word)

    $normalized = $Word.Trim().ToLowerInvariant().Replace("_", " ")
    $escaped = [regex]::Escape($normalized)
    if ($normalized -notmatch "^[a-z]+$") {
        return "(?i)(?<![A-Za-z])$escaped(?![A-Za-z])"
    }
    if ($normalized.EndsWith("e") -and $normalized.Length -gt 2) {
        $stem = [regex]::Escape($normalized.Substring(0, $normalized.Length - 1))
        return "(?i)(?<![A-Za-z])(?:$escaped|$stem(?:ed|ing))(?![A-Za-z])"
    }
    if ($normalized.EndsWith("y") -and $normalized.Length -gt 2) {
        $stem = [regex]::Escape($normalized.Substring(0, $normalized.Length - 1))
        return "(?i)(?<![A-Za-z])(?:$escaped(?:s|ed|ing)?|$stem(?:ies|ied))(?![A-Za-z])"
    }
    return "(?i)(?<![A-Za-z])$escaped(?:s|es|ed|ing)?(?![A-Za-z])"
}

function Add-OpenEnglishWordNetExamples {
    param(
        [Parameter(Mandatory = $true)]$Targets,
        [Parameter(Mandatory = $true)]$Examples,
        [Parameter(Mandatory = $true)][string]$ArchivePath
    )

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        foreach ($zipEntry in $archive.Entries | Where-Object { $_.FullName -match "^(noun|verb|adj|adv)\..+\.json$" }) {
            $reader = New-Object System.IO.StreamReader($zipEntry.Open())
            try { $synsets = $reader.ReadToEnd() | ConvertFrom-Json -AsHashtable -Depth 20 }
            finally { $reader.Dispose() }

            foreach ($synset in $synsets.Values) {
                if (-not $synset.ContainsKey("example") -or -not $synset.ContainsKey("members")) { continue }
                foreach ($sentenceValue in @($synset["example"])) {
                    $sentence = Normalize-Text $sentenceValue
                    if ($sentence.Length -lt 5 -or $sentence.Length -gt 240) { continue }
                    foreach ($memberValue in @($synset["members"])) {
                        $member = ([string]$memberValue).Trim().ToLowerInvariant().Replace("_", " ")
                        if (-not $Targets.Contains($member) -or $Examples.ContainsKey($member)) { continue }
                        if ([regex]::IsMatch($sentence, (Get-ExampleMatchPattern -Word $member))) {
                            $Examples[$member] = [PSCustomObject]@{
                                text = $sentence
                                source = "Open English WordNet 2025"
                            }
                        }
                    }
                }
            }
        }
    }
    finally { $archive.Dispose() }
}

function Add-SquadExamples {
    param(
        [Parameter(Mandatory = $true)]$Targets,
        [Parameter(Mandatory = $true)]$Examples,
        [Parameter(Mandatory = $true)]$Squad
    )

    foreach ($article in @($Squad.data)) {
        foreach ($paragraph in @($article.paragraphs)) {
            foreach ($sentenceValue in @(([string]$paragraph.context) -split "(?<=[.!?])\s+")) {
                $sentence = $sentenceValue.Trim()
                if ($sentence.Length -lt 25 -or $sentence.Length -gt 240) { continue }
                $seenTokens = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
                foreach ($match in [regex]::Matches($sentence, "[A-Za-z]+")) {
                    $token = $match.Value.ToLowerInvariant()
                    if (-not $seenTokens.Add($token)) { continue }
                    $candidates = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
                    [void]$candidates.Add($token)
                    if ($token.EndsWith("ing") -and $token.Length -gt 5) {
                        $stem = $token.Substring(0, $token.Length - 3)
                        [void]$candidates.Add($stem)
                        [void]$candidates.Add($stem + "e")
                        if ($stem.Length -gt 2 -and $stem[$stem.Length - 1] -eq $stem[$stem.Length - 2]) {
                            [void]$candidates.Add($stem.Substring(0, $stem.Length - 1))
                        }
                    }
                    elseif ($token.EndsWith("ied") -or $token.EndsWith("ies")) {
                        [void]$candidates.Add($token.Substring(0, $token.Length - 3) + "y")
                    }
                    elseif ($token.EndsWith("ed") -and $token.Length -gt 4) {
                        $stem = $token.Substring(0, $token.Length - 2)
                        [void]$candidates.Add($stem)
                        [void]$candidates.Add($stem + "e")
                    }
                    elseif ($token.EndsWith("es") -and $token.Length -gt 4) {
                        [void]$candidates.Add($token.Substring(0, $token.Length - 2))
                        [void]$candidates.Add($token.Substring(0, $token.Length - 1))
                    }
                    elseif ($token.EndsWith("s") -and $token.Length -gt 3) {
                        [void]$candidates.Add($token.Substring(0, $token.Length - 1))
                    }

                    foreach ($candidate in $candidates) {
                        if (-not $Targets.Contains($candidate)) { continue }
                        $replaceShortWordNetExample = $false
                        if ($Examples.ContainsKey($candidate) -and $Examples[$candidate].source -eq "Open English WordNet 2025") {
                            $replaceShortWordNetExample = @($Examples[$candidate].text -split "\s+").Count -lt 4
                        }
                        if (-not $Examples.ContainsKey($candidate) -or $replaceShortWordNetExample) {
                            $Examples[$candidate] = [PSCustomObject]@{
                                text = $sentence
                                source = "SQuAD 2.0"
                            }
                        }
                    }
                }
            }
        }
    }
}

function Get-DefinitionExample {
    param([Parameter(Mandatory = $true)]$Word)

    $rawDefinition = Normalize-Text $Word.definition
    if ([string]::IsNullOrWhiteSpace($rawDefinition)) { $rawDefinition = Normalize-Text $Word.meaning }
    $partOfSpeech = $rawDefinition
    $definition = [regex]::Replace($rawDefinition, "^(?:n|v|vi|vt|a|adj|ad|adv)\.?\s+", "", "IgnoreCase")
    $definition = ($definition -split ";\s*(?:n|v|vi|vt|a|adj|ad|adv)\.?\s+")[0].Trim().TrimEnd(".")
    if ($definition.Length -gt 180) { $definition = $definition.Substring(0, 177).TrimEnd() + "..." }
    $term = ([string]$Word.word).Replace('"', "'")
    if ($partOfSpeech -match "^(?:v|vi|vt)\.?\s") {
        $definition = [regex]::Replace($definition, "^to\s+", "", "IgnoreCase")
        return "To `"$term`" means to $definition."
    }
    if ($partOfSpeech -match "^(?:a|adj)\.?\s") {
        return "Something described as `"$term`" is $definition."
    }
    if ($partOfSpeech -match "^(?:ad|adv)\.?\s") {
        return "The word `"$term`" means $definition."
    }
    return "The term `"$term`" refers to $definition."
}

function Set-WordExamples {
    param(
        [Parameter(Mandatory = $true)]$Words,
        [Parameter(Mandatory = $true)]$Examples
    )

    foreach ($word in $Words) {
        $exampleSource = [string]$word.source
        if ([string]::IsNullOrWhiteSpace([string]$word.example)) {
            $key = ([string]$word.word).Trim().ToLowerInvariant()
            if ($Examples.ContainsKey($key)) {
                $word.example = $Examples[$key].text
                $exampleSource = $Examples[$key].source
            }
            else {
                $word.example = Get-DefinitionExample -Word $word
                $exampleSource = "Generated from the ECDICT definition"
            }
        }
        if ($null -eq $word.PSObject.Properties["exampleSource"]) {
            $word | Add-Member -NotePropertyName exampleSource -NotePropertyValue $exampleSource
        }
        else { $word.exampleSource = $exampleSource }
    }
}

Write-Host "Reading TOEIC and business word lists..."
$toeicSource = @(Read-JsonFile (Join-Path $sourceRoot "toeic_vocabulary.json"))
$toeicByWord = @{}
foreach ($entry in $toeicSource) {
    $key = ([string]$entry.english_word).Trim().ToLowerInvariant()
    if (-not [string]::IsNullOrWhiteSpace($key) -and -not $toeicByWord.ContainsKey($key)) {
        $toeicByWord[$key] = $entry
    }
}

$businessSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$bwl1 = Read-JsonFile (Join-Path $sourceRoot "BWL1.json")
foreach ($name in Get-ObjectPropertyNames $bwl1.words) { [void]$businessSet.Add($name) }
foreach ($name in Get-ObjectPropertyNames $bwl1.abbreviations) { [void]$businessSet.Add($name) }

$bwl2 = Read-JsonFile (Join-Path $sourceRoot "BWL2.json")
foreach ($band in $bwl2.PSObject.Properties) {
    foreach ($name in Get-ObjectPropertyNames $band.Value) { [void]$businessSet.Add($name) }
}

$beawl = Read-JsonFile (Join-Path $sourceRoot "BEAWL.json")
foreach ($sublist in $beawl.PSObject.Properties) {
    foreach ($name in @($sublist.Value)) { [void]$businessSet.Add([string]$name) }
}

$neededDictionaryWords = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($key in $toeicByWord.Keys) { [void]$neededDictionaryWords.Add($key) }
foreach ($key in $businessSet) { [void]$neededDictionaryWords.Add($key) }

Write-Host "Extracting IELTS entries and dictionary metadata from ECDICT..."
$dictionaryMatches = @{}
$ieltsWords = New-Object System.Collections.Generic.List[object]
$seenIelts = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$ecdictCount = 0

Import-Csv -LiteralPath (Join-Path $sourceRoot "ecdict.csv") -Encoding UTF8 | ForEach-Object {
    $ecdictCount += 1
    $word = ([string]$_.word).Trim()
    if ([string]::IsNullOrWhiteSpace($word)) { return }
    $key = $word.ToLowerInvariant()

    if ($neededDictionaryWords.Contains($key) -and -not $dictionaryMatches.ContainsKey($key)) {
        $dictionaryMatches[$key] = $_
    }

    $tags = " " + ([string]$_.tag).ToLowerInvariant() + " "
    if ($tags -notmatch "\sielts\s") { return }
    if (-not $seenIelts.Add($key)) { return }
    if ($word.Length -gt 60 -or $word -notmatch "^[A-Za-z][A-Za-z .'-]*$") { return }
    $meaning = Normalize-Text $_.translation
    $definition = Normalize-Text $_.definition
    if ([string]::IsNullOrWhiteSpace($meaning) -and [string]::IsNullOrWhiteSpace($definition)) { return }

    $ieltsWords.Add([PSCustomObject]@{
        id = "ielts:$key"
        track = "ielts"
        word = $word
        phonetic = Normalize-Text $_.phonetic
        meaning = if ([string]::IsNullOrWhiteSpace($meaning)) { $definition } else { $meaning }
        definition = $definition
        example = ""
        translation = ""
        category = "IELTS"
        level = ""
        source = "ECDICT"
    })
}

Write-Host "Building TOEIC learning library..."
$toeicWords = New-Object System.Collections.Generic.List[object]
$seenToeic = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($entry in $toeicSource) {
    $word = ([string]$entry.english_word).Trim()
    $key = $word.ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($word) -or -not $seenToeic.Add($key)) { continue }
    $dictionary = if ($dictionaryMatches.ContainsKey($key)) { $dictionaryMatches[$key] } else { $null }
    $exampleEnglish = ""
    $exampleChinese = ""
    if (@($entry.examples).Count -gt 0) {
        $exampleEnglish = Normalize-Text $entry.examples[0].english
        $exampleChinese = Normalize-Text $entry.examples[0].chinese
    }
    $definition = if ($null -ne $dictionary) { Normalize-Text $dictionary.definition } else { "" }
    $dictionaryMeaning = if ($null -ne $dictionary) { Normalize-Text $dictionary.translation } else { "" }
    $sourceMeaning = Normalize-Text $entry.chinese_definition
    $toeicWords.Add([PSCustomObject]@{
        id = "toeic:$key"
        track = "toeic"
        word = $word
        phonetic = if ($null -ne $dictionary) { Normalize-Text $dictionary.phonetic } else { "" }
        meaning = if (-not [string]::IsNullOrWhiteSpace($dictionaryMeaning)) { $dictionaryMeaning } else { $sourceMeaning }
        definition = $definition
        example = $exampleEnglish
        translation = $exampleChinese
        category = Normalize-Text $entry.category
        level = Normalize-Text $entry.toeic_score_range
        source = "toeic-vocab-tw"
    })
}

Write-Host "Building focused business-English library..."
$businessWords = New-Object System.Collections.Generic.List[object]
foreach ($word in @($businessSet | Sort-Object)) {
    $key = $word.Trim().ToLowerInvariant()
    $dictionary = if ($dictionaryMatches.ContainsKey($key)) { $dictionaryMatches[$key] } else { $null }
    $toeic = if ($toeicByWord.ContainsKey($key)) { $toeicByWord[$key] } else { $null }
    if ($null -eq $dictionary -and $null -eq $toeic) { continue }

    $exampleEnglish = ""
    $exampleChinese = ""
    if ($null -ne $toeic -and @($toeic.examples).Count -gt 0) {
        $exampleEnglish = Normalize-Text $toeic.examples[0].english
        $exampleChinese = Normalize-Text $toeic.examples[0].chinese
    }
    $meaning = if ($null -ne $dictionary) { Normalize-Text $dictionary.translation } else { Normalize-Text $toeic.chinese_definition }
    $businessWords.Add([PSCustomObject]@{
        id = "business:$key"
        track = "business"
        word = $word
        phonetic = if ($null -ne $dictionary) { Normalize-Text $dictionary.phonetic } else { "" }
        meaning = $meaning
        definition = if ($null -ne $dictionary) { Normalize-Text $dictionary.definition } else { "" }
        example = $exampleEnglish
        translation = $exampleChinese
        category = "Business English"
        level = ""
        source = "machine_readable_wordlists"
    })
}

Write-Host "Loading SQuAD and adding example sentences..."
$squad = Read-JsonFile (Join-Path $sourceRoot "squad-train-v2.0.json")
$exampleTargets = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($word in @($ieltsWords.ToArray()) + @($businessWords.ToArray())) {
    if ([string]::IsNullOrWhiteSpace([string]$word.example)) { [void]$exampleTargets.Add(([string]$word.word).Trim()) }
}
$exampleMap = @{}
Add-OpenEnglishWordNetExamples -Targets $exampleTargets -Examples $exampleMap -ArchivePath (Join-Path $sourceRoot "english-wordnet-2025-json.zip")
Add-SquadExamples -Targets $exampleTargets -Examples $exampleMap -Squad $squad
Set-WordExamples -Words $ieltsWords.ToArray() -Examples $exampleMap
Set-WordExamples -Words $toeicWords.ToArray() -Examples $exampleMap
Set-WordExamples -Words $businessWords.ToArray() -Examples $exampleMap

Write-JsonFile -Path (Join-Path $wordRoot "ielts.json") -Value ($ieltsWords.ToArray()) -Depth 5
Write-JsonFile -Path (Join-Path $wordRoot "toeic.json") -Value ($toeicWords.ToArray()) -Depth 5
Write-JsonFile -Path (Join-Path $wordRoot "business.json") -Value ($businessWords.ToArray()) -Depth 5

function Add-Candidate {
    param(
        [Parameter(Mandatory = $true)]$List,
        [Parameter(Mandatory = $true)]$Seen,
        $Value,
        [Parameter(Mandatory = $true)]$Excluded
    )
    if ($null -eq $Value) { return }
    $text = ([string]$Value).Trim()
    if ([string]::IsNullOrWhiteSpace($text) -or $text.Length -gt 120) { return }
    if ($Excluded.Contains($text)) { return }
    if ($Seen.Add($text)) { $List.Add($text) }
}

function Shuffle-List {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Items,
        [Parameter(Mandatory = $true)][System.Random]$Random
    )
    $copy = New-Object System.Collections.Generic.List[object]
    foreach ($item in $Items) { $copy.Add($item) }
    for ($i = $copy.Count - 1; $i -gt 0; $i--) {
        $j = $Random.Next(0, $i + 1)
        $temporary = $copy[$i]
        $copy[$i] = $copy[$j]
        $copy[$j] = $temporary
    }
    return $copy.ToArray()
}

Write-Host "Converting the complete SQuAD 2.0 training set..."
$readingPath = Join-Path $readingRoot "squad.jsonl"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$writer = New-Object System.IO.StreamWriter($readingPath, $false, $utf8)
$random = New-Object System.Random(20260815)
$passageCount = 0
$questionCount = 0
$unanswerableCount = 0
$articleIndex = 0

try {
    foreach ($article in @($squad.data)) {
        $articleIndex += 1
        $articleAnswers = New-Object System.Collections.Generic.List[string]
        foreach ($paragraph in @($article.paragraphs)) {
            foreach ($qa in @($paragraph.qas)) {
                if (-not [bool]$qa.is_impossible -and @($qa.answers).Count -gt 0) {
                    $answerText = ([string]$qa.answers[0].text).Trim()
                    if (-not [string]::IsNullOrWhiteSpace($answerText) -and $answerText.Length -le 120) {
                        $articleAnswers.Add($answerText)
                    }
                }
            }
        }

        $paragraphIndex = 0
        foreach ($paragraph in @($article.paragraphs)) {
            $paragraphIndex += 1
            $localAnswers = New-Object System.Collections.Generic.List[string]
            foreach ($qa in @($paragraph.qas)) {
                if (-not [bool]$qa.is_impossible -and @($qa.answers).Count -gt 0) {
                    $answerText = ([string]$qa.answers[0].text).Trim()
                    if (-not [string]::IsNullOrWhiteSpace($answerText) -and $answerText.Length -le 120) {
                        $localAnswers.Add($answerText)
                    }
                }
            }

            $convertedQuestions = New-Object System.Collections.Generic.List[object]
            foreach ($qa in @($paragraph.qas)) {
                $isImpossible = [bool]$qa.is_impossible
                if (-not $isImpossible -and @($qa.answers).Count -eq 0) { continue }
                $correct = if ($isImpossible) { "Not stated in the passage" } else { ([string]$qa.answers[0].text).Trim() }
                if ([string]::IsNullOrWhiteSpace($correct) -or $correct.Length -gt 120) { continue }

                $excluded = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
                [void]$excluded.Add($correct)
                foreach ($accepted in @($qa.answers)) { [void]$excluded.Add(([string]$accepted.text).Trim()) }
                $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
                $candidates = New-Object System.Collections.Generic.List[string]
                if (-not $isImpossible) {
                    Add-Candidate -List $candidates -Seen $seen -Value "Not stated in the passage" -Excluded $excluded
                }
                foreach ($candidate in (Shuffle-List -Items $localAnswers.ToArray() -Random $random)) {
                    Add-Candidate -List $candidates -Seen $seen -Value $candidate -Excluded $excluded
                    if ($candidates.Count -ge 3) { break }
                }
                if ($candidates.Count -lt 3) {
                    foreach ($candidate in (Shuffle-List -Items $articleAnswers.ToArray() -Random $random)) {
                        Add-Candidate -List $candidates -Seen $seen -Value $candidate -Excluded $excluded
                        if ($candidates.Count -ge 3) { break }
                    }
                }
                foreach ($fallback in @("A date not mentioned", "A person not identified", "A location outside the passage", "None of these details")) {
                    if ($candidates.Count -ge 3) { break }
                    Add-Candidate -List $candidates -Seen $seen -Value $fallback -Excluded $excluded
                }

                $options = @(Shuffle-List -Items @($correct, $candidates[0], $candidates[1], $candidates[2]) -Random $random)
                $answerIndex = [Array]::IndexOf($options, $correct)
                $convertedQuestions.Add([PSCustomObject]@{
                    id = [string]$qa.id
                    prompt = ([string]$qa.question).Trim()
                    options = $options
                    answer = $answerIndex
                    explanation = if ($isImpossible) { "The passage does not supply an answer to this question." } else { "The answer is stated in the passage: $correct" }
                    unanswerable = $isImpossible
                })
                $questionCount += 1
                if ($isImpossible) { $unanswerableCount += 1 }
            }

            if ($convertedQuestions.Count -eq 0) { continue }
            $passageCount += 1
            $reading = [PSCustomObject]@{
                id = "squad2-a$($articleIndex.ToString('0000'))-p$($paragraphIndex.ToString('000'))"
                track = "general"
                title = [string]$article.title
                text = ([string]$paragraph.context).Trim()
                source = "SQuAD 2.0"
                questions = $convertedQuestions.ToArray()
            }
            $writer.WriteLine(($reading | ConvertTo-Json -Depth 7 -Compress))
        }
    }
}
finally {
    $writer.Dispose()
}

$sourceMetadata = foreach ($source in $sources | Where-Object { Test-Path -LiteralPath $_.Path }) {
    $file = Get-Item -LiteralPath $source.Path
    [PSCustomObject]@{
        name = $source.Name
        url = $source.Uri
        file = $file.FullName.Substring($root.Length + 1).Replace("\", "/")
        bytes = $file.Length
        sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $file.FullName).Hash.ToLowerInvariant()
    }
}

$metadata = [PSCustomObject]@{
    generatedAt = [DateTime]::UtcNow.ToString("o")
    ecdictEntries = $ecdictCount
    words = [PSCustomObject]@{
        ielts = $ieltsWords.Count
        toeic = $toeicWords.Count
        business = $businessWords.Count
    }
    readings = [PSCustomObject]@{
        passages = $passageCount
        questions = $questionCount
        unanswerableQuestions = $unanswerableCount
    }
    sources = @($sourceMetadata)
}
Write-JsonFile -Path (Join-Path $dataRoot "metadata.json") -Value $metadata -Depth 6

Write-Host ""
Write-Host "Import complete."
Write-Host "ECDICT entries: $ecdictCount"
Write-Host "IELTS words: $($ieltsWords.Count)"
Write-Host "TOEIC words: $($toeicWords.Count)"
Write-Host "Business words: $($businessWords.Count)"
Write-Host "SQuAD passages: $passageCount"
Write-Host "SQuAD questions: $questionCount ($unanswerableCount unanswerable)"
