<p align="center">
  <img src="lib/assets/logo.png" alt="KA Music Logo" width="120" height="120" />
</p>

<h1 align="center">KA Music</h1>

<p align="center">
  <strong>一个精致的第三方音乐客户端</strong>
  <br />
  基于 Flutter 构建 · 支持多平台 · Material You 设计
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.11+-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-3.11+-0175C2?logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Version-2.0.5-4CAF50" alt="Version" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white" alt="Android" />
  <img src="https://img.shields.io/badge/Platform-iOS-000000?logo=apple&logoColor=white" alt="iOS" />
  <img src="https://img.shields.io/badge/Platform-Windows-0078D6?logo=windows&logoColor=white" alt="Windows" />
  <img src="https://img.shields.io/badge/Platform-macOS-000000?logo=apple&logoColor=white" alt="macOS" />
  <img src="https://img.shields.io/badge/Platform-Linux-FCC624?logo=linux&logoColor=black" alt="Linux" />
  <img src="https://img.shields.io/badge/Platform-Web-4285F4?logo=google-chrome&logoColor=white" alt="Web" />
</p>

---

## 📖 简介

KA Music 是一个功能丰富的 **第三方音乐播放器**，使用 Flutter 框架构建，支持 Android、iOS、Windows、macOS、Linux 及 Web 六大平台。它提供跨平台音乐搜索、在线播放、歌词展示、下载缓存等完整的音乐体验，并采用 Material You 设计语言，支持深色模式和高度自定义主题。

> 🔌 该项目通过第三方 API 获取音乐数据，仅供学习交流使用。

---

## 📸 预览

<!-- TODO: 截图占位 — 请替换为实际截图 -->

## 功能截图

| 首页推荐 | 播放器 | 歌词 |
|:-------:|:------:|:----:|
| ![首页](screenshots/home.jpg) | ![播放器](screenshots/player.jpg) | ![歌词](screenshots/lrc.jpg) |

| 个人库 | 搜索页 | 歌单详情 |
|:------:|:------:|:--------:|
| ![我的](screenshots/library.jpg) | ![搜索](screenshots/search.jpg) | ![歌单](screenshots/playlist.jpg) |


---

## ✨ 核心功能

### 🎵 音乐播放

- **多音质切换** — 标准 (128K) / 高品质 (320K) / 无损 (FLAC) 三种音质
- **智能降级** — 播放失败时自动降级到更低音质重试，保证播放连续性
- **后台播放** — 支持 Android 通知栏控制及锁屏播放
- **播放模式** — 列表循环 / 随机播放 / 单曲循环
- **倍速播放** — 支持 0.5x ~ 3.0x 变速播放
- **音频均衡器** — 16 种预设，分为音乐风格和使用场景，附用途、声音变化和强度调节；入口：播放页右上角「···」→「音效」→「均衡器」→「预设」
- **低音增强** — 0~100% 强度可调
- **定时停止** — 支持按时间或当前歌曲播放完毕后自动停止

### 音效预设说明

- 音乐风格：平直、流行、摇滚、人声、低音、古典、电子、爵士、R&B、抒情。
- 使用场景：低频收敛、高频柔和、小音量补偿、外放清晰、夜间轻听、车内清晰（通用）。
- 预设按设备实际频率点映射，强度 0–100% 可调并保存；选择预设会重设低音增强和动态处理，手动调节频段后显示为自定义。
- Android 9+ 优先使用统一的输入增益、均衡器、动态压缩和限幅处理链。夜间轻听和车内清晰使用不同压缩参数；设备不支持时提示仅应用均衡器，兼容模式降低增益保留余量。
- 当前只在 Android 提供这些音效。软件均衡不能补齐扬声器物理低频、消除车内路噪或替代车型声学校准；音效仍需在真实手机和输出设备上试听验证。
- 爵士、R&B、抒情的参考曲线来自 [Huawei OHAudioSuite 官方预设](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/audio-suite-effects)，不代表华为对本应用或设备的认证。

