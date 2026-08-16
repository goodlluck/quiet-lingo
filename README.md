# Quiet Lingo

Quiet Lingo is a discreet, offline English-learning tool that runs in a Windows terminal. It provides vocabulary review, reading comprehension, a full bilingual dictionary, and local progress tracking without requiring an account, a browser, or a package installation.

The project is designed primarily for Chinese-speaking English learners. The normal review screen uses English definitions and examples; Chinese meanings are available only on demand. Dictionary results and some source material include Simplified or Traditional Chinese.

## Highlights

- IELTS, TOEIC, and Business English study tracks
- Self-rated vocabulary review with phonetics, English definitions, and an example for every word
- Lightweight spaced review using `Retry`, `Defer`, `Accept`, and `Close` ratings
- Reading-comprehension practice based on the complete converted SQuAD 2.0 training set
- Full offline ECDICT lookup with 770,611 dictionary entries
- Daily activity, accuracy, review state, and completed-reading statistics
- A neutral terminal interface that resembles a local workspace utility
- `F12` instant cover screen and configurable automatic hiding after inactivity
- White background with black text by default, with an optional dark theme
- Progress stored only on the local computer; no analytics, account, or upload
- Compatible with Windows PowerShell 5.1; PowerShell 7 is optional

## Included content

Quiet Lingo ships with its generated libraries, so normal study and dictionary lookup work completely offline after cloning or downloading the repository.

| Content | Available items | Main source |
| --- | ---: | --- |
| IELTS vocabulary | 5,042 words | ECDICT, Open English WordNet, SQuAD, and curated starter entries |
| TOEIC vocabulary | 11,154 words | `toeic-vocab-tw` plus ECDICT metadata |
| Business English | 1,184 words | BWL1, BWL2, BEAWL, and ECDICT |
| Reading passages | 19,034 passages | SQuAD 2.0 |
| Reading questions | 129,572 questions | SQuAD 2.0, converted to multiple choice |
| Dictionary | 770,611 entries | ECDICT |

The repository is approximately 190 MiB because the complete source and generated datasets are included.

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1 or PowerShell 7
- Approximately 200 MiB of free disk space
- A terminal that supports interactive key input, such as Windows Terminal, PowerShell, or Command Prompt

No Python, Node.js, database, package manager, administrator permission, or network connection is required for normal use.

## Quick start

Clone the repository and enter its directory:

```powershell
git clone https://github.com/goodlluck/quiet-lingo.git
cd quiet-lingo
```

Start the interactive menu with the neutral launcher:

```bat
workspace.cmd
```

PowerShell users can also run:

```powershell
.\workspace.ps1
```

If the PowerShell execution policy blocks `.ps1` files, use `workspace.cmd`. The launcher bypasses the policy only for its own child process and does not change the computer's system policy.

## Command reference

Run a task directly when you do not want to open the menu:

| Command | Purpose |
| --- | --- |
| `workspace.cmd` | Open the interactive menu |
| `workspace.cmd study ielts 5` | Process 5 due-first IELTS words, then new words |
| `workspace.cmd study toeic 10` | Process 10 due-first TOEIC words, then new words |
| `workspace.cmd study business 5` | Process 5 due-first Business English words, then new words |
| `workspace.cmd review ielts 10` | Review up to 10 due IELTS words without adding new words |
| `workspace.cmd reading ielts` | Complete one reading exercise |
| `workspace.cmd lookup sustainable` | Search the full offline dictionary |
| `workspace.cmd status` | Show learning activity and progress |
| `workspace.cmd tracks` | List the available study tracks |
| `workspace.cmd help` | Show command-line help |

The vocabulary count can be from 1 to 50. `worknote.cmd` and `worknote.ps1` are retained as legacy launchers and provide the same features.

## Interactive controls

The main menu intentionally uses neutral labels:

| Menu label | Learning action |
| --- | --- |
| `Review due records` | Review only words whose next review time has arrived |
| `Add new records` | Learn only words that have not been seen before |
| `Inspect document` | Reading comprehension |
| `Activity summary` | Learning statistics |
| `Change dataset` | Change the study track |
| `Find entry` | Dictionary lookup |

