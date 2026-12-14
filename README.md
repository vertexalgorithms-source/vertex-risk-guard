# Vertex Risk Guard for MetaTrader 5

A small, free MQL5 include file that adds a **daily loss limit** and a **maximum drawdown limit** to any MT5 Expert Advisor. It is useful for prop-firm accounts and for anyone who wants a hard stop that the strategy cannot override.

Made by [Vertex Algorithms](https://vertexalgorithms.com/), a team in Pune, India that builds custom MT4/MT5 EAs, Python bots and Pine Script tools.

## What it does

- Records your equity at the start of each trading day, at a reset hour you choose, in broker server time.
- Checks equity, including floating profit and loss, on every tick and every few seconds.
- Stops new trades when the day's loss or the total drawdown reaches your limit. If you choose, it also closes the positions it guards, and keeps retrying every few seconds if a close fails (market closed, Algo Trading off, broker rejection).
- Saves its state, including why trading stopped, so restarting the terminal or the chart does not reset the day.
- It does not delete pending orders. If your EA uses them, delete them when `TradingAllowed()` returns false.

## What it does not do

- It cannot stop losses from price gaps, slippage, or a terminal or VPS that is switched off. Price can move past a limit before the next check.
- It does not know your prop firm's exact rules. Firms measure limits differently: from balance or equity, at different reset times, as static or trailing drawdown. Set your limits **below** your firm's, and read your firm's current rules.
- It does not make a strategy profitable, and it cannot guarantee that you pass or keep a funded account.

## Install

1. Copy `Include/VertexRiskGuard.mqh` into your terminal's `MQL5/Include/` folder.
2. Copy `Experts/RiskGuardExample.mq5` into `MQL5/Experts/`, open it in MetaEditor and compile it.
3. Look at the example: `Guard.Init(...)` goes in `OnInit()`, `Guard.Update()` in `OnTick()` and `OnTimer()`, and `Guard.TradingAllowed()` is checked before every new entry.

## Settings

| Input | Meaning |
|---|---|
| `InpMaxDailyLossPct` | Stop for the day when equity is this % below the day's starting equity |
| `InpMaxTotalDDPct` | Stop completely when equity is this % below the starting balance |
| `InpStartBalance` | The balance the drawdown limit is measured from |
| `InpResetHour` | The hour (0–23, broker server time) when a new trading day starts |
| `InpMagic` | Guard only positions with this magic number (0 = all positions) |
| `InpCloseOnBreach` | Close the guarded positions when a limit is reached |

Why the reset hour matters, and how daylight saving moves it, is explained in our guide [Broker server time and the daily loss reset](https://vertexalgorithms.com/blog/broker-server-time-and-daily-reset/).

## Test before you trust it

Run it on a demo account first. Restart the terminal mid-day and check that the daily loss is still counted. Change the chart timeframe and check again. Our guide [How to make an EA survive a restart](https://vertexalgorithms.com/blog/make-an-ea-survive-a-restart/) has a checklist.

## Need more?

News filters, lot caps, per-firm rule sets and trailing drawdown are things we build into custom EAs. See [prop-firm EA development](https://vertexalgorithms.com/prop-firm-ea-development/), or try the free [prop-firm drawdown calculator](https://vertexalgorithms.com/tools/prop-firm-drawdown-calculator/).

## Licence

MIT. See [LICENSE](LICENSE). Use it, change it, ship it in your own EAs.

## Disclaimer

This code is provided as is, without warranty. Trading leveraged products carries a high risk of losing money. Nothing here is investment advice. Past performance does not indicate future results.
