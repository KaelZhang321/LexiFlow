<p align="center">
  <img src="website/assets/icon.png" alt="LexiFlow Logo" width="96" height="96">
</p>

# LexiFlow

**Understand words. Master language.**  
一款以翻译为入口、词汇积累为核心、长期语言能力提升为目标的 **原生 macOS 语言学习工作台**（v2.4.0）。

<p>
  <a href="https://KaelZhang321.github.io/LexiFlow/"><img alt="Website" src="https://img.shields.io/badge/Website-KaelZhang321.github.io%2FLexiFlow-6875E5"></a>
  <a href="https://github.com/KaelZhang321/LexiFlow/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/KaelZhang321/LexiFlow"></a>
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2015%2B-161826">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-F05138">
  <img alt="License" src="https://img.shields.io/badge/code%20license-MIT-1F9D7A">
</p>

🌐 **产品官网**: <https://KaelZhang321.github.io/LexiFlow/>  
⬇️ **下载最新版**: <https://github.com/KaelZhang321/LexiFlow/releases/latest>  
📚 **词库数据规范**: [docs/LexiFlow-Open-Dictionary-Data-Specification.md](docs/LexiFlow-Open-Dictionary-Data-Specification.md)

---

## 产品定位

LexiFlow 不只是“翻译 + 背单词”。它把真实阅读中遇到的内容连成闭环：

**翻译 → 理解 → 收藏 → 复习 → 掌握**

- 不离开当前应用就能查词：全局快捷键 `⌥D` 划词，浮窗显示专业词典详解。
- 查询单词不只是给中文释义：英美发音、词根词缀、常见搭配、同义词/反义词、词形变化、双语例句、语法与用法、离线单词微课一起呈现。
- 收藏时自动带入原句语境与来源；之后由 FSRS 间隔重复安排复习，让“查过的词”真正进入长期记忆。
- 原生 Swift + SwiftUI + AppKit，不使用 Electron / WebView；核心流程完全离线、无账号、无遥测。

## 核心功能

### 翻译与词典（v2.4.0 全面升级）
- **5 源聚合去重单词详解 + 本地离线兜底**：统一整合 **有道（中文释义/短语搭配/双语例句）+ FreeDict（英文权威释义）+ Google + Datamuse + Bing** 并标注每部分出处；无网或异常时自动无缝回退本地离线词库（ECDICT + WordNet 3.1 + OEWN 2026 + Tatoeba + Kaikki）。
- **多源句子翻译**：多词/句子/中译英支持 **Google / Baidu / 本机（Apple 离线）** 三源独立结果页，并可在设置中指定默认优先来源。
- **紧凑可调宽划词浮窗**：支持双击选词与鼠标拖拽划选整句自动弹出（支持浏览器）、弹出自动美式发音、英/美双音标、一键收藏并带原句语境、底部「详细」入口与「划译」开关、点击外部自动关闭。
- **视觉记忆卡**：具象词用矢量图标/按需 Wikimedia 实拍图（绝不静默联网），抽象词自动渲染反义光谱尺 / 词根积木 / 搭配星图。
- **剪贴板翻译 `⌥V` & 截图 OCR `⌥⇧D` & 文档翻译**：支持 PDF / TXT / Markdown / DOCX。
- **离线 AI 助手 & 今日 AI 总结**：内置 Qwen3-0.6B（llama.cpp Metal 离线推理）与 Kokoro CoreML 神经语音，支持 5 分钟空闲自动卸载释放内存；也可切换 Ollama / BYOK。
- **应用内备份与恢复 & 质量门禁**：支持一致性 SQLite 备份与校验恢复（自动保留最近 3 份恢复前快照）；内置 Golden Dataset 词典质量门禁与 72 项自动化测试。