### 🎤 歌词

- **逐字歌词** — 支持 KRC 格式的逐字高亮歌词
- **歌词翻译** — 支持翻译和罗马音显示
- **桌面歌词** — 桌面端悬浮歌词窗口
- **歌词交互** — 单击歌词立即定位并显示圆角选中底色，拖动浏览后也可直接单击跳转；暂停时同步定位
- **歌词排版与控制** — 紧凑的左对齐排版（普通行 20、当前行 22，保留系统字体缩放），底部常驻播放/暂停及切歌按钮
- **自定义背景** — 首页、我的、设置与播放页同步显示，重新选图立即更新并保存到下次启动

### 🔍 搜索与发现

- **多平台搜索** — 默认聚合酷狗 + 网易云结果，也可单独搜索；每个来源最多 30 首，逐条标注来源，接口失败可单独重试。搜索到歌曲不代表该平台允许完整播放。
- **歌手歌曲** — 播放页顶部固定「歌手名 ›」，点击进入歌手页；合唱可选择歌手，歌曲支持热门／最新排序和分页加载。歌手页当前展示酷狗曲库，其他来源按歌手名称查找。
- **歌曲评论** — 显示酷狗评论来源、点赞数和时间；支持默认顺序，以及对已加载评论按点赞数、最新／最早排序。当前 API 不提供全量评论排序，排序模式可手动加载更多后一起重排。
- **搜索建议** — 实时搜索联想
- **热搜关键词** — 分类展示热门搜索
- **搜索历史** — 本地保存，支持标签式快捷搜索
- **每日推荐** — 保留上游每日推荐；登录恢复、重新登录、账号切换及下拉刷新时重新请求。各模块独立显示刷新状态，失败保留本账号缓存，不会定时自动更换上游内容。
- **首页刷新** — 「猜你喜欢」卡片和「推荐歌单」标题旁提供刷新，显示进度及结果反馈；其他模块保持启动、登录变化和下拉刷新时请求上游。
- **猜你喜欢** — 使用酷狗私人 FM，每批最多 12 首；上游常见每次只返回 5 首，客户端最多请求 6 次补齐并去重，补取失败或重复过多时保留实际数量。
- **推荐歌曲** — 六组卡片位于母带精选下方，分别请求 `/top/card?card_id=1…6`；首页刷新会替换内容，是否有新歌由上游决定，没有固定的客户端轮换定时器。
- **为你推荐** — 首页右上卡片，每批最多 15 首，点卡片开始播放并立即打开播放页；从每日推荐、新歌、推荐卡片和私人 FM 建立候选池，右上角可换一批，优先未展示内容并按账号保存近期展示记录。首页不重复展开歌曲列表，完整队列在播放页查看。
- **会员信息** — 分开展示会员类型、平台提供的有效期和今日福利记录；概念版会员等专项权益不再被主 VIP 标记掩盖，查询失败显示未知状态。
- **推荐歌单** — 热门歌单浏览
- **FM 电台** — 推荐电台 + 分类电台

### 📚 音乐库管理

- **本地音频兼容性** — 扫描会跳过已识别的 MGG2/MFLAC/QMC、KGM、NCM 等加密音频，并提供跳过文件明细；不会删除原文件。请用来源软件播放此类文件，或换用普通 MP3、FLAC 等音频后重新扫描。修改后缀不能解除加密。

