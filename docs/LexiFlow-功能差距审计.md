# LexiFlow 功能差距审计（基于全部历史需求）

审计基线：v1.6.0（main `76c3a13`，2026-12-30）  
范围：用户此前提出的产品规划、UI/UX 优化方案、词典数据体系（MVP + 第二阶段）、多来源例句引擎（Sprint 4）、划词/双击取词与语音播报等全部要求。  
方法：对照设计文档与用户需求逐条核对源码、`Resources/dictionary.sqlite` 数据、测试与发布状态；结论只区分“已落地 / 部分落地 / 未落地”。

---

## 1. 已落地 / 部分落地总览

| 领域 | 状态 | 说明 |
| --- | --- | --- |
| 顶部导航（品牌+用户菜单+全局搜索+一级导航 翻译/词典/生词本/学习+设置） | 已落地 | v1.1.0 完成；⌘1–⌘4、⌘⇧F |
| 翻译页上下布局/原文缩小 24%/可拖拽分隔条并持久化/双击重置 | 已落地 | v1.1.1、v1.2.0 |
| 自动语向（中→英 / 英→中）+ 自动按钮 | 已落地 | v1.5.0，默认开启，可手动切回 |
| 回车翻译（Enter 翻译、Shift+Enter 换行） | 已落地 | v1.5.0 `SourceTextEditor` 自定义 NSTextView |
| 单词详解（释义/英美发音/词根词缀/同反义/搭配/词形/例句/语法/词源记忆卡/微课） | 部分落地 | 词源卡片仍显示“尚未收录权威词源”占位文案，未接入 33,141 条 `etymologies` 数据；音标仍读旧字段未读 `pronunciations`/CMUdict |
| 例句 UI（分类筛选/高亮/展开/来源/朗读/收藏/语法解析/AI 标识） | 已落地 | v1.3.0，107,861 条例句覆盖 30,715/44,051 词（69.7%），高频 Top5,000 覆盖率 98.3% |
| 例句数据源（Kaikki 80,087 例句 + 33,141 词源；Tatoeba 27,774 双语例句） | 已落地 | 中文翻译覆盖仅 25.7%（目标 85%），场景分类仅“双语例句/词典例句”，无 sense 关联 |
| 关系词中文小字、返回上一词 | 已落地 | v1.2.0 |
| 单词配图（CLDR Emoji，3,268 词） | 已落地 | 仅 Emoji 映射（非真实照片/插画） |
| 划词浮窗（AX+剪贴板回退+手动，安全字段/密码管理器阻止，收藏到生词本，查看详情） | 已落地 | v1.4.0；浮窗紧凑/展开/固定/位置偏好/字号/撤销收藏等仍缺 |
| 双击取词开关（⌥⇧W）+ 排除应用列表 | 已落地 | v1.4.0；需真机多应用/多屏回归 |
| 划词后自动收藏到生词本开关 | 已落地 | v1.5.0，默认关闭 |
| 真人模拟语音（Kokoro CoreML 神经语音 Heart；中文/日韩/缺失回退系统语音） | 部分落地 | v1.6.0；英美 accent 仍共用同一 voice，男性 Michael 未暴露；模型复用 Nexus 目录；中文无神经语音；无真人录音音频 |
| 学习中心（FSRS 六模式：闪卡/填空/拼写/听写/口语/选择测试；单一主行动“继续今日学习”+折叠更多训练） | 部分落地 | 口语无录音/评分；统计较粗；无进度环/来源分布/高频错词等 |
| 生词本（1:N 语境、标签、备注、归档、手动添加、CSV 导入导出、备份导出） | 部分落地 | 无批量编辑/排序/标签管理/删除撤销/应用内恢复备份/Anki 导入导出/收藏句子管理 |
| 设置（外观主题、语音播报下载/试听、双击取词、划词自动收藏、权限、许可、产品介绍卡） | 部分落地 | 仍是单页长滚动，非分类 Tab；快捷键不可录制；仅中文本地化 |
| 词典数据体系（ECDICT/WordNet/Tatoeba/CMUdict/Kaikki/CLDR） | 部分落地 | 新表 `dictionary_fts`/`words`/`definitions`/`pronunciations`/`morphemes`/`etymologies` 已建并部分填充，但 App 查询仍主要走 legacy 表；FTS5 未接入；OEWN/FreeDict/CC-CEDICT/Common Voice 未导入 |
| 质量门禁 | 已落地 | swift test 42 tests；audit-privacy 67 文件通过；system-functional-test 28/28；main `76c3a13`；Release v1.6.0 |

---

## 2. 待实现 / 待优化清单（按优先级）

### P0 — 内容一致性与核心体验缺口（建议 v1.7.0 优先）

