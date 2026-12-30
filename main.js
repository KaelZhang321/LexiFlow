(function () {
  'use strict';

  var root = document.documentElement;

  // ===== Theme =====
  var themeKey = 'lexiflow-theme';

  function applyTheme(theme) {
    if (theme === 'dark' || theme === 'light') {
      root.setAttribute('data-theme', theme);
    } else {
      root.removeAttribute('data-theme');
    }
  }

  try {
    var savedTheme = localStorage.getItem(themeKey);
    if (savedTheme === 'dark' || savedTheme === 'light') applyTheme(savedTheme);
  } catch (e) { /* storage may be unavailable */ }

  var themeToggle = document.getElementById('themeToggle');
  if (themeToggle) {
    themeToggle.addEventListener('click', function () {
      var prefersDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
      var current = root.getAttribute('data-theme') || (prefersDark ? 'dark' : 'light');
      var next = current === 'dark' ? 'light' : 'dark';
      applyTheme(next);
      try { localStorage.setItem(themeKey, next); } catch (e) { /* ignore */ }
    });
  }

  // ===== Language (English default, Chinese toggle) =====
  var langKey = 'lexiflow-lang';
  var currentLang = 'en';

  var translations = {
    en: {
      'meta.title': 'LexiFlow — A native macOS language-learning workbench',
      'meta.description': 'LexiFlow is a translation-first, native macOS English-learning workbench: global selection translation, an in-depth dictionary, context-aware saves, FSRS spaced repetition, and multi-source offline dictionaries.',
      'nav.homeAria': 'LexiFlow home',
      'nav.aria': 'Main navigation',
      'nav.features': 'Features',
      'nav.workflow': 'The Loop',
      'nav.dictionary': 'Dictionary Data',
      'nav.shortcuts': 'Shortcuts',
      'nav.download': 'Download',
      'nav.themeAria': 'Toggle light and dark theme',
      'nav.themeTitle': 'Toggle theme',
      'nav.downloadBtn': 'Download',
      'hero.sub': 'More than translation — every lookup becomes a learning moment.<br>LexiFlow connects <strong>global selection translation</strong>, an <strong>in-depth dictionary</strong>, <strong>context-aware saves</strong>, and <strong>FSRS memory</strong> into one loop.',
      'hero.download': 'Download for macOS · v1.7.3',
      'hero.source': 'View source &amp; docs',
      'hero.metaAria': 'Product features',
      'hero.metaEntries': '44,051 local entries',
      'hero.metaCore': 'Zero-network core loop',
      'hero.previewAlt': 'LexiFlow translation and dictionary detail preview: definitions, US/UK pronunciation, collocations, roots and examples for “architecture”',
      'hero.chipA': '⌥D Translate selection',
      'hero.chipB': '⌥L Quick review',
      'stats.aria': 'Dictionary statistics',
      'stats.entries': 'Local entries',
      'stats.definitions': 'Structured definitions',
      'stats.relations': 'Synonyms / antonyms',
      'stats.examples': 'Bilingual examples',
      'stats.collocations': 'Common collocations',
      'stats.roots': 'Roots &amp; affixes',
      'features.title': 'From a single word to real mastery',
      'features.desc': 'No left sidebar, no stacked feed. It opens straight into translation, and every learning capability appears exactly when you need it.',
      'features.f1.title': 'Translate anywhere',
      'features.f1.desc': 'Select text in Safari, Chrome, PDFs, GitHub, or any macOS app and press <kbd>⌥D</kbd> to open the floating panel: words get full dictionary details, sentences get a translation card. Accessibility API first, with a temporary clipboard fallback that restores your clipboard; secure input fields and password managers are blocked.',
      'features.f2.title': 'A serious dictionary',
      'features.f2.desc': 'Phonetics with US/UK pronunciation, parts of speech and senses, roots and affixes, common collocations, synonyms and antonyms, inflections, bilingual examples, grammar and usage — all organised around the word, not just a one-line gloss.',
      'features.f3.title': 'Micro-lesson videos',
      'features.f3.desc': 'Open an offline-generated five-act micro-lesson for any English word: pronunciation, meaning, roots, examples, and a quick quiz, auto-storyboarded with voice narration. You can also jump to external explainer video searches.',
      'features.f4.title': 'Context-aware saves',
      'features.f4.desc': 'Saving a word automatically keeps the original sentence, translation, source app and timestamp; the same word can hold multiple context snapshots without overwriting older ones. The wordbook supports search, tags, notes, archiving, and CSV import/export.',
      'features.f5.title': 'FSRS spaced repetition',
      'features.f5.desc': 'FSRS scheduling based on memory stability and difficulty, with flashcards, cloze, spelling, listening, and speaking modes. Frequently looked-up words enter review sooner; daily new/review limits; quick review from the menu bar anytime.',
      'features.f6.title': 'Multi-source offline dictionaries',
      'features.f6.desc': 'ECDICT, Tatoeba, Princeton WordNet, and CMUdict are built into a read-only SQLite + FTS5 dictionary via a unified ETL. Provenance and licenses are audited per entry, and dictionary updates are independent of app releases.',
      'loop.title': 'Translate → Understand → Save → Review → Master',
      'loop.desc': 'Traditional tools split translation, saving, and vocabulary drill into three separate actions. LexiFlow joins them into one continuous flow.',
      'loop.s1.title': 'Translate',
      'loop.s1.desc': 'Select, clipboard, screenshot OCR, import a document, or type directly.',
      'loop.s2.title': 'Understand',
      'loop.s2.desc': 'Dictionary, parts of speech, US/UK pronunciation, roots, collocations and examples.',
      'loop.s3.title': 'Save',
      'loop.s3.desc': 'One click into your wordbook with the original sentence and source attached.',
      'loop.s4.title': 'Remember',
      'loop.s4.desc': 'FSRS scheduling, five training modes, and daily learning goals.',
      'loop.s5.title': 'Master',
      'loop.s5.desc': 'From “recognised” to using it naturally in real contexts.',
      'dict.title': 'A multi-source, auditable offline dictionary',
      'dict.desc': 'No reliance on a single free dictionary API. Each data module uses its best-fitting source, lands in local SQLite, and records attribution and license in full.',
      'dict.thSource': 'Data source',
      'dict.thProvides': 'Provides',
      'dict.thLicense': 'License',
      'dict.thStatus': 'Status',
      'dict.r1.provides': 'English–Chinese definitions, phonetics, frequency, inflections, exam tags',
      'dict.r2.provides': 'Chinese–English example sentences, collocation corpus',
      'dict.r3.provides': 'Synonyms, antonyms, semantic relations',
      'dict.r4.provides': 'US phonemes (ARPAbet), IPA, syllables',
      'dict.r5.provides': 'US/UK speech fallback (never labelled as human audio)',
      'dict.r5.license': 'System framework',
      'dict.r6.provides': 'English–English definitions and etymology, multilingual supplements, semantic networks, speech corpora',
      'dict.r6.license': 'Per-source license',
      'dict.status.included': 'Included',
      'dict.status.included2': 'Included',
      'dict.status.included3': 'Included',
      'dict.status.included4': 'Included',
      'dict.status.system': 'System built-in',
      'dict.status.planned': 'Planned',
      'dict.link1': 'Dictionary data spec →',
      'dict.link2': 'Third-party notices →',
      'dict.link3': 'DictionaryBuilder tool →',
      'shortcuts.title': 'Stay on the keyboard, inside what you are reading',
      'shortcuts.desc': 'Every shortcut is listed in Settings; by default only actions you trigger are observed — no background polling.',
      'shortcuts.sc1': 'Translate selection',
      'shortcuts.sc2': 'Screenshot OCR',
      'shortcuts.sc3': 'Translate clipboard',
      'shortcuts.sc4': 'Open wordbook',
      'shortcuts.sc5': 'Quick review panel',
      'shortcuts.sc6': 'Main window search',
      'download.title': 'Start today’s reading on your Mac',
      'download.desc': 'LexiFlow v1.7.3 · macOS 15+ · Apple Silicon (arm64) · ~56 MB. No account, no telemetry; download and go.',
      'download.btnPrimary': 'Download the DMG from GitHub Releases',
      'download.btnSecondary': 'View all releases',
      'download.fineprint': 'Current public builds use local signing (not Apple-notarized). If Gatekeeper blocks the first launch, allow it under “System Settings → Privacy & Security”, or right-click the app and choose “Open”. Production distribution will use Developer ID signing and notarization.',
      'download.copySha': 'Copy checksum',
      'download.copied': 'Copied ✓',
      'download.hint': 'Compare in Terminal with <code>shasum -a 256 LexiFlow-1.0.0.dmg</code>',
      'build.title': 'Fully native, build it yourself',
      'build.desc': 'No Electron, WebView, or Python runtime. The dictionary ETL only runs at build time.',
      'build.c1': '# Run core tests',
      'build.c2': '# Generate the Xcode project and build',
      'build.c3': '# Rebuild the offline dictionary (ECDICT + Tatoeba + WordNet + CMUdict)',
      'build.c4': '# Privacy audit + package preview DMG',
      'footer.notices': 'Third-party notices',
      'footer.copyright': '© 2026 LexiFlow. Built natively for macOS. Dictionary data follows each source’s open license.'
    },
    zh: {
      'meta.title': 'LexiFlow — 原生 macOS 语言学习工作台',
      'meta.description': 'LexiFlow 是一款以翻译为入口的原生 macOS 英语学习工作台：全局划词翻译、专业词典详解、语境收藏、FSRS 间隔复习与多来源离线词库。',
      'nav.homeAria': 'LexiFlow 首页',
      'nav.aria': '主导航',
      'nav.features': '功能',
      'nav.workflow': '学习闭环',
      'nav.dictionary': '词库数据',
      'nav.shortcuts': '快捷键',
      'nav.download': '下载',
      'nav.themeAria': '切换深浅色主题',
      'nav.themeTitle': '切换主题',
      'nav.downloadBtn': '下载',
      'hero.sub': '不只是翻译，而是让每一次查词都成为一次学习。<br>LexiFlow 把 <strong>全局划词翻译</strong>、<strong>专业词典详解</strong>、<strong>语境收藏</strong> 与 <strong>FSRS 记忆</strong> 连成一个闭环。',
      'hero.download': '下载 macOS 版 · v1.7.3',
      'hero.source': '查看源码与文档',
      'hero.metaAria': '产品特性',
      'hero.metaEntries': '44,051 本地词条',
      'hero.metaCore': '零网络依赖核心闭环',
      'hero.previewAlt': 'LexiFlow 翻译与单词词典详解界面预览：architecture 的词义、英美发音、搭配、词根词缀与例句',
      'hero.chipA': '⌥D 划词翻译',
      'hero.chipB': '⌥L 迷你复习',
      'stats.aria': '词典数据统计',
      'stats.entries': '本地词条',
      'stats.definitions': '结构化释义',
      'stats.relations': '同义 / 反义关系',
      'stats.examples': '双语例句',
      'stats.collocations': '常见搭配',
      'stats.roots': '词根词缀',
      'features.title': '从一个单词，到真正掌握',
      'features.desc': '没有左侧菜单，没有堆叠的信息流。启动即翻译，所有学习能力在需要时自然出现。',
      'features.f1.title': '全局划词翻译',
      'features.f1.desc': '在 Safari、Chrome、PDF、GitHub 或任意 macOS 应用里选中文字，按 <kbd>⌥D</kbd> 即弹出浮窗：单词显示词典详情，句子进入翻译卡片。AX 优先，剪贴板临时回退并恢复，安全输入框与密码管理器直接阻止。',
      'features.f2.title': '专业词典详解',
      'features.f2.desc': '音标与美式 / 英式朗读、词性与多义项、词根词缀、常见搭配、同义词与反义词、词形变化、双语例句、语法与用法——全部围绕单词组织，而不是只给一行中文释义。',
      'features.f3.title': '单词微课视频',
      'features.f3.desc': '英文单词可一键打开离线生成的五幕微课：读音、释义、词根词缀、例句、随堂小测，自动分镜播放并配语音朗读；也支持跳转外部讲解视频搜索。',
      'features.f4.title': '语境收藏',
      'features.f4.desc': '收藏单词时自动保存原句、译文、来源应用与时间；同一个词可以拥有多个语境快照，不覆盖旧记录。生词本支持搜索、标签、备注、归档与 CSV 导入导出。',
      'features.f5.title': 'FSRS 科学记忆',
      'features.f5.desc': '基于记忆稳定度与难度的 FSRS 排程，支持闪卡、语境填空、拼写、听力与口语模式；查询越频繁的词越早进入复习，每日新词/复习限额，菜单栏随时迷你复习。',
      'features.f6.title': '多来源离线词库',
      'features.f6.desc': 'ECDICT、Tatoeba、Princeton WordNet 与 CMUdict 经统一 ETL 构建为只读 SQLite + FTS5 词库；来源与许可逐条审计，词库更新独立于 App 版本。',
      'loop.title': '翻译 → 理解 → 收藏 → 复习 → 掌握',
      'loop.desc': '传统软件把翻译、收藏和背单词拆成三个动作。LexiFlow 把它们连接成一条连续流程。',
      'loop.s1.title': '翻译',
      'loop.s1.desc': '划词、剪贴板、截图 OCR、文档导入或直接输入。',
      'loop.s2.title': '理解',
      'loop.s2.desc': '词典、词性、英美读音、词根、搭配与例句。',
      'loop.s3.title': '收藏',
      'loop.s3.desc': '一键入库，自动带入原句语境与来源。',
      'loop.s4.title': '记忆',
      'loop.s4.desc': 'FSRS 排程、五种训练模式与每日学习目标。',
      'loop.s5.title': '掌握',
      'loop.s5.desc': '从“认识”到能在真实语境中使用。',
      'dict.title': '多来源、可审计的离线词库体系',
      'dict.desc': '不依赖某一家免费词典 API。每个数据模块选择合适来源，统一进入本地 SQLite，并完整记录署名与许可。',
      'dict.thSource': '数据源',
      'dict.thProvides': '提供内容',
      'dict.thLicense': '许可',
      'dict.thStatus': '状态',
      'dict.r1.provides': '英汉释义、音标、词频、词形、考试标签',
      'dict.r2.provides': '中英双语例句、搭配语料',
      'dict.r3.provides': '同义词、反义词、语义关系',
      'dict.r4.provides': '美式音素（ARPAbet）、IPA、音节',
      'dict.r5.provides': '美式 / 英式朗读兜底（不标为真人）',
      'dict.r5.license': '系统框架',
      'dict.r6.provides': '英英释义与词源、多语种补充、语义网络、语音语料',
      'dict.r6.license': '逐源独立许可',
      'dict.status.included': '已内置',
      'dict.status.included2': '已内置',
      'dict.status.included3': '已内置',
      'dict.status.included4': '已内置',
      'dict.status.system': '系统内置',
      'dict.status.planned': '规划中',
      'dict.link1': '词库数据规范 →',
      'dict.link2': '第三方数据声明 →',
      'dict.link3': 'DictionaryBuilder 工具 →',
      'shortcuts.title': '留在键盘与当前阅读场景里',
      'shortcuts.desc': '所有快捷键均在设置中可查；默认只监听你主动触发的动作，不做后台轮询。',
      'shortcuts.sc1': '划词翻译',
      'shortcuts.sc2': '截图 OCR 翻译',
      'shortcuts.sc3': '翻译剪贴板',
      'shortcuts.sc4': '打开生词本',
      'shortcuts.sc5': '迷你复习面板',
      'shortcuts.sc6': '主窗口搜索',
      'download.title': '在 Mac 上开始今天的阅读',
      'download.desc': 'LexiFlow v1.7.3 · macOS 15+ · Apple Silicon（arm64）· 约 56 MB。无需账号，无遥测；下载即用。',
      'download.btnPrimary': '前往 GitHub Releases 下载 DMG',
      'download.btnSecondary': '查看全部版本',
      'download.fineprint': '当前公开构建使用本地签名（非 Apple 公证）。首次打开若被 Gatekeeper 拦截，请在“系统设置 → 隐私与安全性”中允许，或右键点击应用选择“打开”。正式分发版本将使用 Developer ID 签名与公证。',
      'download.copySha': '复制校验值',
      'download.copied': '已复制 ✓',
      'download.hint': '在终端执行 <code>shasum -a 256 LexiFlow-1.0.0.dmg</code> 对比',
      'build.title': '完全原生，可自行构建',
      'build.desc': '不需要 Electron、WebView 或 Python 运行时。词库 ETL 仅在构建阶段运行。',
      'build.c1': '# 运行核心测试',
      'build.c2': '# 生成 Xcode 工程并构建',
      'build.c3': '# 重建离线词典（ECDICT + Tatoeba + WordNet + CMUdict）',
      'build.c4': '# 隐私审计 + 打包预览 DMG',
      'footer.notices': '第三方声明',
      'footer.copyright': '© 2026 LexiFlow. Built natively for macOS. 词典数据遵循各自开源许可。'
    }
  };

  function t(key) {
    var dict = translations[currentLang] || translations.en;
    return dict[key] != null ? dict[key] : (translations.en[key] || '');
  }

  function applyLanguage(lang) {
    currentLang = lang === 'zh' ? 'zh' : 'en';
    var dict = translations[currentLang];

    root.setAttribute('lang', currentLang === 'zh' ? 'zh-Hans' : 'en');
    root.setAttribute('data-lang', currentLang);
    try { document.title = dict['meta.title']; } catch (e) { /* ignore */ }
    var metaDesc = document.querySelector('meta[name="description"]');
    if (metaDesc) metaDesc.setAttribute('content', dict['meta.description']);

    document.querySelectorAll('[data-i18n]').forEach(function (el) {
      var key = el.getAttribute('data-i18n');
      if (dict[key] != null) el.innerHTML = dict[key];
    });
    document.querySelectorAll('[data-i18n-aria-label]').forEach(function (el) {
      var key = el.getAttribute('data-i18n-aria-label');
      if (dict[key] != null) el.setAttribute('aria-label', dict[key]);
    });
    document.querySelectorAll('[data-i18n-title]').forEach(function (el) {
      var key = el.getAttribute('data-i18n-title');
      if (dict[key] != null) el.setAttribute('title', dict[key]);
    });
    document.querySelectorAll('[data-i18n-alt]').forEach(function (el) {
      var key = el.getAttribute('data-i18n-alt');
      if (dict[key] != null) el.setAttribute('alt', dict[key]);
    });

    var langBtn = document.getElementById('langToggle');
    var langLabel = document.getElementById('langToggleLabel');
    if (langBtn) {
      var nextAria = currentLang === 'zh' ? 'Switch to English' : '切换为中文';
      langBtn.setAttribute('aria-label', nextAria);
      langBtn.setAttribute('title', nextAria);
    }
    if (langLabel) langLabel.textContent = currentLang === 'zh' ? 'EN' : '中文';
  }

  try {
    var savedLang = localStorage.getItem(langKey);
    if (savedLang === 'zh') currentLang = 'zh';
  } catch (e) { /* ignore */ }
  applyLanguage(currentLang);

  var langToggle = document.getElementById('langToggle');
  if (langToggle) {
    langToggle.addEventListener('click', function () {
      var next = currentLang === 'zh' ? 'en' : 'zh';
      applyLanguage(next);
      try { localStorage.setItem(langKey, next); } catch (e) { /* ignore */ }
    });
  }

  // ===== Header scroll state =====
  var header = document.querySelector('.site-header');
  if (header) {
    var onScroll = function () {
      header.classList.toggle('scrolled', window.scrollY > 8);
    };
    onScroll();
    window.addEventListener('scroll', onScroll, { passive: true });
  }

  // ===== Copy SHA-256 checksum =====
  var copyBtn = document.getElementById('copySha');
  var shaText = document.getElementById('shaText');
  if (copyBtn && shaText) {
    copyBtn.addEventListener('click', function () {
      var text = shaText.textContent.trim();
      var done = function () {
        copyBtn.textContent = t('download.copied');
        window.setTimeout(function () { copyBtn.textContent = t('download.copySha'); }, 1600);
      };
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done).catch(function () { fallbackCopy(text, done); });
      } else {
        fallbackCopy(text, done);
      }
    });
  }

  function fallbackCopy(text, done) {
    var area = document.createElement('textarea');
    area.value = text;
    area.setAttribute('readonly', '');
    area.style.position = 'fixed';
    area.style.opacity = '0';
    document.body.appendChild(area);
    area.select();
    try { document.execCommand('copy'); done(); } catch (e) { /* ignore */ }
    document.body.removeChild(area);
  }

  // ===== Reveal on scroll =====
  var revealItems = document.querySelectorAll('.reveal');
  if ('IntersectionObserver' in window && revealItems.length) {
    var observer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-visible');
          observer.unobserve(entry.target);
        }
      });
    }, { threshold: 0.12, rootMargin: '0px 0px -30px 0px' });
    revealItems.forEach(function (item) { observer.observe(item); });
  } else {
    revealItems.forEach(function (item) { item.classList.add('is-visible'); });
  }

  // ===== Animated counters =====
  var counters = document.querySelectorAll('[data-count]');
  var reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (counters.length && 'IntersectionObserver' in window && !reduceMotion) {
    var formatNumber = function (value) { return Math.round(value).toLocaleString('en-US'); };
    var animate = function (el) {
      var target = parseInt(el.getAttribute('data-count'), 10) || 0;
      var start = performance.now();
      var duration = 1100;
      var step = function (now) {
        var progress = Math.min(1, (now - start) / duration);
        var eased = 1 - Math.pow(1 - progress, 3);
        el.textContent = formatNumber(target * eased);
        if (progress < 1) requestAnimationFrame(step);
        else el.textContent = formatNumber(target);
      };
      requestAnimationFrame(step);
    };
    var countObserver = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          animate(entry.target);
          countObserver.unobserve(entry.target);
        }
      });
    }, { threshold: 0.4 });
    counters.forEach(function (el) { countObserver.observe(el); });
  }
})();
