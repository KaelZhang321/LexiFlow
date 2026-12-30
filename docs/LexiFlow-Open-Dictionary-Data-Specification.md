# LexiFlow Open Dictionary Data Specification

Version: 1.0  
Applies to: LexiFlow 1.0.x (macOS 15+), dictionary schema v2  
Builder: `DictionaryBuilder/` (Python 3.11+, build-time only, never shipped in app runtime)

本文档定义 LexiFlow 词库的数据来源、许可边界、字段映射、构建流程、质量门禁和发布规范。目标是把词库建设成 **多来源、可替换、可离线、可审计** 的数据体系，而不是绑定单一“免费词典”。

---

## 1. 设计原则

1. **分层解耦**：基础词义、双语释义、英英/词形/词源、语义关系、发音、例句、搭配、词根词缀、媒体资源分别来自最合适的数据源，进入统一数据库但保留来源与许可字段。
2. **来源可追踪**：每条数据可回溯到 `source_licenses` / `dictionary_sources`；每条外部资源记录官方 URL 与许可，不隐藏出处。
3. **离线优先**：构建产物是单个只读 `dictionary.sqlite`，App 运行时零网络依赖；`AVSpeechSynthesizer` 兜底音频。
4. **许可先行**：免费下载 ≠ 可免费商用。每次构建自动运行 `license_audit`；未通过审计的源不得标记为 bundled。
5. **构建与运行分离**：Python ETL 仅在开发/发布机运行；App 只读取 SQLite 与 manifest。
6. **内容与用户数据隔离**：词典库只读；用户收藏、语境、FSRS 复习记录存于独立 `user_data.sqlite`（`vocab_items` = user_words，`review_logs` = learning_records 的持久化实现），不做双写。
7. **真实标注**：系统 TTS 不标为“真人发音”；AI 生成内容（后续阶段）必须标注为 AI 生成，不冒充词典释义。

---

## 2. 数据源清单

完整注册表：`DictionaryBuilder/sources/source_registry.json`。构建时同步写入 `source_licenses` 表与 `Resources/THIRD_PARTY_NOTICES.md`。

| id | 名称 | 用途 | 许可 | 状态 | 本地化 |
| --- | --- | --- | --- | --- | --- |
| `ecdict-mini` | ECDICT（精简） | 英汉基础释义、音标、词频、词形、考试标签 | MIT（仓库标注；原始汇编版权需商业发布前复核） | bundled | 是 |
| `tatoeba-cmn` | Tatoeba 中英例句 | 双语例句、搭配语料 | CC BY 2.0 FR（文本；音频另审） | bundled | 是 |
| `wordnet` | Princeton WordNet 3.1 | 同义词、反义词、语义关系 | WordNet License | bundled | 是 |
| `cmudict` | CMU Pronouncing Dictionary | 美式音素（ARPAbet）、IPA 辅助、音节数 | BSD-2-Clause 式 | bundled（仅文本音素，无音频） | 是 |
| `cc-cedict` | CC-CEDICT | 中→英反向查询（language=zh 独立词条） | CC BY-SA 4.0 | bundled | 是 |
| `kaikki-wiktionary` | Kaikki / Wiktionary | 英英释义、词源、词形、例句、真人音频（逐条核许可） | CC BY-SA 4.0 / GFDL | optional（JSONL 约 3.4GB，需裁剪或按需导入） | 否 |
| `oewn` | Open English WordNet 2026 | 现代同义/反义关系与缺失英文释义补充 | CC BY 4.0 | bundled | 是 |
| `ipa-dict` | ipa-dict (en_US / en_UK) | 英式 IPA 与缺失美式音标 | MIT | bundled | 是 |
| `freedict` | FreeDict | 多语种双语补充 | 每词典独立（常见 GPL，需读 TEI Header 逐本核验） | planned | 否 |
| `common-voice` | Mozilla Common Voice | 开源语音语料（需筛选对齐，非现成词典发音） | CC0（遵守数据集使用条件） | planned | 否 |
| `macos-speech` | macOS AVSpeechSynthesizer | 英美单词/句子朗读兜底 | Apple 系统框架（不随包分发音频） | system | 系统内置 |