1. **词源数据已入库但 UI 仍显示“未收录”**  
   - 证据：`WordStudyPanel.swift` `etymologyMemoryCard` 文案仍为“当前本地词库尚未收录权威词源（Wiktionary 词源将在后续词库更新中导入）”；`Sources` 中 `etymologies` 出现 0 次；数据库 `etymologies` 实际 33,141 条（Kaikki）。
   - 需求：`DictionaryStore` 读取 `etymologies`，在单词详情展示词源（注明 Wiktionary / Kaikki 来源与 CC BY-SA 4.0 / GFDL），删除占位文案；区分“历史词源”与“现代构词提示”。

2. **词典新表与 FTS5 未接入查询层**  
   - 证据：`dictionary_fts`、`pronunciations`、`morphemes` 在 `Sources` 中 0 次使用；`DictionaryStore` 仍用 legacy `dictionary_entries` + `LIKE`。
   - 需求：精确/前缀/释义检索切到 FTS5 + `words/definitions`；音标改为读取 `pronunciations`（CMUdict 美式音标 + ECDICT 通用音标并标注来源）；词根词缀读取 `morphemes`（174 条）与 `WordRootAnalyzer` 合并展示；验证查询 P95 目标。

3. **例句引擎未达验收指标**  
   - 现状：总覆盖率 69.7%（目标 ≥60% 达成）、高频 Top5,000 98.3%（≥90% 达成）；但**中文翻译覆盖率 25.7%（目标 ≥85% 未达成）**，`sense_id` 全空、无质量评分校准、无日常/商务/学术/考试场景分类、无按词性/义项筛选。
   - 需求：Kaikki 例句的中文翻译补全策略（开放双语语料 / 可选的 AI 补译并标 `is_ai_generated`）；POS/义项关联与展示筛选；例句点击查词；语法解析结果与义项匹配；完善 `docs/LexiFlow-例句覆盖率报告.md` 的后续指标。

4. **外部词库导入（Anki `.apkg` / CSV / TSV）未实现**  
   - 现状：`apkg` 在 `Sources` 中 0 次出现；仅生词本 CSV 导入导出。用户明确要求支持 Anki 牌组/例句包扩展且不并入官方默认词库。
   - 需求：独立“外部词库管理”模块：解析 `.apkg`（zip 内 `collection.anki2` + media）、CSV/TSV 字段映射（Word/Meaning/Example/Translation/Audio/Image）、去重关联、来源/作者/许可记录、可单独启用/删除；示例包许可审核（不自动合并版权不明数据）。

5. **学习提醒 / 通知未实现**  
   - 证据：`dailyReminderEnabled` 在 `Sources` 仅 1 次（声明），无 `UNUserNotificationCenter` 调度与设置项联动。
   - 需求：每日复习提醒、目标提醒、积压提醒；原生通知、可关闭、尊重专注模式；对应设置 UI 与权限请求。

6. **浮窗二次优化未完成**  
   - 现状已有：收藏到生词本/再存一个语境、查看详情、双击取词、收藏按钮加载态修复。
   - 需求：默认紧凑高度（≤420pt）与“展开更多”、固定图钉（固定后失焦不关闭）、浮窗位置设置（跟随鼠标/屏幕角落/上次位置）、字号标准/大、收藏后的撤销与“去复习/查看生词本”入口。

### P1 — 阅读理解、管理与效率提升（建议 v1.7/v1.8）

7. **句子逐句/从句对照**：当前只有整句译文 + SentenceAnalyzer 规则卡；缺逐句分段对照折叠、句法结构可视化（主句/从句高亮/点击展开）。
8. **段落长文双语对照**：当前 >500 字符无段落级双语对照/仅译文切换/分段重试；缺段落对照排版与逐段复制/朗读/收藏。
9. **文档翻译双栏阅读**：当前仅 DocumentTextExtractor 抽文本进翻译框；缺文档阅读视图（左原文/右译文或上下对照、保留段落/页码、点击左侧单词查词、文档暂停恢复、扫描页提示）。
10. **点击译文/例句中任意单词查词**：当前仅关系词/搭配 chips 与原文输入可查；译文、例句、词典释义内单词尚不能点选查词（阅读即学习入口）。
11. **生词本管理**：缺批量编辑/批量删除、排序、标签管理/筛选器、自定义词库、删除撤销、导入预览；`saved_sentences` 无管理界面/复习联动。
12. **设置分类与快捷键录制**：设置仍单页长滚动；未按“通用/翻译/词典/发音/学习/快捷键/外观/数据/关于”分 Tab；快捷键固定不可录制/修改（含新增 ⌥⇧W）；无字号/强调色选项。
13. **本地化**：`Localizable.xcstrings` 总数 728 条且仅 zh-Hans，缺英文（en）翻译，无法完整切换英文界面。
14. **学习中心与统计**：缺今日进度环/预计剩余时间/最近来源/来源应用分布；统计缺遗忘率、高频错词、词频等级掌握、周正确率、真实词汇量抽样；口语模式仅有提示无录音对比/评分；FSRS 为自研近似算法（文档写 v6/官方 swift-fsrs，需对齐或注明）。
15. **语音播报完善**：英美 accent 目前都映射 Kokoro Heart 单一女声（未接 Michael 男声或英式音色）；无语音/语速设置、无模型预热与内存释放策略、模型目录复用 `Nexus/Assets/Kokoro-v1.0`（建议迁移到 LexiFlow 自有目录并保留兼容检测）；中文/日韩仍系统语音；无真人录音音频（Wiktionary audio / Common Voice 未导入）。
16. **双击取词质量**：缺多应用/多屏/全屏 App/远程桌面真实回归；菜单栏无开启状态指示；排除应用仅 bundle id，无显示名解析缓存；需验证 NSEvent global monitor 在目标 macOS 版本的权限要求与性能占用。

