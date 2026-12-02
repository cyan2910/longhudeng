# 龙虎灯 · 灯与人

随保生大帝入山采药，为村庄制灯守夜，再走进今日同安灯坊，亲手为龙虎灯添彩。

一款基于 [Phaser](https://phaser.io) 的网页交互叙事作品（1440×936，建议横屏体验），围绕闽南「龙虎灯」非遗技艺展开：采药、制药、守夜、制灯，最后抵达今日灯坊。

## 在线体验

**https://cyan2910.github.io/longhudeng/**

## 本地运行

无需构建，任选一种方式通过本地 HTTP 服务打开即可（不要直接双击 `index.html`，音频、模型和浏览器安全限制要求 HTTP 环境）：

- Python（macOS / Windows / Linux 自带或易装）：

  ```bash
  cd 本目录
  python3 -m http.server 5174
  ```

  然后浏览器打开 http://127.0.0.1:5174/

- Node.js：

  ```bash
  npx serve .
  ```

游戏进度保存在浏览器本地存储中；清除站点数据或更换浏览器会重新开始。

## 目录结构

```
index.html          入口页面
assets/             构建产物（JS/CSS）与图片素材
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