**外部内容（视频/新闻/课程）**：YouTube、TED、BBC Learning English、VOA Learning English 等只记录官方 URL/标题/来源等公开元信息（`media_resources` 表，`is_external=1`），不抓取、不下载、不重新分发受版权保护的内容；需要内嵌播放时仅使用平台官方嵌入能力与授权接口。

**搭配语料说明**：当前搭配提取自 Tatoeba 英文例句的相邻二元组（过滤停用词、仅保留已知词），覆盖率受语料规模限制；后续可接入更大开放语料，但必须逐源核许可并标注 `collocations.source`。

---

## 3. 数据库结构（schema v2）

产物：`Resources/dictionary.sqlite`（只读打开；App 内通过 `DictionaryStore` 访问）。  
为兼容既有 App，保留 legacy 表（`dictionary_sources`、`dictionary_entries`、`word_forms`、`word_relations`、`example_sentences`、`collocations`），同时新增规范化的数据模块表。

### 3.1 新模型表

| 表 | 作用 | 关键字段 |
| --- | --- | --- |
| `words` | 单词主表（来自 ECDICT-mini，与 legacy `dictionary_entries.id` 对齐） | id、word、normalized_word、language、phonetic_us/uk、exchange_raw、collins_level、oxford_3000、bnc_rank、frq_rank、exam_tags、source_id |
| `definitions` | 按词性/义项拆分的释义 | word_id、word、pos、definition_zh、definition_en、definition_order、source_id |
| `pronunciations` | 音标/音素/发音元数据 | word、normalized_word、accent(`us`/`generic`)、ipa、arpabet、syllables、source_id、source_name、is_human、is_synthetic、notes |
| `etymologies` | 词源/构词说明（Kaikki 导入后填充） | word、normalized_word、etymology、source_name、source_id、confidence |
| `morphemes` | 人工校验词根词缀库 | affix、type(`prefix`/`suffix`/`root`)、meaning、chinese、examples(JSON数组)、source、confidence、notes |
| `word_relations`（legacy 兼容） | 同义/反义/相关词 | entry_id、relation_type、related_word、source_id |
| `examples` / `example_sentences` | 双语例句 | word/entry_word、en、zh、source、license |
| `collocations` | 常见搭配与频次 | entry_word、phrase、frequency、source |
| `media_resources` | 视频/音频/文章外部元信息 | word、kind、title、provider、url、license、attribution、is_external、notes |
| `source_licenses` | 来源与许可审计表 | source_id、source_name、source_url、license_name、attribution、share_alike、commercial_use、redistribution_allowed、version、downloaded_at、notes |
| `dictionary_fts` | FTS5 全文搜索（外部内容表，指向 `dictionary_entries`） | word、definition_zh、definition_en |

### 3.2 用户数据（`user_data.sqlite`，schema v2）

| 需求表名 | LexiFlow 实际表 | 说明 |
| --- | --- | --- |
| `user_words` | `vocab_items` + `vocab_contexts` + `saved_sentences` | 生词、语境快照、收藏句子；单库 WAL，与词典只读库隔离 |
| `learning_records` | `fsrs_cards` + `review_logs` + `lookup_logs` | 复习状态、评分日志、查词历史 |

不将用户数据写入 `dictionary.sqlite`，避免词库更新覆盖学习资产。

### 3.3 当前构建统计（2026-12-30，builder 2.1.0）