### P2 — 规划中的高级能力（尚未开始）

17. **AI BYOK 增强**：当前 `Sources` 无 `BYOK/OpenAI/apiKey` 代码；缺设置页（模型/API Key/测试连接/隐私确认）、语境解释、润色、多引擎对比、语法解析、造句/近义词辨析、智能错词分析、生成阅读；无 `ai_cache`/Keychain 集成。
18. **词典数据源扩展**：Open English WordNet（CC BY 4.0）未导入（当前 Princeton WordNet 3.1）；FreeDict 多语、CC-CEDICT、Common Voice、Wiktionary 真人音频未导入；`media_resources` 表为空（无真实视频/音频，仅官方外链与离线微课幻灯片）；`etymologies` 之外 `words/definitions/pronunciations/morphemes` 也需全面用于 UI。
19. **词库独立更新包**：当前词典随 App 打包（`dictionary.sqlite` 97.34 MiB，接近 GitHub 100MB 单文件限制，已触发 >50MB 建议警告且 LFS 预算不足）；缺 `DictionaryBuilder` 产出更新包、离线安装、版本回滚、增量更新、manifest 校验与 UI 管理。
20. **个人词汇画像 / 阅读即学习**：缺个人知识图谱、薄弱词根分析、跨应用已学词提示、词义熟悉度可视化和推荐复习。
21. **数据与平台**：无应用内备份恢复（`restoreBackup` 已删除，仅导出备份）；无 CloudKit 同步；无 Sparkle 自动更新/Developer ID 公证（发布包为本地签名预览）；无 Mac App Store 沙盒评估；无撤销/恢复删除的统一机制。
22. **工程化质量**：无自动化性能基准（词典查询 P95、内存、浮窗触发延迟）；App 层/UI 自动化测试几乎为空（42 单测主要在 Core）；GitHub Actions 因账户 billing 限制不可用（官网依赖 gh-pages 手动同步）；无 CHANGELOG 自动化。

---

## 3. 建议下一迭代（v1.7.0）范围

1. 接入 `etymologies`、`pronunciations`、`morphemes`、FTS5（修复词源占位文案；显示 CMUdict 音标/来源；词根词缀改读数据库）。
2. 例句中文翻译覆盖提升（开放语料/可选 BYOK 翻译并标注）；场景分类与词性筛选；例句点击查词。
3. 外部词库导入（Anki `.apkg` / CSV / TSV）与来源许可管理。
4. 浮窗紧凑/图钉/位置/字号/撤销；学习提醒通知；快捷键录制器与设置分类 Tab。
5. 句子逐句对照、段落双语对照、文档双栏阅读与点击查词。

---

## 4. 审计证据

- `docs/LexiFlow-例句覆盖率报告.md`（覆盖率：30,715/44,051=69.7%，高频 98.3%，中文翻译 25.7%）
- `docs/LexiFlow-UI-UX优化方案.md`（未实施项对照）
- `docs/LexiFlow-Open-Dictionary-Data-Specification.md` / `docs/LexiFlow-系统使用与功能测试脚本.md`
- 数据库：`Resources/dictionary.sqlite`（schema v2；`etymologies` 33,141；Kaikki 例句 80,087 + Tatoeba 27,774）
- 代码静态核对：`etymologies`/`dictionary_fts`/`morphemes`/`pronunciations`/`apkg`/`BYOK`/`restoreBackup` 在 `Sources/` 中检索计数为 0 或仅声明；`WordStudyPanel.swift` 词源卡片仍为占位文案。
- 发布基线：main `76c3a13`（v1.6.0）；Release https://github.com/KaelZhang321/LexiFlow/releases/tag/v1.6.0 ；官网 https://kaelzhang321.github.io/LexiFlow/ 。
