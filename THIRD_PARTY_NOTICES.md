# Third-party data notices

Quiet Lingo includes and adapts the following third-party learning datasets. Each dataset remains subject to its upstream license.

## ECDICT

- Project: <https://github.com/skywind3000/ECDICT>
- Used for: the full English-Chinese dictionary, IELTS tags, phonetics, definitions, and translations
- License: MIT License
- Local license copy: `data/licenses/ECDICT-MIT.txt`

## TOEIC Vocabulary (English-Traditional Chinese)

- Project: <https://huggingface.co/datasets/kknono668/toeic-vocab-tw>
- Used for: TOEIC vocabulary, score ranges, categories, and bilingual examples
- License: Creative Commons Attribution-ShareAlike 4.0 International
- Local license copy: `data/licenses/TOEIC-CC-BY-SA-4.0.txt`
- Adaptation: `data/words/toeic.json` is a converted version and remains under CC BY-SA 4.0

## Machine-readable Wordlists

- Project: <https://github.com/lpmi-13/machine_readable_wordlists>
- Used for: BWL1, BWL2, and BEAWL Business English word lists
- License: CC0 1.0 Universal
- Local license copy: `data/licenses/WORDLISTS-CC0-1.0.txt`

## Stanford Question Answering Dataset 2.0

- Project: <https://rajpurkar.github.io/SQuAD-explorer/>
- Used for: reading passages, questions, and answers
- License: Creative Commons Attribution-ShareAlike 4.0 International
- Local license copy: `data/licenses/CC-BY-SA-4.0-LEGALCODE.txt`
- Adaptation: `data/readings/squad.jsonl` preserves all convertible training questions and adds generated multiple-choice distractors; the adapted data remains under CC BY-SA 4.0
- Additional use: suitable SQuAD sentences are reused as vocabulary examples and retain the same license

## Open English WordNet 2025

- Project: <https://en-word.net/>
- Used for: example sentences for IELTS and Business English vocabulary
- License: Creative Commons Attribution 4.0 International, with the underlying Princeton WordNet terms preserved
- Local license copies: `data/licenses/OPEN-ENGLISH-WORDNET-CC-BY-4.0.md` and `data/licenses/OPEN-ENGLISH-WORDNET-WNDB.txt`
- Adaptation: matching examples are selected and embedded in the generated `data/words/*.json` libraries

## Redistribution

When redistributing the included or modified datasets, preserve the applicable attribution, license notices, and share-alike terms. Consult the local license texts and upstream projects for the complete terms.
