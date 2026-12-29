# LexiFlow 系统使用与功能测试脚本

版本：v1.0.5（适用 App 1.0.x，macOS 15+，词典 schema v2，用户库 schema v3）  
配套自动化脚本：`Scripts/system-functional-test.sh`  
相关文档：`docs/LexiFlow-Open-Dictionary-Data-Specification.md`、`docs/项目评估与持续优化复盘.md`

---

## 1. 测试目标与范围

本测试脚本用于对 LexiFlow 做 **整体使用与功能性验证**，覆盖：

1. 构建与数据门禁：单元测试、隐私审计、词典完整性/行数阈值/FTS5/代表查询/manifest 校验。
2. 应用包与发行：Bundle 标识、最低系统版本、ATS、用途说明、资源文件、无嵌入式浏览器/遥测、代码签名、DMG 校验。
3. 用户数据：`user_data.sqlite` 完整性、schema v3、表结构与 `choice` 模式约束。
4. 运行时冒烟：应用启动与存活、窗口可访问。
5. 手工功能矩阵（第 5 章）：引导、翻译、单词详解、划词浮窗、截图 OCR、文档翻译、学习六模式、生词本、统计、设置、许可证、数据导出/导入/备份、无障碍、性能与隐私。

**不在自动化脚本范围但必须手工验收**：需要辅助功能/屏幕录制/通知 TCC 授权的交互、Apple Translation 语言包下载与真实翻译输出、全局快捷键在多前台应用中的行为、VoiceOver、深浅色视觉走查、多显示器坐标、Sparkle 更新（当前版本未启用）。

---

## 2. 测试环境基线

| 项目 | 要求/基线 |
| --- | --- |
| 系统 | macOS 15.0+（当前验证机 macOS 27.3.1 arm64） |
| 架构 | arm64（Intel 未构建） |
| 开发者工具 | Xcode 16+（当前 Xcode 27.3 / Swift 6.4.4），`/opt/homebrew/bin/xcodegen` |
| 构建签名 | `kaelShot Local Signing`（本地签名预览包，未公证） |
| 词典构建 | Python 3.11+，`DictionaryBuilder/build_database.py` |
| 应用路径 | `/Applications/LexiFlow.app`（Bundle ID `com.lexiflow.app`） |
| 用户数据 | `~/Library/Application Support/LexiFlow/user_data.sqlite` |
| 词典产物 | `Resources/dictionary.sqlite`（schema v2，约 52 MB） |
| 最新词典 manifest | `Resources/dictionary_manifest.json` |

---

## 3. 自动化脚本：`Scripts/system-functional-test.sh`

### 3.1 运行

```bash
chmod +x Scripts/system-functional-test.sh
./Scripts/system-functional-test.sh
```

可选参数：

| 参数 | 说明 |
| --- | --- |
| `--app <path>` | 指定待测 App（默认 `/Applications/LexiFlow.app`） |
| `--dict <path>` | 指定待测词典数据库（默认 `Resources/dictionary.sqlite`） |
| `--manifest <path>` | 指定 manifest（默认 `Resources/dictionary_manifest.json`） |
| `--user-db <path>` | 指定用户数据库（默认 `~/Library/Application Support/LexiFlow/user_data.sqlite`） |
| `--dmg <path>` | 指定 DMG（默认 `build/LexiFlow-1.0.0.dmg`） |
| `--skip-unit` | 跳过 `swift test`（仅做快速环境/数据/包校验） |
| `--skip-launch` | 跳过 `open -a` 启动与存活检查 |

退出码：`0` = 无 FAIL；`1` = 存在 FAIL。脚本输出 `通过 N 项 · 失败 M 项 · 警告 K 项`，每项为 `PASS/WARN/FAIL 名称`。

### 3.2 自动化检查清单（7 章，共 28 项）