- `dictionary_entries` / `words`：46,505（英文；ECDICT rank≤32000 扩充 + 音标/关系增强）
- `definitions`：133,735
- `word_forms`：37,783
- `word_relations`（WordNet 3.1 + OEWN 2026：synonym/antonym/hypernym/hyponym/similar/derived）：192,812
- `example_sentences`：27,995；`examples`（Tatoeba + Kaikki）：110,316
- `collocations`（POS 分组双语搭配，基于 Tatoeba/Kaikki 例句与 ECDICT 释义合成）：18,000
- `pronunciations`（CMUdict US + ipa-dict en_UK/en_US + ECDICT fallback）：65,821
- `etymologies`（Kaikki，完整无截断）：34,979
- `morphemes`：174（36 前缀 + 38 后缀 + 100 词根，人工整理）
- `source_licenses`：11（8 bundled + 2 planned + 1 system）
- `media_resources`：0（外部资源仅存官方链接元信息）
- `dictionary_fts`：46,505
- 单词配图：`Resources/word_images.json`（Unicode CLDR，4,326 词）
- CC-CEDICT 独立扩展包：`Resources/packs/cc-cedict.jsonl.gz`（121,902 条中→英词条；CC BY-SA 4.0）
- 校验：`validate_database` → `ok=True, issues=0`

---

## 4. 构建流程与命令

```text
DictionaryBuilder/
├── sources/
│   ├── source_registry.json          # 数据源注册表（许可/归属/版本/是否打包）
│   └── morphemes/affixes.json        # 174 条人工词根词缀
├── parsers/                          # ecdict / cmudict / wordnet / tatoeba / morphemes / kaikki(待接入)
├── normalizers/word.py               # 规范化、exchange 解析、ARPAbet→IPA、音节
├── validators/validate.py            # 表完整性/阈值/FTS 校验
├── license_audit/audit.py            # 许可字段完整性审计
├── build_database.py                 # 唯一构建入口
└── .cache/                           # 下载缓存（gitignore）
```

构建命令（仓库根目录）：

```bash
python3 DictionaryBuilder/build_database.py
# 可选参数：--out Resources/dictionary.sqlite --manifest Resources/dictionary_manifest.json
#           --notices Resources/THIRD_PARTY_NOTICES.md --limit-rank 30000 --quiet
```

流程：

1. **获取**：优先复用 `Tools/etl/.cache` 既有文件（ECDICT CSV、Tatoeba cmn.txt、WordNet 3.1 dict），缺失才下载到 `DictionaryBuilder/.cache`；CMUdict 首次下载并保存 LICENSE。
2. **解析**：
   - ECDICT：按 `oxford=1` / 考试标签 / bnc或frq ≤ 30000 / 短词 筛选；解析 `exchange` 生成词形；按词性拆出 `definitions`。
   - WordNet：解析 `data.noun/verb/adj/adv`，为已知词生成 synonym/antonym 关系。
   - Tatoeba：生成最多 3 条/词的双语例句与 6 条/词搭配。
   - CMUdict：解析 ARPAbet、转写 IPA、统计音节数。
   - 词根词缀：读取人工审校 `affixes.json`。
3. **合并入库**：在单事务中写入 legacy 表 + 新模型表 + `source_licenses`；`words.id = dictionary_entries.id`；填充 FTS5。
4. **质量检查**：`validate_database` 检查 `PRAGMA integrity_check`、必需表存在、行数阈值、空词条、缺释义、FTS 可用性（查询 `efficient*`）与许可字段；`audit_registry` 检查必需源与许可完整性。
5. **收尾**：`ANALYZE`、`VACUUM`；写 `Resources/dictionary_manifest.json`（构建时间、schema、size、sha256、counts、sources、audit、validation）；写 `Resources/THIRD_PARTY_NOTICES.md`；复制 CMUdict 许可到 `Resources/Licenses/`。

**确定性/可复现**：输入源固定 URL 与缓存文件，构建时间与 sha256 写入 manifest；升级源时更新 `source_registry.json` 的 version 并记录 manifest。

---

## 5. 质量门禁（构建失败条件）