### 学习系统
- **生词本**：搜索、筛选（学习/今日新增/待复习/已掌握/已归档）、标签、备注、语境快照（1 词 N 句不覆盖）、归档/删除、手动添加、CSV 导入导出、本地备份。
- **FSRS 间隔重复**：记忆稳定度/难度排程，默认保留率 0.90；每日新词 10 / 复习 30 可调；逻辑日 04:00 切换；查询频次加权提前复习。
- **五种模式**：闪卡、语境填空、拼写训练、听力辨词、口语跟读提示；菜单栏迷你复习（`⌥L`）与主窗口学习中心共享队列。
- **学习统计**：累计复习、连续天数、保留率估计、14 天复习柱状图、词汇量区间估算。
- **今日概览**：待复习、新词、生词总数、连续学习、最近收藏与快捷入口。

### 界面与体验
- 顶部极简导航：左上角用户菜单（今日概览 / 生词本 / 词典中心 / 学习统计 / 用户与许可证 / 引导），右上角“学习”“设置”；启动即进入翻译。
- Editorial + Modern Intelligence 品牌视觉：紫蓝色板（`#6875E5` / `#8871E8` / `#A68AEF`），浅色默认（`#F7F7FA`）、深色适配（`#151722`），默认窗口 1280×850。
- 菜单栏常驻助手、非激活 NSPanel 悬浮词卡、首次启动两步引导。
- 14 天全功能试用与离线 Ed25519 许可证（买断制；到期后已有数据可读、可复习、可导出）。

## 离线词典数据

构建产物：`Resources/dictionary.sqlite`（只读，schema v2）+ `Resources/dictionary_manifest.json` + `Resources/THIRD_PARTY_NOTICES.md`。