The study tracks appear under neutral aliases in the interactive interface:

| Interface label | Study track |
| --- | --- |
| `academic-docs` | IELTS |
| `client-ops` | TOEIC |
| `corporate-materials` | Business English |

The following keys work while Quiet Lingo is waiting for input:

- Press `F12` to clear the screen immediately and display the cover page. Press `F12` again to restore the previous screen.
- Press `h` on a single-key selection screen as a fallback way to open the cover page.
- Press `q` or `Ctrl+Q` to save progress, clear the learning screen, and exit.
- Press `r` while answering a reading question to reopen the article, then press `Enter` to return to the same question.
- Leave the program idle for 90 seconds to activate the cover page automatically.

The vocabulary screen deliberately shows only `action>` instead of a visible answer menu:

| Key | Review action |
| --- | --- |
| `Enter` | Accept normal recall and continue |
| `R` | Retry the term soon |
| `D` | Defer it with a short interval |
| `C` | Close an easy record with a longer interval |
| `M` | Temporarily reveal the Chinese meaning for the current term |
| `?` | Temporarily show the keyboard help |

The former numeric keys remain as unadvertised compatibility shortcuts: `1` = retry, `2` = defer, `3` = accept, and `4` = close.

The cover feature reduces the chance that a casual observer recognizes the learning screen. It is not encryption, access control, or protection against workplace monitoring. Use the program in accordance with your organization's policies.

## Vocabulary review schedule

Every word is added to the review schedule after you rate it. The English definition and example are visible by default; press `M` only when you need the Chinese meaning.

| Action | Initial next review | Effect |
| --- | ---: | --- |
| `R` retry | About 10 minutes | Resets the successful repetition count |
| `D` defer | 1 day | Keeps the interval short and reduces the ease slightly |
| `Enter` accept | 1 day, then 3 days | Later successful reviews increase the interval gradually |
| `C` close | 3 days, then 7 days | Schedules an easy term less frequently |

From the interactive menu, choose `Review due records` to review due words without receiving new ones. Choose `Add new records` when you want to learn new vocabulary. The activity page shows `pending` for due reviews and `available` for unseen words.

For a direct terminal workflow, use `workspace.cmd review ielts 10`. The older `study` command remains compatible: it always places due reviews first and fills any remaining spaces with new words.

## Appearance and cover-page settings

Quiet Lingo uses a white background and black text by default. The original terminal colors are restored when the program exits. To use the terminal's existing dark colors instead:

```bat
set WORKNOTE_THEME=dark
workspace.cmd
```

Change the automatic cover delay to 45 seconds, or set it to `0` to disable automatic hiding:

```bat
set WORKNOTE_AUTO_HIDE_SECONDS=45
workspace.cmd
```

Use a real text file as the cover page and choose a neutral terminal title:

```bat
set WORKNOTE_COVER_FILE=C:\work\today.txt
set WORKNOTE_WINDOW_TITLE=Windows PowerShell
workspace.cmd
```

The custom cover file is read locally and is never copied into the project.

## Progress and privacy

The default progress file is outside the repository:

```text
%LOCALAPPDATA%\WorkNote\workspace-cache.json
```

It contains the active track, review schedule, session history, accuracy, and completed readings. Quiet Lingo makes no network request during normal use and does not transmit this file.

To store progress elsewhere:

```bat
set WORKNOTE_DATA=D:\private\quiet-lingo-progress.json
workspace.cmd
```

You can also pass an explicit file to the PowerShell launcher:

```powershell
.\workspace.ps1 status -DataPath D:\private\quiet-lingo-progress.json
```

Legacy `%LOCALAPPDATA%\WorkNote\progress.json` files are detected automatically. Common progress filenames, temporary files, test directories, and corrupted-progress backups are excluded by `.gitignore` so personal learning history is not committed accidentally.

## Environment variables

