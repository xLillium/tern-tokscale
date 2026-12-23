<div align="center">

<img src="assets/logo.svg" alt="" width="88">

# Tokscale for Tern

**When your AI limits run out, and where the money went.**<br>
A native [Tern](https://github.com/stencil-hq/tern) block for [tokscale](https://github.com/junhoyeo/tokscale).

[![CI](https://github.com/xLillium/tern-tokscale/actions/workflows/ci.yml/badge.svg)](https://github.com/xLillium/tern-tokscale/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/xLillium/tern-tokscale?color=f0743a)](https://github.com/xLillium/tern-tokscale/releases/latest)
[![License: MIT](https://img.shields.io/github/license/xLillium/tern-tokscale?color=f0743a)](LICENSE)

<a href="https://github.com/xLillium/tern-tokscale/blob/media/film.mp4"><img src="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/preview.webp" alt="The block in motion: a limit counting down, a month of spending walked day by day, a year of days, four themes and a phone" width="880"></a>

<sub><a href="https://github.com/xLillium/tern-tokscale/blob/media/film.mp4"><b>Watch the film</b></a> · 48 s, sound on · every frame rendered by Tern itself, from <a href="film">this folder</a></sub>

</div>

## Install

You need [Tern](https://github.com/stencil-hq/tern) 1.0 or later and the tokscale CLI on your `PATH`:

```sh
npm install -g tokscale
tern plugin install github.com/xLillium/tern-tokscale
```

Open a new tab, type **Tokscale**, press <kbd>Enter</kbd>. The first scan of your session logs can take half a minute; after that the block opens on its last numbers and updates in place.

Tested on Windows and Linux. macOS runs the same code, but I haven't tried it there yet: [tell me](https://github.com/xLillium/tern-tokscale/issues) how it goes.

## Now: am I about to be cut off?

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/now-dark.webp">
  <img src="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/now-light.webp" alt="The Now page: the Claude session runs out in 50 minutes, 49 minutes before it renews; today's spending against yesterday's; the other limits on one time axis" width="880">
</picture>

The next limit to run out, on its own timeline: **solid while it lasts, hatched once it's gone**. The others share one axis below it, so you can see which agent still has room. Beside them, today's spending races yesterday's, compared at the same time of day rather than with a full day.

## Spend: where did it go?

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/spend-dark.webp">
  <img src="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/spend-light.webp" alt="The Spend page: 22 December picked in a month of bars, its projects by cost, and the sessions behind the first one" width="880">
</picture>

Pick a day or a month and the whole page is about it: projects, models, agents, sessions, down to the one session that cost the most. Costs are cut to the day you picked, so the parts always add up to the total.

## Habits: when do I work?

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/habits-dark.webp">
  <img src="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/habits-light.webp" alt="The Habits page: a sentence naming the busiest hour and weekday, a grid of the week by hour, and a year of days" width="880">
</picture>

Your week hour by hour, and a year of days. Every day opens in Spend.

## On your phone

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/phone-dark.webp">
  <img src="https://raw.githubusercontent.com/xLillium/tern-tokscale/media/phone-light.webp" alt="The block on a phone: the countdown, a month of spending, and a calendar of days" width="880">
</picture>

The same block with its own layout: a bar under your thumb, sheets that slide up, a calendar with days big enough to press. Choose **Connect from mobile…** in Tern's command palette.

## Keys

| Key | |
| --- | --- |
| <kbd>N</kbd> <kbd>S</kbd> <kbd>H</kbd> | Now, Spend, Habits |
| <kbd>L</kbd> | Every limit |
| <kbd>1</kbd> – <kbd>4</kbd> | Today, 7 days, month, all time |
| <kbd>←</kbd> <kbd>→</kbd> | The day or month before, after |
| <kbd>↑</kbd> <kbd>↓</kbd> <kbd>Enter</kbd> | Pick a line, open it |
| <kbd>Tab</kbd> | By project, model, agent, session |
| <kbd>R</kbd> <kbd>Esc</kbd> | Refresh, back |

**Open Tokscale TUI** in the command palette (<kbd>Ctrl</kbd> <kbd>Alt</kbd> <kbd>Shift</kbd> <kbd>Z</kbd>) starts tokscale's own interface in a new tab.

## What it does with your data

- **It only reads.** It runs `tokscale graph`, `hourly`, `sessions` and `usage`, and never `submit`.
- **Limits come from your providers.** `tokscale usage` asks them with the sign-ins your agents already have, every 5 minutes while a block is open. Everything else is read from logs on this computer.
- **Emails and account ids are dropped** as soon as they arrive. The last numbers are kept in Tern's plugin data folder so the block opens at once.
- **Costs are estimates** at list prices, not what a subscription bills you.
- **A forecast is a straight line.** It takes your average pace since the limit's window began, and says so when a provider gives no renewal date.

## How it works

```mermaid
flowchart LR
    logs[("session logs")] --> cli["tokscale CLI"]
    providers(["providers"]) --> cli
    cli -- JSON --> store["lib/store<br>loads, keeps, refreshes"]
    store --> insight["lib/insight<br>forecasts, comparisons"]
    insight --> views["views/<br>now · spend · habits"]
    views --> block["host.luau<br>one block, any size"]
```

All Luau and CSS, no build step and no dependencies beyond the CLI. Layout follows the space the block has, not the device, so a narrow split and a phone are both first-class. It takes every color from your theme.

## Develop

`demo/` holds a stand-in for tokscale that makes up a busy year, so you can work on the block, and show it, without any of your own numbers:

```sh
git clone https://github.com/xLillium/tern-tokscale && cd tern-tokscale
PATH="$PWD/demo/bin:$PATH" tern plugin test .     # every page, on demo data
luau tests/insight.luau                           # the arithmetic
```

[CONTRIBUTING.md](CONTRIBUTING.md) has the rest. Ideas and bug reports are welcome.

## Thanks

- [tokscale](https://github.com/junhoyeo/tokscale) by [@junhoyeo](https://github.com/junhoyeo) and contributors does the hard part: reading what dozens of agents write, and pricing it.
- [Tern](https://github.com/stencil-hq/tern) by [Stencil](https://stencil.so) draws all of this, film included. The film's synthesizer is from [their launch film](https://github.com/stencil-hq/tern/tree/main/lib/film/examples/launch-video).

This is a community project, not affiliated with either. [MIT](LICENSE) licensed; the film's borrowed parts keep [Stencil's MIT notice](film/LICENSE-tern).