| 数据源 | 提供内容 | 许可 | 当前状态 |
| --- | --- | --- | --- |
| [ECDICT](https://github.com/skywind3000/ECDICT) | 英汉释义、音标、词频、词形、考试标签 | MIT | 已内置（rank≤32000 扩充），46,505 英文词条 |
| [CC-CEDICT](https://www.mdbg.net/chinese/dictionary?page=cc-cedict) | 中→英反向查询（拼音 + 英文释义） | CC BY-SA 4.0 | 独立压缩扩展包 `Resources/packs/cc-cedict.jsonl.gz`（121,902 条，避免主库超出 Git 限制） |
| [Tatoeba](https://tatoeba.org/) | 中英双语例句、搭配语料 | CC BY 2.0 FR | 已内置，27,995 例句 + 21,664 条 POS 分组双语搭配 |
| [Princeton WordNet 3.1](https://wordnet.princeton.edu/) | 同义词、反义词、语义关系 | WordNet License | 已内置，~84k 关系 |
| [Open English WordNet 2026](https://github.com/globalwordnet/english-wordnet) | 现代同义/反义关系与英文释义补充 | CC BY 4.0 | 已内置，~76k 关系 |
| [CMU Pronouncing Dictionary](https://github.com/cmusphinx/cmudict) | 美式音素、IPA、音节 | BSD-2-Clause | 已内置 |
| [ipa-dict](https://github.com/open-dict-data/ipa-dict) | 英式/美式 IPA 音标 | MIT | 已内置，英式音标与缺失美式补充 |
| [Kaikki / Wiktionary](https://kaikki.org/dictionary/English/) | 英文例句、词源 | CC BY-SA 4.0 / GFDL | 已内置，33,141 词源 + 80,097 例句 |
| macOS AVSpeechSynthesizer | 美式/英式朗读兜底（非真人录音） | 系统框架 | 系统内置 |
| FreeDict、Common Voice | 多语种双语补充、语音语料 | 逐源独立许可 | 数据结构与注册已就绪，规划导入 |

当前数据统计：**46,505** 词条 · **133,735** 结构化释义 · **192,812** 语义关系（同义/反义/上下位/相似/派生）· **110,316** 双语/词典例句 · **21,664** POS 分组双语搭配（覆盖 9,331 词） · **65,821** 发音记录 · **34,979** 完整词源（无截断）· **174** 词根词缀 · **11** 条来源许可登记 · CC-CEDICT 扩展包 **121,902** 条中→英词条。

> 词库构建由独立的 Python ETL（`DictionaryBuilder/`）完成，不进入 App 运行时；许可审计与质量校验是构建门禁。详见 [数据规范](docs/LexiFlow-Open-Dictionary-Data-Specification.md) 与 [THIRD_PARTY_NOTICES.md](Resources/THIRD_PARTY_NOTICES.md)。

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌥D` | 划词翻译（AX → 剪贴板回退 → 手动） |
| `⌥⇧D` | 截图 OCR 翻译 |
| `⌥V` | 翻译剪贴板 |
| `⌥B` | 打开生词本 |
| `⌥L` | 菜单栏迷你复习 |
| `⌘⇧F` | 主窗口搜索 |
| `⌘↩` | 翻译当前输入 |
| `Space` / `1`-`4` / `⌘Z` | 复习翻面 / 评分 / 撤销 |

## 技术栈

- **语言**：Swift 5 语言模式，Swift 6 严格并发习惯
- **UI**：SwiftUI + AppKit（NSPanel、NSStatusItem、NSWindow、NSVisualEffectView）
- **数据**：系统 SQLite3（WAL，词典只读 / 用户库可写分离）
- **翻译**：Apple Translation 框架（macOS 15+，设备端语言包）+ `.translationTask` 隐藏宿主队列
- **系统能力**：Accessibility（AXUIElement）、CoreGraphics 事件、Vision OCR、ScreenCaptureKit、PDFKit、AVSpeechSynthesizer、CryptoKit
- **构建**：SwiftPM 6 (`Package.swift`) + XcodeGen (`project.yml`)；非沙盒 + Hardened Runtime
- **词库 ETL**：Python 3.11+，仅构建期使用

## 目录结构

```text
.
├── Sources/
│   ├── LexiFlowCore/          # 纯逻辑与平台适配：模型、SQLite、词典、FSRS、文本清洗、抓取、翻译、OCR、文档抽取
│   └── LexiFlowApp/           # SwiftUI/AppKit 应用：App 生命周期、浮窗、菜单栏、翻译/学习/词典/统计/设置页面
├── Tests/LexiFlowCoreTests/   # 40 条核心单测（文本、FSRS、存储、导入导出、许可、词典、词根语法微课）
├── DictionaryBuilder/         # 离线词库构建工具（parsers/normalizers/validators/license_audit）
├── Tools/etl/                 # 早期 ETL 脚本与缓存（构建辅助）
├── Resources/                 # dictionary.sqlite、manifest、第三方声明、许可、xcstrings、PrivacyInfo
├── Config/                    # Info.plist 生成配置、entitlements
├── Scripts/                   # build-preview-dmg.sh、audit-privacy.py
├── docs/                      # 词库数据规范
├── website/                   # GitHub Pages 产品官网（index.html / styles.css / main.js）
├── LexiFlow-详细产品设计.md      # 详细产品设计（17 章）
└── 百度翻译桌面端-产品分析报告.md  # 竞品分析（REA）
```

## 开发与构建

环境：macOS 15+、Xcode 16+（含 Swift 5/6 工具链）、Python 3.11+、[XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
# 1. 运行核心测试
swift test

# 2. 生成 Xcode 工程并编译
USER=kael xcodegen generate
xcodebuild build -project LexiFlow.xcodeproj -scheme LexiFlow -configuration Debug \
  -destination 'platform=macOS,arch=arm64'

# 3. 重建离线词典（首次会下载 ECDICT/Tatoeba/WordNet/CMUdict 到缓存）
python3 DictionaryBuilder/build_database.py

# 4. 隐私审计
python3 Scripts/audit-privacy.py

# 5. 打包 Release DMG（本地签名）
KAELTALK_CODESIGN_IDENTITY="kaelShot Local Signing" ./Scripts/build-preview-dmg.sh
# 产物：build/LexiFlow-1.0.0.dmg 与 .sha256
```

### 隐私与安全
- 零分析 SDK、零遥测、零账号；核心查词/收藏/复习/导出完全离线。
- 剪贴板仅在用户热键触发时读取并恢复；禁止后台轮询；安全输入框与密码管理器硬阻止。
- 日志与诊断不包含查询文本、剪贴板、译文、API Key 或绝对主目录路径；`Scripts/audit-privacy.py` 作为发布门禁。
- Info.plist 不开 `NSAllowsArbitraryLoads`；仅声明辅助功能与屏幕录制中文用途说明；不请求麦克风/摄像头。
- 许可证采用离线 Ed25519 验签，不强制联网激活。

## 文档

- [产品需求文档（PRD · 完整版，基线 v1.8.3）](docs/LexiFlow-产品需求文档-PRD.md)
- [UI 与交互优化设计方案（v2.0 Design System）](docs/LexiFlow-UI交互优化设计方案.md)
- [详细产品设计](LexiFlow-详细产品设计.md)
- [词库数据规范](docs/LexiFlow-Open-Dictionary-Data-Specification.md)
- [第三方数据声明](Resources/THIRD_PARTY_NOTICES.md)
- [百度翻译桌面端产品分析报告](百度翻译桌面端-产品分析报告.md)

## 已知限制与路线

- 当前公开构建为 **本地签名（非 Apple 公证）**，首次打开可能需在“系统隐私与安全性”中放行。
- 仅提供 Apple Silicon（arm64）构建；macOS 15.0+。
- 例句/搭配来自 Tatoeba 语料，覆盖率有限；Kaikki/Wiktionary 英英释义与词源、FreeDict、CC-CEDICT、OEWN、Common Voice 尚未导入（表结构与许可注册已就绪）。
- 截图 OCR 首次使用需授予“屏幕录制”权限；翻译功能依赖系统已下载的对应语言包。
- 规划：AI BYOK 语境增强、长文/双栏阅读、更多训练模式、扩展词库包、可选 CloudKit 同步。

## 许可

- **源代码**：MIT（见 [LICENSE](LICENSE)）。
- **词典与语料数据**：遵循各来源许可，详见 [THIRD_PARTY_NOTICES.md](Resources/THIRD_PARTY_NOTICES.md) 与 `Resources/Licenses/`。第三方数据不适用 MIT 许可。

## v1.0.3 更新

- 新增「选择测试」学习模式（四选一，答错可重试），复习日志 schema 升级至 v3。
- 单词详解新增「词源与记忆」卡片（构词记忆公式、语境例句、联想提示）。
- 句子翻译结果新增「句子理解」卡片：重点词汇（可点击继续查词）、语法/句型结构提示、语气与长度说明。
- 学习中心新增「学习视频与拓展」卡片：仅提供 BBC Learning English、VOA Learning English、TED、YouTube 官方外链，不内嵌、不抓取第三方内容。

## 架构与工程质量优化（v1.0.4）

- **AppModel 分层**：将 800+ 行的 `AppModel` 拆分为 `AppModel+Translation.swift`、`AppModel+Vocabulary.swift`、`AppModel+Data.swift` 三个领域扩展文件，主文件保留生命周期、偏好与许可等核心状态，减少补丁叠补丁。
- **查询缓存**：`DictionaryStore`（actor）新增 `NSCache` 两级缓存——`outcomeCache`（300 条完整查询结果）与 `entryCache`（500 条词条），重复查词不重复访问 SQLite；缓存 key 规范化，超长文本不缓存。
- **清理死代码**：移除未使用的 `Theme` 设计 Token、`ReviewRating.symbolName`、`SQLiteConnection.lastInsertRowID`、`TranslationBridge.cancelAll`、`AppleTranslationService.prepareLanguagePack`、`GlobalHotKeyManager.unregister(id:)`、`KeychainStore.delete(account:)`、`AppPaths.backupsDirectory`、`UserStore` 备份/元数据等未接入方法，以及 `AppModel.restoreBackup` 占位实现。
- **零警告构建**：修复 `Preferences` 多余 `try`、`TextProcessing` `var→let`、`DictionaryStore.loadSources` actor 隔离问题，`swift build` 零 error / 零 warning。
- 门禁结果：`swift test` 40 tests 0 failures；`Scripts/audit-privacy.py` 通过（57 文件）。

## 项目评估与持续优化复盘

- 完整评估、风险清单与后续路线图见：[`docs/项目评估与持续优化复盘.md`](docs/项目评估与持续优化复盘.md)

## 系统测试
- 自动化冒烟测试：`./Scripts/system-functional-test.sh`（环境、单测/隐私审计、词库完整性与 FTS5、应用包结构与签名、用户库 v3、应用启动、DMG 校验，共 28 项检查）。
- 详细测试手册：`docs/LexiFlow-系统使用与功能测试脚本.md`（自动化脚本 + 手工功能用例矩阵 + 兼容性/性能/发布检查清单）。

## UI/UX 优化方案

- 竞品调研与 LexiFlow UI/UX 诊断及分阶段优化方案见 `docs/LexiFlow-UI-UX优化方案.md`。

## v1.1.0 UI/UX 优化

- 顶部栏重构：左侧品牌按钮 + 紧凑用户头像菜单（今日概览 / 学习统计 / 用户与许可证 / 重新查看引导），中间全局搜索（160ms 防抖词典候选、Enter 查询/翻译、⌘⇧F 聚焦），右侧一级导航 Pill（翻译 / 词典 / 生词本 / 学习，⌘1–⌘4）+ 设置齿轮。
- 翻译页：输入模式徽章（自动识别/单词/句子/段落）；空闲态展示最近查词 chips、最近翻译 3 条与快捷入口；单词查询时只展示词典工作台，机器翻译折叠为“查看机器翻译”，消除重复信息。
- 外观主题：新增“跟随系统 / 浅色 / 深色”，在设置 → 外观中切换，全局即时生效。
- 学习首页：单一主行动“继续今日学习 / 开始今日学习”（含今日待完成数量），模式选择与说明折叠进“更多训练”。
- 后端支持：`AppPreferences.appearance`、`UserStore.recentLookupQueries`、`AppModel+Search`（全局搜索/最近查词/主题映射）。

## v1.1.1 Bug 修复

- 修复翻译过程中切换历史记录或取消翻译后，`isTranslating` 可能残留导致界面一直显示“正在翻译”。
- 修复从历史记录恢复单词时未加载词典详解、恢复句子时未生成句子分析的问题。
- 修复最近查词列表在查词/收藏后未即时刷新的问题。
- 修复浮窗收藏在词库未就绪时 `isCollecting` 可能永久停留为加载态的问题，并增加收藏后的最近查词刷新。
- 学习会话 `start`/`rate` 增加并发保护与 `defer` 状态复位，`undo` 在忙碌时拒绝操作，避免快速点击导致的竞争。
- 浮窗句子翻译在任务取消/被新查询替换时通过 `defer` 保证加载态复位。
- 验证：swift test 40 通过；隐私审计通过；系统功能测试脚本 28 项全通过。

## v1.1.2 原文区高度可调

- 翻译页上方原文输入区默认缩小为窗口高度的 24%（原为 34%，最小 96pt、下方译文区最小 220pt）。
- 原文/译文之间新增可拖拽分隔条：上下拖动实时调整原文区高度，松手后按比例持久化到 `AppPreferences.translateSourceRatio`，下次启动自动恢复；双击分隔条重置为默认 24%。
- 拖拽期间高度限制在窗口高度的 15%–55%，避免原文或译文区域被完全压缩。


## v1.2.0 词库与词典体验增强

- 同义词/反义词 chip：英文后显示简洁中文释义（`DictionaryStore.glosses(for:)` 批量查询首义，~18 字）。
- 返回上一词：点击同义词/反义词/搭配跳转后，翻译页头部出现「返回上一词」按钮，可回到之前的查询（返回栈最多 12 条）。
- 例句扩充：例句来源升级为 Tatoeba 全量英汉语料（72,668 对中英句对），入库 27,774 条例句，覆盖 10,662 个词条（此前 12,123 条 / 5,617 词）；搭配同步提升到 28,957 条。
- 单词配图：`Resources/word_images.json`，来自 Unicode CLDR 英文 Emoji 标注（Unicode License v3），按精确关键词优先 + 词形变体扩展，覆盖 **4,326** 个词条（仅取象形 Emoji，系统 Emoji 字体渲染；抽象词无匹配则不显示）。
- 词库重建：`Resources/dictionary.sqlite` / `dictionary_manifest.json` / `THIRD_PARTY_NOTICES.md` 同步更新；点击同义词/反义词的中文释义随词条加载。

## v1.3.0 多来源例句引擎（Sprint 4）

- 接入 **Kaikki / Wiktionary** 英文词典例句与词源（CC BY-SA 4.0 / GFDL），从 3.4GB 英文 JSONL 中按现有 44,051 词条定向提取，数据库新增 80,087 条例句（覆盖 29,414 词）与 33,141 条词源记录。
- Tatoeba 全量英中双语语料保持 27,774 条（覆盖 10,662 词）；例句表扩展元数据字段（lemma、pos、category、source_id、author、license、quality_score、is_ai_generated、created_at），当前共 107,861 条例句，覆盖 30,715 / 44,051 词（69.7%），高频 Top 5,000 覆盖 98.3%。
- 单词详情页例句模块升级：按分类筛选（双语例句 / 词典例句）、目标词高亮、展开全部、来源标签、整句朗读、收藏整句、语法解析、AI 生成内容独立标识。
- 覆盖率报告：`docs/LexiFlow-例句覆盖率报告.md`（按来源、分类、词性、词频与考试词统计，附高频未覆盖词 Top 50）。
- 说明：Kaikki 例句以英文为主，中文翻译覆盖率 25.7% 未达 85% 目标；官方商业词典例句受版权保护不抓取，Anki 共享牌组需逐包确认许可；后续可通过开放双语语料、用户导入与标注 AI 生成补齐。


## v1.4.0 双击取词与浮窗详情

- 新增「双击取词」开关（默认关闭）：在系统设置中开启辅助功能后，于任意应用双击英文单词即可弹出翻译浮窗；快捷键 `⌥⇧W` 随时切换开关。
- 排除应用：偏好设置 → 双击取词 中可将当前前台应用或手动选择 `.app` 加入排除列表，密码管理器与安全输入框始终自动阻止。
- 浮窗「收藏到生词本」按钮（已收藏后显示「再存一个语境」）可将当前单词与语境写入 `user_data.sqlite` 并刷新生词本/统计/最近查词。
- 浮窗「查看详情」按钮打开主窗口翻译页并自动带入单词、加载词典详解；浮窗自动关闭。

## v1.5.0 自动语向、回车翻译与划词自动收藏

- **自动识别翻译方向**：输入中文自动切换为「中 → 英」，输入英文自动切换为「英 → 中」；翻译页语言栏新增「自动」按钮（默认启用），手动选择方向后自动关闭，点击「自动」可恢复；译文区同步显示当前自动方向。
- **回车即翻译**：原文输入框按 Enter 立即触发翻译；`Shift + Enter` 插入换行；中文输入法组词确认（marked text）时不会误触发；正在翻译时再次回车会取消并重新开始。
- **划词后自动加入生词本**：设置 → 划词自动收藏 新增开关（默认关闭）。开启后划词/双击取词查词成功后自动收藏到生词本并进入学习队列；手动输入不会自动收藏，密码管理器与安全输入框始终不会读取或收藏。
- 相关文件：`Sources/LexiFlowApp/Shared/SourceTextEditor.swift`、`AppModel+Translation.swift`、`PanelViewModel.swift`、`TranslateView.swift`、`SettingsView.swift`、`Preferences.swift`。


## v1.6.0 真人神经语音播报（Kokoro CoreML）

- 集成 snapper（KaelTalk）的本地 Kokoro 神经语音（FluidAudio / CoreML / ANE）：英文单词、例句与朗读默认使用 Kokoro `af_heart` 自然女声（24kHz WAV），替换原 `AVSpeechSynthesizer` 的机械音；中文/日韩文本或模型不可用时回退 macOS 系统语音，并优先选择最高质量系统 voice。
- 语音模型优先复用 `~/Library/Application Support/Nexus/Assets/Kokoro-v1.0` 已有资产；设置 → 语音播报显示状态，可试听、下载/取消、重新检测。
- 新增 `SpeechLanguageRouter`/`NeuralSpeechVoice` 单元测试，共 42 tests；构建脚本改用 SwiftPM Release + 手动组装 `.app`（`Scripts/build-preview-dmg.sh`）以兼容 FluidAudio 包。

## v1.7.0 P0/P1 功能优化

- **P0 词源接入**：`DictionaryStore` 读取 `etymologies` 表（33,141 条 Wiktionary/Kaikki 词源），单词详情“词源与记忆”展示历史词源并标注来源与 CC BY-SA 4.0 / GFDL，不再是“未收录”占位。
- **P0 词典新表与 FTS5**：英文单词/释义检索优先使用 `dictionary_fts`（FTS5，失败/中文回退 LIKE）；音标读取 `pronunciations`（CMUdict 美式音标 + ECDICT 通用音标）并显示来源；词根词缀合并 `morphemes` 表（174 条）与本地规则。
- **P0 例句体验**：例句新增词性筛选；无中文翻译的 Kaikki 例句支持“翻译此句（设备端）”（Apple Translation 本地翻译，标注机器翻译）。
- **P0 外部词库导入**：设置 → 数据与备份支持导入 Anki `.apkg` 与 CSV/TSV 例句包（`ExternalExampleParser` + `user_examples` 表，本地保存并标注来源，需自行确认授权许可），可一键清空导入例句。
- **P0 学习提醒**：设置 → 浮窗与提醒可开启每日 20:00 系统通知提醒（UserNotifications，本地调度，不依赖账号/网络）。
- **P0 浮窗增强**：浮窗默认紧凑高度上限 420pt；支持固定图钉（固定后失焦不关闭）；浮窗位置支持跟随鼠标 / 屏幕右上角 / 上次位置；收藏后可“去复习 / 查看生词本 / 撤销收藏”（仅对本次新建词条）。
- **P1（部分）**：语音播报支持 Heart 自然女声 / Michael 自然男声切换。
- **尚未完成（P1/P2）**：句子逐句对照、段落双语对照、文档双栏阅读与点击查词、生词本批量/排序/标签撤销与收藏句子管理、设置分类 Tab 与快捷键录制、英文界面本地化、统计细化/口语录音、AI BYOK、OEWN/FreeDict/CC-CEDICT/Common Voice/真人音频导入、应用内备份恢复/CloudKit/Sparkle 公证、性能基准与 UI 自动化测试。

## v1.7.1 最近查词样式优化

- 翻译首页最近查词改为等宽自适应网格卡片（最小列宽 150pt），统一 32pt 最小高度、圆角 8pt 与边距；长单词单行省略显示（悬停 `.help` 查看完整单词），不再换行或破坏对齐；标题旁显示最近查词数量。

## v1.7.2 引导页仅首次启动显示修复

- 修复所有偏好（含 `onboardingCompleted`）未持久化的问题：`AppModel` 改用 `UserDefaults.standard` 读写 `lexiflow.preferences.v1`（兼容读取旧 suite 并迁移）。
- 升级后的已有用户（本机已存在 `user_data.sqlite`）自动视为已完成引导，不再重复弹出引导页；全新安装首次启动仍正常显示两步引导；用户菜单/关于页“重新查看引导”仍可手动打开。
- 该修复同时使外观主题、自动语向、划词自动收藏、双击取词、浮窗位置、语音声线等所有设置项在重启后正确保留。

## v1.7.3 学习中心交互修复

- 修复“继续今日学习 / 开始今日学习”按钮点击后界面无反应：`AppModel` 转发 `reviewSession.objectWillChange`，学习会话状态变化后学习页立即切换到复习卡片。
- 优化“更多训练”：改为整行可点击展开/收起（含箭头旋转、无障碍状态），不再需要点击左侧小三角。

## v1.7.4 生词本与学习页释义增强

- 生词本左侧列表改用自定义选中态：统一圆角 8pt、内边距与悬停反馈，选中行使用强调色浅底、左侧 3pt 指示条与边框，修复系统 List 选中高亮样式不协调问题。
- 生词本单词详情新增“词根词缀”（内置词根 + 本地规则分析合并去重）与“近义词与反义词”（同义/反义胶囊）卡片。
- 学习页与迷你复习在显示答案后展示释义、词根词缀与近义词/反义词；`ReviewSessionModel` 通过词典查询填充当前卡片 `definitionPreview`，选择题/拼写题/菜单栏复习也能拿到释义。

## v1.8.0 AI BYOK 增强

- **AI 助手（自带密钥）**：设置 → AI 助手 可启用并配置 OpenAI 兼容 / Anthropic / Ollama（本地）服务，填写 Base URL 与模型，API Key 仅保存到 macOS 钥匙串，支持测试连接。
- **请求前确认与隐私**：默认关闭；点击生成后弹出确认框，显示发送目标与内容预览；请求确认后才发往所选服务商；失败不影响本地功能。
- **流式输出与缓存**：支持三种服务的流式响应；结果写入本地 `ai_cache`，可“重新生成”跳过缓存。
- **AI 任务模板**：单词讲解、语境解释、润色、语法解析、造句、近义词辨析、错词分析、生成阅读。
- **入口与标注**：翻译页、单词详解、生词本、学习卡片新增“AI 助手 / AI 讲解 / AI 造句”入口；AI 面板独立展示，不覆盖原文、译文或词典释义，并明确标注“AI 生成，仅供参考”。

## v1.8.1 生词本与学习近义词中文释义补全

- 生词本“近义词与反义词”胶囊现在附带中文释义（读取本地词典 `definition_zh`，悬停可看完整中英对照），并加宽网格避免拥挤。
- 学习页与迷你复习在显示答案后补全单词知识：带来源标注的释义、词根词缀（无数据时显式提示）、带中文释义的近义词/反义词、常见搭配以及双语例句（前两条）；基础数据查询失败时仍保留原有释义与 AI 讲解入口。

## v1.8.2 设置保存关闭、学习页布局与 Ollama 本地模型发现

- **设置页底部操作栏**：新增固定底栏“关闭”和“保存并关闭”按钮（“保存并关闭”会立即持久化并关闭设置窗口）。
- **学习页布局优化**：内容最大宽度由 860pt 提升到 1080pt，统计卡片自适应最小宽度 180pt，消除宽窗口学习页右侧空白占位，学习视频与拓展卡片单行铺满。
- **Ollama 本地模型发现**：AI 助手选择 Ollama 时自动调用 `GET /api/tags` 发现本地模型，并提供“发现本地模型”按钮；模型字段改为下拉选择已发现模型（未发现时可手动输入），显示发现状态与失败原因。

## v1.8.3 同义词/反义词完整显示

- 翻译首页单词详解与生词本/学习页的“同义词与反义词”区域取消单行截断与省略号：取消 `lineLimit(1)`，中文释义可自动换行完整显示，网格最小列宽调整为 200pt 并使用圆角块展示。