| 章节 | 检查内容 | 期望 |
| --- | --- | --- |
| 1 运行环境 | macOS ≥ 15、arm64、`swift`/`python3` 可用 | 4 项 PASS |
| 2 工程门禁 | `swift test`（40 tests）、`python3 Scripts/audit-privacy.py` | PASS（可用 `--skip-unit` 跳过单测） |
| 3 词库数据 | `PRAGMA integrity_check=ok`；行数阈值 entries≥30000 / definitions≥30000 / pronunciations≥30000 / morphemes≥100 / examples≥5000 / source_licenses≥4；FTS 行数=entries；`dictionary_fts` 查询 `efficient*` 有结果；`efficient` 精确查询存在；`running→run` 词形归并；例句存在；`efficient↔inefficient` 反义关系（双向）；`source_licenses` 许可/归属非空；manifest `validation.ok=true` 且 `database_sha256` 与库实际 SHA256 一致 | PASS |
| 4 应用包 | Bundle ID `com.lexiflow.app`；`LSMinimumSystemVersion 15.0`；Info.plist 无 ATS 任意加载例外；三项中文用途说明（辅助功能/Apple Events/屏幕录制）；Resources 包含 `dictionary.sqlite`、`dictionary_manifest.json`、`THIRD_PARTY_NOTICES.md`、`ECDICT-LICENSE.txt`、`CMUdict-LICENSE.txt`、`PrivacyInfo.xcprivacy`、`extension-catalog.json`；无嵌入式浏览器框架文件；`codesign --verify --deep --strict`；`strings` 无遥测/统计域名 | PASS |
| 5 用户库 | `PRAGMA quick_check=ok`；`user_version≥3`；核心表（vocab_items/vocab_contexts/fsrs_cards/review_logs/lookup_logs/saved_sentences/translation_cache/app_meta）存在；`review_logs` 约束包含 `choice` | PASS |
| 6 运行时冒烟 | 启动 `/Applications/LexiFlow.app` 后进程存活；窗口标题可访问（无辅助功能权限时 WARN） | PASS |
| 7 DMG | DMG 文件存在；`.dmg.sha256` 第一列与实际 `shasum -a 256` 一致；`hdiutil verify` 通过 | PASS |

**最近一次运行结果（v1.0.5 词典修复后）**：通过 28 项 · 失败 0 项 · 警告 0 项。  
关键数据：entries=44,051 / definitions=128,043 / forms=36,562 / relations=66,834 / examples=12,123 / collocations=13,703 / pronunciations=65,735 / morphemes=174；`dictionary.sqlite` sha256 `03d031da8671e3b27a30811b10c942d1a6e8c999098bf99e9ab548328698cd57`（重建 DMG 后请以最新 manifest 为准）。

---

## 4. 交付门禁脚本（手动执行）

```bash
# 1) 单测与隐私审计
swift test
python3 Scripts/audit-privacy.py

# 2) 重新生成词库（可选，词典数据变更时）
python3 DictionaryBuilder/build_database.py

# 3) 构建并签名 DMG（输出 build/LexiFlow-1.0.0.dmg + .sha256）
KAELTALK_CODESIGN_IDENTITY="kaelShot Local Signing" ./Scripts/build-preview-dmg.sh

# 4) 安装与签名验证
codesign --verify --deep --strict /Applications/LexiFlow.app
shasum -a 256 -c build/LexiFlow-1.0.0.dmg.sha256
./Scripts/system-functional-test.sh
```

发布到 GitHub（Actions 当前受账户 billing 锁定，Pages 走 gh-pages legacy）：

```bash
git add -A && git commit -m "..." && git push origin main
# 同步 website/ 到 gh-pages 分支（rsync → commit → push），轮询 Pages build 到 built
# 更新 website/index.html 的 #shaText；创建公开 Release 并上传 DMG 与 .sha256
```

---

## 5. 手工功能测试用例矩阵

优先级：P0 阻断发布；P1 核心体验；P2 增强项。  
每条用例格式：**步骤 → 预期**。所有测试优先在全新用户数据下执行；若已有数据，先备份 `user_data.sqlite`。

### 5.1 启动、引导与导航

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| ONB-01 | P0 | 删除 `~/Library/Application Support/LexiFlow` 后首次启动 | 主窗口打开，默认进入翻译首页；弹出两步引导；顶部左侧用户菜单显示试用状态 |
| ONB-02 | P0 | 引导第 1 步点击“跳过” | 可进入下一步；不强制辅助功能授权；不反复弹授权 |
| ONB-03 | P0 | 引导第 2 步查看词库/翻译环境并点击“开始使用” | 引导关闭；`onboardingCompleted=true`；再次启动不再弹 |
| NAV-01 | P0 | 启动后观察主窗口 | 无左侧 Sidebar；左上角用户菜单；右上角“学习”“设置”；默认首页为翻译 |
| NAV-02 | P1 | 打开用户菜单 | 显示今日概览/生词本/词典中心/学习统计/用户与许可证/重新查看引导；点击各项跳转正确 |
| NAV-03 | P1 | 点击右上角“学习” | 进入学习中心；顶部出现“返回翻译”；再次点击可在翻译/学习间切换 |
| NAV-04 | P1 | 点击右上角“设置” | 以 sheet 打开设置页（含划词/学习/数据/许可证/关于与产品介绍卡）；关闭后状态保持 |
| NAV-05 | P2 | 关闭主窗口后点击 Dock 图标/菜单栏图标 | 主窗口重新出现；数据保留 |