`validate_database` 阈值（当前）：

| 检查 | 门槛 |
| --- | --- |
| `dictionary_entries` / `words` | ≥ 30,000 |
| `definitions` | ≥ 30,000 |
| `pronunciations` | ≥ 30,000 |
| `morphemes` | ≥ 100 |
| `example_sentences` | ≥ 5,000 |
| `source_licenses` | ≥ 4 |
| FTS 行数 | == `dictionary_entries` 行数 |
| 空词条 | 0 |
| 全部无释义词条 | 0 |
| FTS 查询 `efficient*` | 返回 > 0 |
| `source_licenses` license/attribution | 非空 |
| `license_audit` | 必需源齐全、commercial_use/redistribution_allowed 为真、share_alike 有 notes |

任一失败 → 构建退出前在 manifest 记录 `validation.ok=false` 与 `issues`，发布流程必须阻断。

---

## 6. 词库更新包、版本与回滚（词库独立于 App 版本）

- **产物三件套**：`dictionary.sqlite` + `dictionary_manifest.json` + `THIRD_PARTY_NOTICES.md`（及 `Licenses/`）。
- **版本标识**：`manifest.schema_version`（数据库 schema）、`builder_version`、`database_sha256`、`generated_at`、各源 `version`。App 设置/词典中心可展示当前词库版本与来源。
- **发布方式**：
  1. 应用内更新（后续版本）：下载新词库包（zip 含三件套）→ 校验 `database_sha256` 与大小 → 临时目录打开 SQLite 校验 `PRAGMA integrity_check` 与 `user_version` 兼容 → 原子替换 `Resources` 外的可写词库位置（用户目录 `Application Support/LexiFlow/Dictionaries/<version>/`）→ 重启索引连接。
  2. 离线安装：将产物放入应用支持目录并更新 manifest 指针。
- **回滚**：保留上一版本词库目录与 manifest；验证失败或用户手动回滚时切换指针并重启 `DictionaryStore`。
- **App 兼容**：`compatibility.min_app_version`；legacy 表保持稳定列，新表只增不删；App 通过 `hasExamplesTable/hasCollocationsTable/...` 探测可选表，缺失时优雅降级。
- **增量更新**：当前为整库替换（SQLite 体积 ~52.5MB，压缩后更小）；后续可拆增量包，但必须保留全量离线包兜底。

---

## 7. 许可审计与合规

自动审计：`DictionaryBuilder/license_audit/audit.py` 输出写入 manifest 的 `license_audit` 并反映在 `THIRD_PARTY_NOTICES.md`。

| 来源 | 许可义务 | 处理 |
| --- | --- | --- |
| ECDICT | MIT（保留版权与许可文本）；原始汇编版权待商业前复核 | `Resources/Licenses/ECDICT-LICENSE.txt`；notes 标注风险 |
| Tatoeba | CC BY 2.0 FR：署名、注明是否修改 | 在“关于/许可”和词典中心展示署名；未导入音频 |
| Princeton WordNet | 保留版权声明与免责声明；不得用 Princeton 名义背书 | `THIRD_PARTY_NOTICES.md` + dictionary_sources attribution |
| CMUdict | BSD-2-Clause 式：保留版权与免责声明 | `Resources/Licenses/CMUdict-LICENSE.txt` |
| CC-CEDICT（规划） | CC BY-SA 4.0：署名 + 相同方式共享 | 独立扩展包/独立表，与用户数据分层；导入前法务确认 |
| Kaikki/Wiktionary（规划） | CC BY-SA 4.0 / GFDL：署名 + 相同方式共享 | 独立 pack；逐数据集核对；用户数据不混入 |
| FreeDict（规划） | 每本词典许可不同（可能 GPL） | 逐本读取 TEI Header 写入 registry + 审计；未核清不打包 |
| Common Voice（规划） | CC0 + 数据集使用条件 | 只做音频语料，不冒充词典发音 |
| macOS TTS | 系统 API，不打包音频 | `is_human=0`，UI 不标真人 |

