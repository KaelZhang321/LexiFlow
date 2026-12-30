# LexiFlow Third-Party Data Notices

Generated at: 2026-12-30T08:05:21Z  
Builder: 2.1.0  
License audit: bundled=['ecdict-mini', 'tatoeba-cmn', 'wordnet', 'cmudict', 'ipa-dict', 'cc-cedict', 'kaikki-wiktionary', 'oewn'] planned=['freedict', 'common-voice', 'macos-speech'] issues=0

本文档汇总 LexiFlow 离线词典数据库所使用的开放数据来源与许可信息。
CC BY-SA / GFDL 来源的数据与 LexiFlow 自有用户数据分层存储；详情见
`docs/LexiFlow-Open-Dictionary-Data-Specification.md`。

## ECDICT (精简版) (`ecdict-mini`)

- 来源：https://github.com/skywind3000/ECDICT
- 许可：MIT
- 版本：2026.01
- 随应用打包：是
- 商业使用：允许；再分发：允许；相同方式共享：否
- 署名：ECDICT — Copyright (c) skywind3000, licensed under the MIT License. https://github.com/skywind3000/ECDICT
- 备注：仓库代码为 MIT；词条数据来源需发布前复核。用于英汉基础释义、音标、词频、词形。

## Tatoeba 中英例句 (`tatoeba-cmn`)

- 来源：https://tatoeba.org
- 许可：CC BY 2.0 FR
- 版本：2026-12
- 随应用打包：是
- 商业使用：允许；再分发：允许；相同方式共享：否
- 署名：Tatoeba sentences — CC BY 2.0 France, https://tatoeba.org (including contributions mirrored from tatoeba.org #user)
- 备注：仅文本例句；音频许可单独审核，未随包分发音频。

## Princeton WordNet 3.1 (`wordnet`)

- 来源：https://wordnet.princeton.edu/
- 许可：WordNet License
- 版本：3.1
- 随应用打包：是
- 商业使用：允许；再分发：允许；相同方式共享：否
- 署名：Princeton WordNet 3.1 — Copyright © 2011 Princeton University. Licensed under the WordNet License. https://wordnet.princeton.edu/
- 备注：同义词、反义词等语义关系；保留版权与免责声明，不得用 Princeton 名义背书。

## CMU Pronouncing Dictionary (`cmudict`)

- 来源：https://github.com/cmusphinx/cmudict
- 许可：BSD-2-Clause
- 版本：0.7b
- 随应用打包：是
- 商业使用：允许；再分发：允许；相同方式共享：否
- 署名：CMU Pronouncing Dictionary — Copyright (C) 1993-2015 Carnegie Mellon University. All rights reserved. Licensed under a BSD-2-Clause style license.
- 备注：美式英语 ARPAbet 音素及重音，转换为 IPA 作为美式音标辅助；非英式发音。

## ipa-dict (en_US / en_UK) (`ipa-dict`)

- 来源：https://github.com/open-dict-data/ipa-dict
- 许可：MIT
- 版本：2026-12
- 随应用打包：是
- 商业使用：允许；再分发：允许；相同方式共享：否
- 署名：ipa-dict — Copyright (c) 2016 dohliam, MIT License, https://github.com/open-dict-data/ipa-dict
- 备注：补充英式（UK）IPA 音标与缺失的美式音标；保留 MIT 许可与版权声明。

## CC-CEDICT (`cc-cedict`)

- 来源：https://www.mdbg.net/chinese/dictionary?page=cc-cedict
- 许可：CC BY-SA 4.0
- 版本：2026-12
- 随应用打包：是
- 商业使用：允许；再分发：允许；相同方式共享：是
- 署名：CC-CEDICT — © MDBG, licensed under CC BY-SA 4.0
- 备注：中→英反向查询词库；以独立扩展包 `Resources/packs/cc-cedict.jsonl.gz` 分发（未合入主 `dictionary.sqlite`），修改版数据按 CC BY-SA 4.0 相同方式共享；保留 MDBG/CEDICT 署名。

## Kaikki / Wiktionary (English) (`kaikki-wiktionary`)