### 5.2 翻译首页与句子翻译

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| TR-01 | P0 | 首页观察布局 | 上下布局：上方原文输入约 1/3 高度（170–300 pt），下方译文与详解约 2/3；无左右分栏；无顶部产品介绍 hero |
| TR-02 | P0 | 输入英文句子 `I am looking forward to hearing from you.`，点击翻译（或 ⌘↩） | 下方显示中文译文；显示句子理解卡片（重点词汇 chips、语法/结构 notes、语气与长度） |
| TR-03 | P0 | 输入 `Hello.\n\nWorld.` 等含空白/换行的文本翻译 | 文本清洗提示出现（若应用清洗）；结果正确；可撤销清洗 |
| TR-04 | P1 | 输入超过 3000 字符的文本 | 提示较长/分段策略或告警；不崩溃；翻译可取消或完成 |
| TR-05 | P0 | 点击语言切换“中 → 英”输入中文 | 译文为英文；语言对标题同步变化；设备端语言包缺失时提示下载而非伪造结果 |
| TR-06 | P1 | 点击交换按钮 | 语言对互换；若有译文，原文/译文互换 |
| TR-07 | P1 | 点击复制译文 / 朗读译文 | 剪贴板获得译文并 toast；TTS 朗读（AVSpeech）可听 |
| TR-08 | P1 | 句子翻译后点击“收藏句子” | 提示已收藏；再次收藏不重复；数据写入 `saved_sentences` |
| TR-09 | P1 | 翻译多条内容后打开历史 Menu | 列出最近记录，点击可回填；清空历史生效；历史保存在本地 `translation_cache` |
| TR-10 | P2 | 翻译失败（断开语言包/模拟错误） | 显示错误条与重试按钮；保留原文输入；不写入错误缓存 |

### 5.3 单词详解（翻译页核心）

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| WD-01 | P0 | 输入 `efficient` 回车 | 下方出现单词详解：词头、音标、来源徽标、英文/中文释义、收藏按钮 |
| WD-02 | P0 | 观察“同义词与反义词”卡片 | 显示 synonym effective、antonym inefficient；点击词条会回填并重新查询 |
| WD-03 | P1 | 输入 `running` 回车 | 命中词形归并（原形 run 提示或词条）；收藏按原形归并 |
| WD-04 | P0 | 点击“美式”“英式”发音按钮 | 分别以 en-US / en-GB 发音（AVSpeech）；按钮无障碍标签正确 |
| WD-05 | P0 | 查看词根词缀、固定搭配、词形变化卡片 | `architecture` 等显示词根词缀与构词提示；有搭配/词形时展示；不显示空白占位 |
| WD-06 | P1 | 查看例句卡片 | 显示英文例句+中文翻译（Tatoeba 来源标注）；点击朗读可发音；无例句时显示说明 |
| WD-07 | P1 | 查看语法与用法卡片 | 展示动词变化/名词复数/比较级/词性分布/考试范围/词频分级等（按数据存在） |
| WD-08 | P1 | 查看“词源与记忆”卡片 | 显示构词记忆公式、语境记忆/联想提示，并明确词源数据来源/免责声明 |
| WD-09 | P0 | 点击“单词微课视频” | 打开 720×520 微课播放器；自动播放分镜、进度条、上一幕/下一幕/暂停可用；关闭后朗读停止 |
| WD-10 | P1 | 点击“收藏” | 收藏成功并刷新生词本；按钮变为“已收藏”；状态显示“已查询 N 次 · 学习中” |
| WD-11 | P2 | 输入未收录词（如生僻词） | 显示未收录提示；系统词典兜底（若可用）或仅给设备端翻译；不崩溃 |
| WD-12 | P1 | 点击“搜索讲解视频” | 用默认浏览器打开 Bilibili 搜索页（用户主动点击才联网） |

