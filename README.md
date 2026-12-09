# 龙虎灯 · 灯与人

随保生大帝入山采药，为村庄制灯守夜，再走进今日同安灯坊，亲手为龙虎灯添彩。

一款基于 [Phaser](https://phaser.io) 的网页交互叙事作品（1440×936，建议横屏体验），围绕闽南「龙虎灯」非遗技艺展开：采药、制药、守夜、制灯，最后抵达今日灯坊。

## 在线体验

**https://cyan2910.github.io/longhudeng/**

## 本地运行

无需构建，也无需提前安装额外运行环境。

### 一键启动（推荐）

- **macOS**：双击 [`启动-Mac.command`](./启动-Mac.command)（若首次拦截，右键选择「打开」即可）。
- **Windows**：双击 [`启动-Windows.bat`](./启动-Windows.bat)。

启动后会自动开启支持视频流媒体 `Range` 请求的本地 HTTP 服务，并打开浏览器访问 `http://127.0.0.1:5174/`（进入网页后先循环播放片头视频《长明》，点击屏幕任意位置进入交互体验）。更多细节见 [`使用说明.txt`](./使用说明.txt)。

### 命令行手动启动

不要直接双击 `index.html`（音频、视频、模型和浏览器安全限制要求 HTTP 环境）：

- Node.js：

  ```bash
  node server/server.mjs
  ```

- Python 3（内置支持视频 Range 请求）：

  ```bash
  python3 server/server.py
  ```

游戏进度保存在浏览器本地存储中；清除站点数据或更换浏览器会重新开始。

## 目录结构

```
index.html          入口页面（含片头循环视频与交互入口）
启动-Mac.command    macOS 一键启动脚本
启动-Windows.bat    Windows 一键启动脚本
使用说明.txt        本地部署说明
server/             跨平台本地 HTTP 服务（支持 Range 视频流）
assets/             构建产物（JS/CSS）、片头视频与图片素材
media/audio/        音效与背景音乐（m4a）
media/ending/       结局 3D 场景素材（含 lantern-blessings.glb）
第三方许可/          Phaser、three.js 的开源许可文本
```

## 技术

- [Phaser 3](https://phaser.io)（MIT License）— 2D 交互与叙事场景
- [three.js](https://threejs.org)（MIT License）— 结局 3D 灯笼场景
- Vite 构建的纯静态站点，无后端、无追踪

## 版权

本作品的美术、音频、文案与设计内容版权归作者所有。「第三方许可」目录内是所含开源库的完整许可文本。