| Variable | Default | Description |
| --- | --- | --- |
| `WORKNOTE_DATA` | `%LOCALAPPDATA%\WorkNote\workspace-cache.json` | Custom progress-file path |
| `WORKNOTE_AUTO_HIDE_SECONDS` | `90` | Seconds before the cover page appears; `0` disables it |
| `WORKNOTE_COVER_FILE` | Built-in status page | Local text file displayed as the cover page |
| `WORKNOTE_WINDOW_TITLE` | `Windows PowerShell` | Terminal window title used while running |
| `WORKNOTE_THEME` | `light` | Set to `dark` to keep the terminal's existing colors |

Environment-variable examples above use Command Prompt syntax. In PowerShell, use `$env:NAME = "value"` instead.

## Data layout

```text
data/
├── licenses/                 Third-party license texts
├── readings/squad.jsonl     Random-access reading library
├── sources/ecdict.csv       Full bilingual dictionary
├── sources/english-wordnet-2025-json.zip  Open example-sentence source
├── sources/*.json           Original downloaded datasets
├── words/ielts.json         Generated IELTS vocabulary
├── words/toeic.json         Generated TOEIC vocabulary
├── words/business.json      Generated Business English vocabulary
└── metadata.json            Counts, source URLs, sizes, and SHA-256 hashes
```

The reading library uses newline-delimited JSON so the program can select a passage without loading the entire 55 MiB file into memory. Vocabulary libraries are loaded only when their track is selected. Missing ECDICT examples are filled first from Open English WordNet and SQuAD; rare unmatched entries receive a clearly generated definition-in-context sentence.

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for source attribution and license details.

## Rebuild or update the open datasets

The checked-in libraries are ready to use. Rebuilding them is optional and requires PowerShell 7 plus an internet connection:

```powershell
pwsh -NoProfile -File .\tools\import-open-data.ps1
```

To regenerate the converted files from sources that are already present in `data/sources`:

```powershell
pwsh -NoProfile -File .\tools\import-open-data.ps1 -SkipDownload
```

The importer downloads the declared public sources, verifies minimum file sizes, generates optimized word and reading libraries, and writes source hashes to `data/metadata.json`.

## Run the tests

PowerShell 7:

```powershell
pwsh -NoProfile -File .\tests\run-tests.ps1
```

Windows PowerShell 5.1:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\run-tests.ps1
```

Run a full record-by-record validation of the generated datasets:

```powershell
pwsh -NoProfile -File .\tests\validate-data.ps1
```

The normal suite checks catalog integrity, open-data metadata, dictionary lookup, reading questions, neutral interface labels, configurable auto-hide behavior, review scheduling, and progress serialization.

## Project structure

```text
content/catalog.json          Curated starter lessons
data/                         Source and generated open datasets
src/WorkNote.psm1             Application module
tests/run-tests.ps1           Functional test suite
tests/validate-data.ps1       Full dataset validator
tools/import-open-data.ps1    Dataset downloader and converter
workspace.cmd                 Recommended launcher
workspace.ps1                 PowerShell entry point
worknote.cmd / worknote.ps1   Legacy launchers
```

## Troubleshooting

**The `.ps1` file is blocked.** Use `workspace.cmd`, which starts a child PowerShell process without changing the machine-wide execution policy.

**Chinese characters are unreadable.** Use a modern terminal with a font that contains CJK characters. Windows Terminal with its default UTF-8-capable configuration is recommended.

**`F12` does not open the cover page.** Another terminal or system utility may intercept that key. Use `h` on a single-key input screen, or rely on the automatic timeout.

**A data file is missing or damaged.** Run the importer with PowerShell 7, then run `tests/validate-data.ps1`.

**Dictionary lookup is slower than expected.** The full ECDICT CSV is searched locally. The first lookup of a large file can be slower on a hard disk or when antivirus software scans the file.

**The light theme is ignored.** Some terminal hosts do not honor PowerShell `RawUI` colors. The program will continue safely using the host's current colors.

## Data licenses

The application code and third-party learning data are separate works. Dataset licenses include MIT, Creative Commons Attribution-ShareAlike 4.0, and CC0 1.0. Converted datasets retain the applicable upstream terms. Review [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) before redistributing modified data.