- 来源：https://kaikki.org/dictionary/English/
- 许可：CC BY-SA 4.0 AND GFDL
- 版本：2026-12
- 随应用打包：是
- 商业使用：允许；再分发：允许；相同方式共享：是
- 署名：Wiktionary contributors — CC BY-SA 4.0 / GFDL; extracted by Kaikki.org (Wiktextract)
- 备注：English Wiktionary examples + etymology subset imported via Kaikki.org Wiktextract JSONL (CC BY-SA 4.0 / GFDL; attribution preserved).

## Open English WordNet 2026 (`oewn`)

- 来源：https://github.com/globalwordnet/english-wordnet
- 许可：CC BY 4.0
- 版本：2026
- 随应用打包：是
- 商业使用：允许；再分发：允许；相同方式共享：否
- 署名：Open English WordNet 2026 contributors — CC BY 4.0, https://github.com/globalwordnet/english-wordnet
- 备注：补充现代同义/反义语义关系与缺失的英文释义（仅对已知英文词条）；保留 CC BY 4.0 署名。

## FreeDict (`freedict`)

- 来源：https://freedict.org/
- 许可：Per-dictionary (many GPL)
- 版本：planned
- 随应用打包：否（规划 / 外部）
- 商业使用：允许；再分发：允许；相同方式共享：是
- 署名：FreeDict dictionaries — see per-dictionary TEI header for license and attribution
- 备注：逐个词典审核 TEI Header；GPL 词典需评估与闭源 App 的分发边界。

## Mozilla Common Voice (`common-voice`)

- 来源：https://commonvoice.mozilla.org/
- 许可：CC0 1.0
- 版本：planned
- 随应用打包：否（规划 / 外部）
- 商业使用：允许；再分发：允许；相同方式共享：否
- 署名：Mozilla Common Voice — CC0 1.0 dataset
- 备注：语音语料需筛选对齐，不是现成单词发音词典。

## macOS AVSpeechSynthesizer (`macos-speech`)

- 来源：https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer
- 许可：Apple System Framework
- 版本：system
- 随应用打包：否（规划 / 外部）
- 商业使用：允许；再分发：未确认；相同方式共享：否
- 署名：System TTS — AVSpeechSynthesizer (en-US / en-GB)
- 备注：离线兜底朗读；界面明确为系统合成语音，不标注为真人发音。

## 数据分层声明

- ECDICT（精简扩充至 rank≤40000）：46505 条英文词条（英汉释义、音标、词频、词形、考试标签）
- CC-CEDICT：中→英反向查询独立扩展包 `Resources/packs/cc-cedict.jsonl.gz`（121,902 条；CC BY-SA 4.0 同协议共享改动数据）
- Tatoeba：27995 条中英例句；LexiFlow 搭配提取：21664 条 POS 分组双语搭配
- Princeton WordNet 3.1 + Open English WordNet 2026：192812 条同义/反义关系
- CMUdict + ipa-dict + ECDICT 音标：65821 条发音记录（含英式/美式 IPA，均非真人录音，朗读由系统 TTS 提供）
- Wiktionary/Kaikki：34979 条词源、110316 条例句补充
- 词根词缀：174 条（LexiFlow 人工整理 + Wiktionary 交叉校对，仅作现代构词提示）
- 媒体资源（media_resources）：外部视频仅提供官方链接与元信息，不下载不重分发。

## 许可合规提示

- ECDICT 仓库标注 MIT，但原始词条汇编版权需在商业发布前复核（见 registry notes）。
- Tatoeba 文本为 CC BY 2.0 FR，必须保留署名；音频许可需单独审核（当前未导入 Tatoeba 音频）。
- WordNet 使用 WordNet License，分发需保留版权声明与免责声明。
- CMUdict 使用 BSD-2-Clause 式许可，分发需保留版权与免责声明。
- ipa-dict 使用 MIT 许可，已保留版权与许可文本；CC-CEDICT 与 Kaikki/Wiktionary（CC BY-SA 4.0）须保留署名并处理相同方式共享义务；Open English WordNet 为 CC BY 4.0；FreeDict 各词典单独审核（可能为 GPL）。