### 5.4 全局划词浮窗与快捷键

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| HK-01 | P0 | 无辅助功能权限时在 Safari 选中单词按 `⌥D` | 浮窗显示权限提示 + 手动输入兜底或错误提示；不崩溃；不反复弹系统授权 |
| HK-02 | P0 | 授权辅助功能后在 Safari/TextEdit 选中英文单词按 `⌥D` | 浮窗在鼠标附近出现（≤100ms 目标）；显示词头/音标/释义/例句/收藏；不抢主应用焦点 |
| HK-03 | P0 | 选中句子按 `⌥D` | 浮窗显示句子翻译卡片；PDF 断行清洗提示与撤销可用 |
| HK-04 | P1 | 在 Chrome/Electron 应用选中文字按 `⌥D`（AX 不可用） | 若“剪贴板回退”开启：临时复制并读取，操作完成后恢复原剪贴板；不残留本次选中文本 |
| HK-05 | P0 | 焦点在系统密码框或 1Password/Bitwarden 窗口按 `⌥D` | 浮窗提示安全字段/排除应用；不读取内容；不发送 ⌘C；不写日志 |
| HK-06 | P1 | 按 `⌥V` | 浮窗读取当前剪贴板文本并翻译/查词；不修改剪贴板 |
| HK-07 | P1 | 浮窗内按 Esc、点击外部 | 浮窗隐藏；原应用焦点恢复 |
| HK-08 | P1 | 拖动浮窗后关闭并重开；点击复位按钮 | 记住位置；复位后回到屏幕可见区域；多显示器下不越界（visibleFrame 夹取、边缘翻转） |
| HK-09 | P0 | 按 `⌥L` | 菜单栏图标下方打开 320pt 迷你复习 Popover；左键切换；右键菜单可打开主窗口/设置/退出 |
| HK-10 | P1 | 按 `⌥B` | 打开主窗口并切换到生词本（或按当前实现进入对应学习视图） |
| HK-11 | P2 | 在 App 设置中查看快捷键说明 | 与实现一致；冲突热键不崩溃（本地预览包不提供改键则记录为已知限制） |

### 5.5 截图 OCR 翻译

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| OCR-01 | P0 | 按 `⌥⇧D` 首次触发 | 系统屏幕录制授权提示/说明；授权后进入框选 |
| OCR-02 | P0 | 拖拽框选含英文文字区域，松开 | 自动 OCR 识别并打开浮窗翻译结果；支持复制/编辑/收藏单词 |
| OCR-03 | P1 | 框选小于 8×8 pt 或按 Esc/右键 | 取消截图，关闭覆盖层，无副作用 |
| OCR-04 | P1 | 多显示器不同缩放比例下框选 | 裁剪坐标正确（scale 换算），识别正确 |
| OCR-05 | P1 | 拒绝屏幕录制权限 | 给出提示与打开系统设置入口；不崩溃、不重复骚扰 |
| OCR-06 | P2 | 截图中含中文/英文混合 | 按语言顺序识别；无法识别时提示“未识别到文字” |

### 5.6 文档翻译与导入

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| DOC-01 | P0 | 点击“导入文档”，选择 PDF | 抽取文本（最多 10000 字符）填入原文；自动翻译；显示文档名 MetaChip |
| DOC-02 | P1 | 导入 TXT/Markdown/DOCX | 均能抽取文本并翻译；格式不支持时提示错误 |
| DOC-03 | P1 | 导入扫描版 PDF（无文本层） | 提示空文档/不支持，不崩溃 |
| DOC-04 | P1 | 文档模式下收藏单词 | 语境取自该词所在原句；来源记录为文档名；去重正常 |
| DOC-05 | P1 | 清空原文 | 文档名与译文/清洗状态一并清除 |
| DOC-06 | P2 | 超过 20MB 文件 | 提示超过限制，不崩溃 |