- **歌单管理** — 创建 / 收藏 / 重命名 / 排序 / 批量删除
- **歌单分享** — 一键复制歌单歌曲列表到剪贴板
- **歌单导入** — 通过 ID 导入他人歌单
- **QQ / 网易云歌单导入** — 粘贴公开歌单分享链接，按歌名、歌手、版本和时长匹配酷狗曲库；QQ 歌名保留 Live 等版本信息，未匹配时补充按歌名搜索。仍未匹配的歌曲可点击「选择匹配」，核对歌手、专辑和时长后补入目标歌单。重复导入会跳过已有歌曲。
- **歌单内搜索** — 快速查找歌单中的歌曲
- **自动歌单封面** — 自建及导入歌单使用最近加入且有封面的歌曲，按账号缓存；增删、继续导入后更新，收藏的外部歌单和专辑保留原封面。
- **收藏歌曲** — 我喜欢 / 收藏管理
- **云盘** — 个人云盘音乐存储
- **专辑商店** — 新专辑浏览

### 📥 下载与缓存

- **下载管理** — 支持并发下载、断点续传、进度追踪
- **播放缓存** — 自动缓存播放过的歌曲，LRU 策略上限 300MB
- **数据缓存** — SWR（Stale-While-Revalidate）策略，分级 TTL
- **缓存可视化** — 数据缓存 / 下载 / 播放缓存大小查看与清理

### 🎨 个性化

- **Material You** — 支持 Dynamic Color，8 种预设种子色
- **深色模式** — 跟随系统或手动切换
- **自定义背景** — 支持从相册选取图片作为全局背景，可调透明度
- **自定义 API** — 支持配置自定义 API 地址

### 📊 数据统计

- **播放历史** — 最近播放歌曲记录（最近 500 首）
- **播放统计** — 累计播放次数、听歌时长
- **Top 榜单** — 最常听歌手 / 歌曲 Top 10

---

## 🏗️ 技术栈

| 类别 | 技术 |
|---|---|
| **框架** | Flutter (SDK ^3.11.5) |
| **语言** | Dart |
| **音频播放** | `just_audio` — 低延迟音频引擎 |
| **后台播放** | `audio_service` — 通知栏控制 & 后台保活 |
| **音频焦点** | `audio_session` — 系统级音频焦点管理 |
| **HTTP** | `http` (API 请求) + `dio` (文件下载) |
| **持久化** | `shared_preferences` — 设置 & 缓存 |
| **状态管理** | `ChangeNotifier` + `AnimatedBuilder`（原生方案） |
| **路由** | Navigator 1.0 |
| **设计系统** | Material 3 (Material You) |
| **代码规范** | `flutter_lints` |

---

## 📐 架构设计

```
┌─────────────────────────────────────┐
│              UI Layer               │
│   Pages · Widgets · AppTheme        │
├─────────────────────────────────────┤
│           Controllers               │
│   Auth · Player · Download · Theme  │  ← ChangeNotifier
├─────────────────────────────────────┤
│            Services                 │
│   MusicApi · CacheService           │
│   DownloadService · AudioHandler    │
├─────────────────────────────────────┤
│              Core                   │
│   ApiClient (HTTP + 重试 + Session) │
├─────────────────────────────────────┤
│             Config                  │
│   AppConfig · Models                │
└─────────────────────────────────────┘
```

- **分层清晰** — UI → Controller → Service → Core，单向依赖
- **手动 DI** — 构造函数注入，无第三方 DI 框架
- **SWR 缓存** — 先返回缓存数据，后台刷新，失败回退缓存
- **自动重试** — 网络请求指数退避重试（2 次，500ms/1s）
- **Session 管理** — `X-Kg-Session-Id` 持久化，自动恢复登录

---

## 🚀 快速开始

### 环境要求

- Flutter SDK >= 3.11.5
- Dart SDK >= 3.11.5
- Android Studio / VS Code
- 目标平台对应的 SDK

### 安装与运行

```bash
# 克隆仓库
git clone <repo-url>
cd kgka_music_hl

# 安装依赖
flutter pub get

# 运行（选择目标平台）
flutter run          # 自动检测设备
flutter run -d android
flutter run -d ios
flutter run -d windows
flutter run -d macos
flutter run -d linux
flutter run -d chrome
```

### 编译环境变量