**“代码许可 ≠ 数据许可”**：项目 LICENSE 只覆盖代码；每个数据源在 `source_registry.json` 中独立登记数据许可、归属、是否允许商业使用/再分发、是否 share_alike、版本与备注。

---

## 8. 字段映射摘要（源 → 表）

| 目标字段/表 | 来源 | 映射规则 |
| --- | --- | --- |
| `words.word / normalized_word` | ECDICT `word` | NFC + 空白折叠 + lower；去重 |
| `words.phonetic_us` | ECDICT `phonetic` | 源未区分英美，写入 `phonetic_us` 由 UI 仅展示单音标并明确系统朗读 |
| `definitions.definition_zh / pos` | ECDICT `translation` | 按行与词性前缀 `n./v./adj.` 解析；分号再拆义项 |
| `definitions.definition_en` | ECDICT `definition` | 英文释义行单独记录 |
| `words.exchange_raw` / `word_forms` | ECDICT `exchange` | `p/d/i/3/r/t/s` → 词形归并；`0:` → lemma 映射 |
| `word_relations` | WordNet 3.1 `data.*` | synset 内 lemma → synonym；`!` 指针 → antonym；仅保留已知词 |
| `pronunciations(us)` | CMUdict | ARPAbet→IPA、重音 1→ˈ/2→ˌ、音节计数；`is_human=0` |
| `pronunciations(generic)` | ECDICT `phonetic` | 原样音标，注明未区分口音 |
| `examples` / `example_sentences` | Tatoeba `cmn.txt` | 每词最多 3 条；保留来源与 CC BY 2.0 FR |
| `collocations` | Tatoeba | 二元组（停用词过滤、允许介词、partner 为已知词）top 6 |
| `morphemes` | `affixes.json` | 人工整理的 36 前缀 + 38 后缀 + 100 词根；`confidence=high/medium` |
| `etymologies` |（规划）Kaikki `etymology` | 逐词条导入，保留 source/confidence |
| `media_resources` | 外部平台 | 仅官方 URL/标题/提供方/许可/归属；`is_external=1` |

---

## 9. 分阶段路线

| 阶段 | 范围 | 状态 |
| --- | --- | --- |
| **MVP** | ECDICT 英汉基础、WordNet 同反义、CMUdict 美式音标、Tatoeba 例句/搭配、174 人工词根词缀、SQLite + FTS5、macOS TTS | 已完成 |
| **完整词典** | Kaikki/Wiktionary 英英释义+词源、FreeDict 双语补充、CC-CEDICT、OEWN 语义网络、更多人工词根/词频 | 表结构与许可注册已就绪，待导入 |
| **AI 学习增强** | AI 近义词辨析、语法分析、个性化例句、词汇难度与错词分析、视频字幕查词（仅授权/官方 API） | V2 规划；AI 内容需显式标记 |

后续导入原则：
- Kaikki/Wiktionary 数据放入独立 `pack` 表或独立数据库，标注 `source_licenses` 与 share_alike 义务，不与 LexiFlow 专有内容混淆。
- 新增数据源必须先更新 `source_registry.json` 并通过 `license_audit` 与 `validate` 才能进入发布构建。

---

## 10. 相关文件

- 词库构建入口：`DictionaryBuilder/build_database.py`
- 数据源注册表：`DictionaryBuilder/sources/source_registry.json`
- 词根词缀人工库：`DictionaryBuilder/sources/morphemes/affixes.json`
- 产物：`Resources/dictionary.sqlite`、`Resources/dictionary_manifest.json`、`Resources/THIRD_PARTY_NOTICES.md`、`Resources/Licenses/*`
- App 只读访问：`Sources/LexiFlowCore/DictionaryStore.swift`
- 设计与路线图：`LexiFlow-详细产品设计.md`、`README.md`