### 5.7 生词本（Vocabulary）

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| VOC-01 | P0 | 打开生词本 | 显示词汇列表、搜索框、筛选 chips（学习中/今日新增/待复习/已掌握/已归档/全部）、词数 |
| VOC-02 | P0 | 搜索单词/释义 | 列表过滤正确；180ms 防抖；空结果有空态 |
| VOC-03 | P0 | 选择词条查看右侧详情 | 显示词头/音标/释义/语境、备注、标签、归档/删除按钮 |
| VOC-04 | P0 | 编辑备注与标签并失焦 | 自动保存；重启后保留 |
| VOC-05 | P1 | 在词条下添加语境 | 新增语境（1:N，不覆盖旧语境）；重复句子按 hash 去重 |
| VOC-06 | P1 | 归档/取消归档、删除词条 | 行为立即生效；删除前有确认 alert；删除后列表与统计更新 |
| VOC-07 | P1 | 点击“手动添加单词” | sheet 输入单词后自动补全词典；添加后进入生词本并生成 FSRS 卡 |
| VOC-08 | P0 | 收藏同一词的不同词形（running/ran/run） | 归并为同一 `vocab_items`，不产生重复词条；`lookup_count` 递增 |
| VOC-09 | P1 | 今日新增筛选 | 仅显示逻辑日（04:00 边界）内创建的词条 |
| VOC-10 | P2 | 待复习/已掌握筛选 | 与 `fsrs_cards` 状态一致（待复习 due_at≤now；已掌握 state=2 且 scheduled_days≥21/stability≥10） |

### 5.8 学习中心与 FSRS（六种模式）

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| LRN-01 | P0 | 打开学习中心概览 | 4 个统计卡（今日待复习/可学新词/今日已复习/保留率估计）与“开始一组复习”卡片；模式 Picker 含 6 项（闪卡/填空/拼写/听写/口语/选择测试） |
| LRN-02 | P0 | 选择一个模式点击“开始复习” | 队列加载（每日新词 10、复习 30，3:1 交错，频次加权）；显示进度与卡片内容 |
| LRN-03 | P0 | 闪卡模式：看词回忆后翻面 | Space/显示答案揭示释义与语境；评分四键（1重来/2困难/3良好/4掌握）显示下次间隔 |
| LRN-04 | P0 | 填空模式 | 从语境原句挖空（多处匹配全部替换）；翻面显示答案与释义；无语境时退化/跳过有提示 |
| LRN-05 | P1 | 拼写模式 | 显示中文释义，输入英文；正确后揭示；错误提示可重试；不区分大小写 |
| LRN-06 | P1 | 听写模式 | 进入卡片自动播放发音；输入正确拼写后揭示 |
| LRN-07 | P1 | 选择测试模式 | 显示中文释义 + 4 个英文选项；选错提示可重试，选对揭示；选项来自队列其他词+备选池并打乱 |
| LRN-08 | P1 | 口语模式 | 显示单词、音标、朗读按钮、语境句与译文；提示跟读造句；可翻面自评 |
| LRN-09 | P0 | 评分后按 ⌘Z（15 秒内） | 撤销上一评分，卡片回到队首，对应 review_logs 删除 |
| LRN-10 | P1 | 完成一组 / 每日限额耗尽 | 显示完成态与今日已复习数；不再安排新卡；次日逻辑日 04:00 重置 |
| LRN-11 | P1 | 菜单栏迷你复习 Popover | 显示当前卡/进度/评分按钮/撤销/显示答案；与主窗口共享同一 reviewSession 状态；完成后可关闭 |
| LRN-12 | P2 | 学习视频与拓展卡片 | 显示 BBC/VOA/TED/YouTube 官方外链按钮，点击仅用浏览器打开；不内嵌不抓取 |
| LRN-13 | P2 | 重启应用后继续学习 | FSRS 状态持久化；今日已完成计数保留；时间到期正确排序（effectiveDue 提前 ≤7 天） |

### 5.9 词典中心与统计

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| DIC-01 | P0 | 打开词典中心，搜索 `efficient` | 展示精确结果与耗时（ms）；详情含释义/关系/搭配/例句 |
| DIC-02 | P1 | 搜索中文“苹果”/前缀 `arch` | 中文释义子串搜索可命中；前缀搜索排序正确 |
| DIC-03 | P1 | 查看底部来源许可 | 显示 ECDICT MIT、Tatoeba CC BY 2.0 FR、WordNet License、CMUdict BSD-2-Clause 与 attribution |
| STA-01 | P0 | 打开学习统计 | 显示累计复习/连续学习/保留率估计/词汇量估算（口径说明）；近 14 天柱状图；当前学习概况 4 项 |
| STA-02 | P1 | 完成一次复习后刷新 | 统计与图表数字更新；连续天数按逻辑日计算 |