| 变量 | 说明 | 默认值 |
|---|---|---|
| `KA_MUSIC_API_BASE_URL` | 自定义默认 API 地址 | `https://music.api.hoilai.cn` |
| `KA_MUSIC_DEBUG_LYRICS` | 启用歌词调试日志 | `true` |

```bash
# 编译时指定环境变量示例
flutter run --dart-define=KA_MUSIC_API_BASE_URL=https://your-api.com
```

---

## 📁 项目结构

```
lib/
├── main.dart                 # 应用入口
├── assets/
│   └── logo.jpg              # App Logo
├── config/
│   └── app_config.dart       # 全局配置（API 地址、缓存大小等）
├── core/
│   └── api_client.dart       # HTTP 客户端（重试、Session）
├── controllers/
│   ├── auth_controller.dart  # 登录认证
│   ├── player_controller.dart# 播放引擎
│   ├── download_controller.dart # 下载管理
│   └── theme_controller.dart # 主题管理
├── models/
│   ├── music_models.dart     # 音乐领域模型
│   └── app_version.dart      # 版本更新模型
├── services/
│   ├── music_api.dart        # API 接口封装
│   ├── cache_service.dart    # 数据缓存（SWR）
│   ├── download_service.dart # 文件下载服务
│   ├── music_audio_handler.dart # 后台音频服务
│   └── ...                   # 其他服务
└── ui/
    ├── app_theme.dart        # 主题定义
    ├── adaptive_layout.dart  # 响应式布局
    ├── pages/                # 页面
    │   ├── home_page.dart    # 首页
    │   ├── player_page.dart  # 播放器
    │   ├── library_page.dart # 我的
    │   ├── search_page.dart  # 搜索
    │   └── ...               # 其他页面
    └── widgets/              # 可复用组件
        ├── mini_player.dart  # 迷你播放栏
        ├── artwork.dart      # 封面组件
        └── ...               # 其他组件
```

---

## 📝 更新日志

详细的版本更新日志请查看 [update.md](update.md)。

**v2.0.5** 主要更新：

- 播放历史 & 统计页面
- 搜索历史、缓存管理可视化
- 歌单排序 & 批量删除 & 分享 & 导入
- 智能音质降级 & 网络自动重试
- 封面加载 Shimmer 动画

---

## 📄 许可证

本项目仅供学习交流使用，请勿用于商业用途。

---

<p align="center">
  <sub>Made with XiaoMai and Flutter</sub>
</p>

### 备用服务评估（2026-10-12）

本轮已实现双平台聚合搜索，尚未配置同平台的自动故障切换。

| 验证项目 | 结果与边界 |
| --- | --- |
| 现有酷狗入口 `music.api.hoilai.cn` | 对公开关键词「小王」的只读搜索返回 HTTP 200 和歌曲列表，本次约 1.07 秒；单次成功不能证明长期稳定性 |
| 现有网易云入口 `wyy.music.api.hoilai.cn` | 同词搜索返回 HTTP 200、业务码 200 和歌曲列表，本次约 1.21 秒；仅验证检索，未验证每首歌的完整播放权限 |
| 同曲库备用服务 | 可评估独立部署 [KuGouMusicApi](https://github.com/MakcRe/KuGouMusicApi)，但现有 App 后端的接口包装和会话头不一定与其直接兼容。需用真实备用地址验证搜索、歌曲详情、播放地址、登录会话隔离、超时和 5xx 故障恢复后再接入 |
| 扩大曲库 | 网易云搜索已接入聚合；可评估独立部署 [NeteaseCloudMusicApiEnhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced)。新增平台和同平台容灾分开验收，元数据匹配不等于获得音频播放权 |

两个现有入口同属 `hoilai.cn`，当前未确认其基础设施相互独立。未添加未经验证的公共备用地址，也未新增 QQ 音乐播放源。后续切换不得把原服务的会话头自动发送给无关服务；收藏、领福利等写操作不进行自动重放。
