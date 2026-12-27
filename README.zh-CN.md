# <img src="icon.svg" width="38" alt="" align="absmiddle"> dsh-skydive-lite-plugin

[English](README.md) · **简体中文**

在桌面悬浮栏里和 DeepSeek Harness 对话，让它在当前窗口圈出重点、写下旁注，或直接操作电脑。

适用于 Apple 芯片 Mac · [在 GitHub Releases 下载插件](https://github.com/WhyChaos/dsh-skydive-lite-plugin/releases)

## 演示

> 实机录屏，部分片段已加速。

[![实录节选，从悬浮栏启动、屏幕标注到移动金星和绘制圣诞树](docs/demo/preview.gif)](docs/demo/index.html)

[完整演示（2 分 37 秒）](docs/demo/index.html) · 下载 HTML 后用浏览器打开，可离线分章播放。

`00:00` 启动与标注 · `00:15` 金星选位 · `00:33` 雪夜找不同 · `00:43` 排查代码 · `01:10` 绘制圣诞树

## 架构

```text
DeepSeek Harness Agent ↔ 桌面悬浮栏
├─ 插件交互
│  ├─ guide_say   气泡与旁注
│  └─ guide_mark  圈选、下划线、箭头
└─ 内置 Computer Use（cua）
   └─ 观察窗口、点击、拖动、输入
```