### 5.10 设置、许可证与数据

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| SET-01 | P0 | 设置 → 关于与隐私 | 顶部显示“产品介绍”卡片（翻译，让理解更简单 + 四个快捷说明 chip + 图标）；版本、词库来源/许可、隐私承诺、快捷键说明完整 |
| SET-02 | P1 | 设置 → 学习参数 | 调整保留率（0.85–0.95）、每日新词（0–50）、每日复习（0–300，步进10）、默认复习模式（6 项）后重启仍生效 |
| SET-03 | P1 | 设置 → 划词与权限 | 显示辅助功能状态；授权/打开系统设置按钮可用；剪贴板回退开关生效 |
| LIC-01 | P1 | 无许可证查看试用状态 | 显示试用剩余天数；新用户有 14 天试用 |
| LIC-02 | P1 | 输入无效/篡改许可证 | 提示无效；不改变状态 |
| LIC-03 | P2 | 输入有效签名许可证 | 激活成功，状态变为已许可；重启后仍为已许可 |
| DATA-01 | P0 | 设置 → 导出 CSV | 弹出保存面板；导出 12 列 UTF-8 CSV；行数正确（每语境一行）；可再次导入去重 |
| DATA-02 | P0 | 导入 CSV | 预览/汇总 toast：新增/合并/语境新增/跳过；重复词按原形合并、标签并集、lookup_count 取最大 |
| DATA-03 | P0 | 导出备份（.sqlite） | 弹出保存面板；导出文件可被 sqlite3 打开且 `PRAGMA integrity_check=ok` |
| DATA-04 | P2 | 导入/恢复备份 | 当前 V1 仅提示暂不支持覆盖恢复（已知限制）；不得损坏现有数据 |
| SET-04 | P2 | 重新查看引导 | 设置 onboardingCompleted=false 并打开今日/引导 sheet（按当前实现） |
| SET-05 | P2 | 语言切换浅色/深色 | 全部页面颜色/对比度正常；无硬编码不可读文本 |

### 5.11 隐私、性能与稳定性

| ID | 优先级 | 步骤 | 预期 |
| --- | --- | --- | --- |
| PRV-01 | P0 | 静置 10 分钟抓包/查看网络连接 | 无任何遥测/统计/后台网络请求（仅用户主动点击外链/更新时联网） |
| PRV-02 | P0 | 运行 `python3 Scripts/audit-privacy.py` | 通过；Scan Sources/Config/Resources/Scripts/project.yml 无禁止模式 |
| PRV-03 | P0 | 删除 App 后检查系统目录 | 不在 `/Library`、`/usr/local`、启动项、音频驱动目录写入任何内容 |
| PRV-04 | P1 | 检查剪贴板/日志/诊断文件 | 日志不含 API Key、查询原文、剪贴板内容；剪贴板仅在热键触发时临时读写并恢复 |
| PRF-01 | P0 | Instruments 测量空载内存与浮窗触发延迟 | 空载内存目标 <50MB；浮窗触发到可见 ≤100ms（记录实测值） |
| PRF-02 | P1 | 词典查询基准（缓存命中/冷查询） | 内存缓存 P95 ≤10ms；SQLite 冷查询 P95 ≤30ms（见复盘文档性能验证计划） |
| PRF-03 | P1 | 连续 30 分钟高频划词/收藏/复习 | 无崩溃、无内存持续增长、CPU 静置接近 0 |
| PRF-04 | P1 | 快速连续触发多次划词/翻译 | 旧请求取消/丢弃（generation token）；浮窗内容不串词；不崩溃 |
| STB-01 | P1 | 损坏 user_data.sqlite 后启动 | 自动备份为 `.corrupt-<ts>` 并重建/恢复；不静默覆盖历史（若实现则验证，否则记录） |
| STB-02 | P1 | 词典文件缺失/损坏启动 | 明确错误提示；查询降级不崩溃 |
| A11Y-01 | P2 | VoiceOver 遍历浮窗、学习评分、设置 | 所有交互控件有可读 label/value；键盘可完成完整复习流程 |
| A11Y-02 | P2 | 减弱动态效果 / 增大对比度系统设置 | 动画降级；对比度符合要求 |

---

## 6. 兼容性测试矩阵（划词/截图/浮窗）

