# XINXIN — 智能背单词与语境阅读移动应用

**XINXIN** 是一款基于 **Flutter + Dart + SQLite** 开发的离线优先（Offline-First）智能背单词移动应用，核心集成 **FSRS-7 三变量间隔重复调度引擎**、**OpenAI 兼容 SSE 流式 AI 助学与语境阅读**、**Anki `.apkg` 富词书解析** 以及 **自定义 GLSL 液态玻璃渲染分级**。

> **开源与版权说明**：本仓库仅开源应用源码与少量内置示例词（`lib/data/seed/sample_words.dart`），**不包含任何第三方出版词库或受版权保护的 `.apkg` 词包**。用户可在应用内自行导入合规词书或 CSV 文件，所有学习数据与 API Key 均仅保存在本地设备。

---

## 核心特性

### 1. FSRS-7 记忆调度与巩固队列
- 自研三变量 FSRS-7 记忆状态机 `(S_long, S_short, D)`（`lib/core/fsrs/fsrs7_engine.dart`），支持 4 档评分（Again / Hard / Good / Easy）与多模式学习（卡片回忆、拼写对比、TTS 与英美双音轨音频）。
- 配套巩固调度器（`consolidation_scheduler.dart`），对高频遗忘词条进行短周期巩固，并在个人统计页提供学习热力图与记忆曲线图表（`fl_chart`）。

### 2. OpenAI 兼容流式 AI 助学引擎
- 基于 Dart 原生 `HttpClient` 与自研 **SSE 流式解析器**（`lib/core/ai/openai_compatible_client.dart`、`sse_parser.dart`），零外部 LLM SDK 依赖，兼容 DeepSeek / 通义千问 / 硅基流动 / Gemini / OpenAI 及自定义兼容端点。
- 支持 **AI 词条助记与辨析**、**基于待学词表的个性化 AI 语境文章生成与跟读**、**批量词条释义/例句补全**。
- 内置 **SQLite 本地 AI 缓存** 与 **隐私脱敏全量备份/恢复**（`BackupService` 导出时自动剔除本地 `ai_api_key`，恢复时保留本机密钥不覆盖）。

### 3. SQLite v6 WAL 持久化与 Anki `.apkg` 富词书解析
- 本地 SQLite 数据库启用 **WAL 写前日志 + `NORMAL` 同步模式** 提升移动端复习提交性能，支持 `v1 → v6` 渐进式无损 Schema 迁移（`lib/data/db/app_database.dart`）。
- 支持现代 Anki `.apkg`（含新版 `collection.anki21b` 的 **Zstandard 压缩** 与 **Protobuf 媒体清单**）、富 HTML 词典卡片层级解析（分类 / 单元折叠浏览）以及流式按需音频提取（`apkg_rich_parser.dart`、`import_service.dart`）。

### 4. 自适应渲染分级与交互体验
- 提供深色暗夜 / 浅色流光双主题，支持自定义图片/视频背景与自定义 **GLSL 液态玻璃着色器**（`shaders/liquid_glass.frag`）。
- 支持「质量 / 均衡 / 性能」三档动态渲染降级（`render_quality.dart`），在低功耗模式下自动零模糊零着色器保满帧。

---

## 技术栈与项目结构

| 维度 | 选型 |
| :--- | :--- |
| 前端框架 | Flutter 3 / Dart 3 (`material_ui`, `flutter_riverpod`) |
| 记忆算法 | 自研 FSRS-7 三变量调度引擎 + 巩固调度器 |
| 本地存储 | `sqflite` + `sqlite3`（WAL 模式 + Schema v6 迁移） |
| AI 通信 | Dart 原生 `HttpClient` + 自研 OpenAI 兼容 SSE 流式解析 |
| 词书解析 | `archive` + `zstandard` + `csv` + 自研富 HTML / Protobuf 解析器 |
| 图形与音频 | 自定义 GLSL Fragment Shader、`fl_chart`、`just_audio`、`flutter_tts` |
| 自动化测试 | `flutter_test` + 内存 SQLite 替身（24 套单元/组件测试套件） |

```text
lib/
├── core/
│   ├── ai/            # OpenAI 兼容 HTTP 客户端、SSE 流式解析、文章解析与错误模型
│   ├── fsrs/          # FSRS-7 记忆引擎与巩固队列调度器
│   ├── providers/     # Riverpod 全局状态管理
│   ├── render/        # GLSL 液态玻璃着色器与三档渲染降级策略
│   ├── services/      # 音频播放、TTS 朗读、自定义背景存储、刷新率检测
│   ├── theme/         # 色彩、圆角与深浅双主题
│   └── widgets/       # 液态玻璃卡片、分段控件、手势弹层等通用组件
├── data/
│   ├── ai/            # AI 词条助记、语境阅读文章生成、批量词条补全服务
│   ├── backup/        # 隐私脱敏 JSON 全量备份与恢复
│   ├── db/            # SQLite WAL 初始化与 v1~v6 渐进迁移
│   ├── import/        # Anki .apkg (zstd/Protobuf) 与 CSV 富媒体词书导入
│   ├── models/        # 词条、设置、AI 文章与缓存数据模型
│   ├── repositories/  # 词库、复习、统计与 AI 数据仓储层
│   └── seed/          # 内置少量示例词条
├── features/          # review / library / ai / stats / profile 五大业务模块
└── shell/             # 底部玻璃导航栏主框架
shaders/               # liquid_glass.frag 自定义着色器
test/                  # 24 套自动化单元、迁移、隐私与组件测试
```

---

## 快速开始

### 环境要求
- Flutter SDK（Dart SDK `>= 3.14`）
- Android SDK（如需构建 APK）

### 运行与测试

```bash
# 1. 拉取依赖
flutter pub get

# 2. 运行全部自动化测试（含内存 SQLite 迁移、FSRS-7、SSE 流式解析、备份脱敏与 UI 组件测试）
flutter test

# 3. 静态代码检查
flutter analyze

# 4. 启动调试
flutter run
```

*(注：`test/rich_apkg_import_and_units_test.dart` 中的本地大词包端到端用例默认跳过；如需本地自测，可通过环境变量 `LOCAL_RICH_APKG_PATH` 指定本机 `.apkg` 文件路径。)*

---

## 开源协议

本项目基于 [MIT License](./LICENSE) 开源。
