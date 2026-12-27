# <img src="icon.svg" width="38" alt="" align="absmiddle"> dsh-skydive-lite-plugin

**English** · [简体中文](README.zh-CN.md)

Chat with DeepSeek Harness from a floating bar on your Mac. Ask it to highlight text in the active window, add a note beside a button, or click and type for you.

For Macs with Apple silicon · [Download the plugin from GitHub Releases](https://github.com/WhyChaos/dsh-skydive-lite-plugin/releases)

## Demo

> Recorded on a Mac. Some sections have been sped up.

[![The floating bar in action, from annotating a window to moving a star and drawing a Christmas tree](docs/demo/preview.gif)](docs/demo/index.html)

Download the [full demo (2 min 37 sec)](docs/demo/index.html) and open the HTML file in your browser to watch all five chapters offline.

`00:00` Launch and annotate · `00:15` Position the star · `00:33` Spot the differences on a snowy night · `00:43` Debug the gift list · `01:10` Draw a Christmas tree

## Architecture

```text
DeepSeek Harness Agent ↔ Floating desktop bar
├─ Plugin tools
│  ├─ guide_say   Show speech bubbles and side notes
│  └─ guide_mark  Draw circles, underlines, and arrows
└─ Built-in Computer Use (cua)
   └─ Inspect windows, click, drag, and type
```