| 应用类别 | 代表应用 | 验证点 |
| --- | --- | --- |
| 浏览器 | Safari、Chrome、Edge | AX 选中文字读取；若 AX 不返回则剪贴板回退恢复；PDF 内嵌阅读器断行清洗 |
| 编辑器/IDE | VS Code、Xcode、Cursor、JetBrains | 长行截断策略；终端场景提示；不误取整文件 |
| 文档/阅读 | Preview、Pages、Word、Notion、Obsidian、Zotero | PDF 断行/连字符清理；分栏文字顺序 |
| 通讯 | 微信、Slack、飞书、Mail | 输入框内选中文本不会误发送；中英混排 |
| 终端 | Terminal、iTerm2、Warp | 提示符内容可见可编辑；不自动收藏垃圾文本 |
| 密码管理 | 1Password、Bitwarden、KeePassXC | 硬阻止读取；不触发 ⌘C；无日志内容 |
| 系统 | Finder 重命名、备忘录、系统设置 | 不崩溃；安全字段保护 |

---

## 7. 性能与资源验收记录表（手工填写）

| 指标 | 目标 | 实测（macOS ___ / 芯片 ___ ） | 结论 |
| --- | --- | --- | --- |
| 冷启动到主窗口可见 | ≤ 1.5s | | |
| 空载常驻内存（菜单栏运行，无主窗口） | < 50MB | | |
| 浮窗热触发 → 可见 | ≤ 100ms（P95） | | |
| 缓存命中查询 | ≤ 10ms（P95） | | |
| SQLite 冷查询 + 词形/关系组装 | ≤ 30ms（P95） | | |
| 保存复习评分（后台） | ≤ 30ms | | |
| 1000 条生词本搜索输入响应 | ≤ 150ms | | |
| DMG 体积 | ≤ 40MB | 当前约 26MB（词典约 52MB 压缩） | |
| 静置 10 分钟网络请求 | 0 | | |

---

## 8. 发布前最终检查清单（Release Gate）

- [ ] `swift build --target LexiFlowApp` 零 error / 零 warning
- [ ] `swift test` 全部通过（当前 40 tests / 0 failures）
- [ ] `python3 Scripts/audit-privacy.py` 通过
- [ ] `python3 DictionaryBuilder/build_database.py` 生成校验 `ok=True`（如词典有变更）
- [ ] `./Scripts/system-functional-test.sh` 全绿（0 fail / 0 warn）
- [ ] DMG 构建成功、`codesign --verify --deep --strict` 通过、`shasum -a 256 -c` 通过
- [ ] 覆盖安装 `/Applications/LexiFlow.app` 并启动存活
- [ ] 手工 P0 用例全部通过（本文件 5.1–5.11 中标 P0 项）
- [ ] 官网 `website/index.html` 的 `#shaText` 已更新为本次 DMG sha256
- [ ] `main` 已提交推送；`website/` 已同步 `gh-pages` 且 Pages build=built；GitHub Release 已发布并含 DMG + `.sha256`
- [ ] `build/` 仅保留最新 DMG 与 `.sha256`；工作区无临时文件
- [ ] README / 设计文档 / 测试脚本与本文件同步更新

---

## 9. 已知限制与待补测试

1. 自动化脚本仅覆盖离线可判定项；**辅助功能/屏幕录制/通知 TCC 流程、Apple Translation 真实语言包、多显示器、VoiceOver、深浅色视觉走查** 仍需手工执行。
2. 尚无 XCUITest 端到端自动化；`swift test` 目前 40 个核心逻辑/存储/解析测试（CSV、Scheduling、UserStore、DictionaryStore、SentenceAnalyzer 等）。
3. 尚无系统化性能基准测试（XCTest `measure` / signpost 自动化）；需按第 7 章表格在目标机型采集并记录。
4. 应用内覆盖恢复备份尚未实现（仅导出备份与提示）；自动备份/损坏恢复策略待补。
5. 词库部分数据源（Kaikki/Wiktionary、FreeDict、CC-CEDICT、OEWN、Common Voice）尚未导入，`etymologies` 与 `media_resources` 表为空。
6. 本地签名预览包未公证；首次打开需在“隐私与安全性”允许或 `xattr -dr com.apple.quarantine`。
7. DFS 级稳定性：未做 24 小时挂机/内存压力测试、低频设备兼容与极端大文本（>1MB）测试。

---

*本文档随功能迭代更新；修改测试脚本或新增功能时，同步更新本文件用例矩阵与自动化脚本项。*
