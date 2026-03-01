# StructureEA — MetaTrader 5 Market Structure Expert Advisor

A fully optimisable MQL5 Expert Advisor that detects **Break of Structure (BOS)** and **Change of Character (CHoCH)** on any selectable timeframe using swing high/low analysis.

---

## Table of Contents

1. [What the EA Does](#what-the-ea-does)
2. [Definitions](#definitions)
3. [Full Input Reference](#full-input-reference)
4. [How to Run Optimisation in MT5 Strategy Tester](#optimisation)
5. [Known Limitations / Edge Cases](#known-limitations)

---

## What the EA Does

StructureEA performs three jobs on each new closed bar of the chosen `StructureTF` timeframe:

1. **Swing Detection** — identifies confirmed swing highs and swing lows using one of two configurable methods (pivot/fractal style, or threshold style).
2. **Structure Evaluation** — determines whether a BOS or CHoCH has occurred relative to the current trend state. Supports optional early CHoCH detection.
3. **Trade Management** — opens a position in the detected structure direction, and closes it only when a CHoCH signals a reversal (or the optional emergency stop is hit).

All parameters at every stage are `input` variables, making every aspect optimisable in MT5 Strategy Tester.

---

## Definitions

### Swing High
A candle at bar index `s` (closed, shift >= 1) is a **swing high** if:
- **Pivot method**: `high[s]` is strictly greater than all `high` values within `PivotLeft` bars to its left *and* `PivotRight` bars to its right.
- **Threshold method**: `high[s]` exceeds every `high` within a `CandleCompareWindow` on each side by at least `MinSwingPips`.

### Swing Low
Symmetric to swing high using `low` values (strictly lowest within the window).

### BOS — Break of Structure
A BOS is a **trend-continuation** signal:
- In a **BULL** trend: price breaks **above** the most recent confirmed swing high.
- In a **BEAR** trend: price breaks **below** the most recent confirmed swing low.

The break is evaluated using the configured `BreakRule`:
- `BREAK_CLOSE` — the bar's close must exceed the swing level.
- `BREAK_WICK` — the bar's wick must exceed the swing level.
- `BREAK_CLOSE_BUFFER` — the close must exceed the level by `BreakBufferPips`.

`BreakConfirmBars` consecutive bars satisfying the rule are required before confirming. If confirmation is not achieved within `MaxBarsToConfirmBreak` bars, the pending break is abandoned.

### CHoCH — Change of Character
A CHoCH is a **reversal** signal:
- In a **BULL** trend: price breaks **below** the most recent confirmed swing low.
- In a **BEAR** trend: price breaks **above** the most recent confirmed swing high.

The same `BreakRule`, `BreakBufferPips`, and `BreakConfirmBars` apply.

When `EarlyChochMode` is not `EARLY_OFF`, CHoCH can be signalled before the full break threshold is met:

| Mode | Trigger |
|------|---------|
| `EARLY_PARTIAL_BREAK` | Close beyond `level +/- EarlyBufferPips` (a smaller threshold) |
| `EARLY_RETEST_FAILURE` | After a BOS, price retests broken level and closes back inside by `RetestFailurePips` within `RetestWindowBars` |
| `EARLY_MICRO_STRUCTURE` | Minor pivot structure flips direction before main structure does |

### Trend State Machine

```
UNKNOWN --(first BOS/CHoCH in either direction)--> BULL or BEAR
BULL    --(CHoCH: break below last swing low)----> BEAR
BEAR    --(CHoCH: break above last swing high)---> BULL
```

The trend starts as `UNKNOWN` and is resolved on the first confirmed structural break.

---

## Full Input Reference

### General

| Input | Default | Description |
|-------|---------|-------------|
| `StructureTF` | `PERIOD_H1` | Timeframe on which to evaluate structure |
| `LookbackBars` | `300` | Number of closed bars to include in swing scan |
| `UseOnlyClosedBars` | `true` | Only use confirmed closed bars (shift >= 1) — prevents repainting |
| `EnableDebugLogs` | `false` | Print verbose debug messages to the Experts log |
| `EnableChartObjects` | `true` | Draw swing marks, BOS/CHoCH labels, and trend label on chart |

### Swing Detection

| Input | Default | Description |
|-------|---------|-------------|
| `SwingMethod` | `SWING_PIVOT` | Detection method: `SWING_PIVOT` (fractal style) or `SWING_THRESH` (threshold style) |
| `PivotLeft` | `5` | Pivot method: bars to the LEFT that must be lower (for high) or higher (for low) |
| `PivotRight` | `5` | Pivot method: bars to the RIGHT that must be lower/higher |
| `CandleCompareWindow` | `5` | Threshold method: number of bars on each side to compare |
| `MinSwingPips` | `5.0` | Threshold method: minimum price advantage over surrounding bars |
| `MinSwingATRMult` | `0.0` | Require swing size >= ATR x this multiplier (0 = disabled) |
| `ATRPeriod` | `14` | ATR period used for `MinSwingATRMult` filter |
| `MergeNearbySwings` | `false` | Merge swing points of the same type within `MergeDistancePips` |
| `MergeDistancePips` | `10.0` | Merge threshold in pips |

### Break Detection

| Input | Default | Description |
|-------|---------|-------------|
| `BreakRule` | `BREAK_CLOSE` | What constitutes a break: close, wick, or close+buffer |
| `BreakBufferPips` | `0.0` | Additional pips beyond level required for `BREAK_CLOSE_BUFFER` |
| `BreakConfirmBars` | `1` | Consecutive bars beyond level needed to confirm break |
| `MaxBarsToConfirmBreak` | `3` | Abandon pending break if not confirmed within this many bars |
| `RequireBodyCloseBeyond` | `false` | Body (not wick) must close beyond the level |
| `MinBreakBodyPips` | `0.0` | Minimum body extension beyond level in pips |

### CHoCH Early-Trigger

| Input | Default | Description |
|-------|---------|-------------|
| `EarlyChochMode` | `EARLY_OFF` | Early CHoCH mode (`EARLY_OFF`, `EARLY_PARTIAL_BREAK`, `EARLY_RETEST_FAILURE`, `EARLY_MICRO_STRUCTURE`) |
| `EarlyBufferPips` | `2.0` | Partial-break mode: smaller buffer than full `BreakBufferPips` |
| `RetestWindowBars` | `5` | Retest-failure mode: bars after BOS to watch for retest |
| `RetestFailurePips` | `3.0` | Retest-failure mode: pips back inside level that signals failure |
| `MicroPivotLeft` | `2` | Micro-structure mode: left pivot for minor swings |
| `MicroPivotRight` | `2` | Micro-structure mode: right pivot for minor swings |
| `MicroMinSwingPips` | `2.0` | Micro-structure mode: minimum pips for minor swing |

### Trading

| Input | Default | Description |
|-------|---------|-------------|
| `Lots` | `0.01` | Fixed lot size for all orders |
| `MaxSlippagePoints` | `30` | Maximum allowed slippage in points |
| `MagicNumber` | `20240101` | Unique identifier for EA orders |
| `AllowBuy` | `true` | Allow opening BUY positions |
| `AllowSell` | `true` | Allow opening SELL positions |
| `CloseAndReverseOnChoch` | `true` | Close existing position and open reverse on CHoCH |
| `UseEmergencyStop` | `false` | Enable an emergency stop loss (disabled by default) |
| `EmergencyStopPips` | `200.0` | Emergency stop distance in pips (only active when `UseEmergencyStop=true`) |
| `TradeOnNewBarOnly` | `true` | Process logic only on new bar open (recommended) |
| `MaxSpreadPoints` | `30` | Skip trading if current spread exceeds this many points |
| `MinBarsBetweenTrades` | `1` | Minimum bars between consecutive trades (prevents churning) |

---

## Optimisation

### Quick Start in MT5 Strategy Tester

1. Open **MetaEditor** and compile `MQL5/Experts/StructureEA/StructureEA.mq5`.
2. In MT5, open **View -> Strategy Tester** (Ctrl+R).
3. Set:
   - **Expert Advisor**: `StructureEA`
   - **Symbol**: your chosen instrument (e.g. EURUSD)
   - **Period**: any — the EA internally uses `StructureTF`
   - **Model**: `Every tick based on real ticks` for highest accuracy, or `Open prices only` for fast passes
   - **Date range**: minimum 6 months recommended
4. In the **Inputs** tab, tick the parameters you want to optimise and set their ranges.
5. In the **Optimisation** tab, select:
   - **Optimisation criterion**: `Custom max` — the EA returns Profit Factor from `OnTester()`
   - Or use `Profit Factor` directly from the built-in set
6. Click **Start** (green play with grid icon).

### Recommended Optimisation Parameters (first pass)

| Parameter | Range | Step |
|-----------|-------|------|
| `PivotLeft` | 2-10 | 1 |
| `PivotRight` | 2-10 | 1 |
| `BreakConfirmBars` | 1-3 | 1 |
| `BreakBufferPips` | 0-5 | 0.5 |
| `MinSwingPips` | 3-15 | 1 |
| `EarlyChochMode` | 0-3 | 1 |
| `EarlyBufferPips` | 1-5 | 0.5 |
| `MinBarsBetweenTrades` | 0-5 | 1 |

### Interpreting Results

- **Profit Factor > 1.5** with **>= 100 trades** is a reasonable initial filter.
- Sort results by Profit Factor descending and check Drawdown % for robustness.
- Walk-forward test any promising parameter sets on out-of-sample data before live use.

---

## File Structure

```
MQL5/
+-- Experts/
|   +-- StructureEA/
|       +-- StructureEA.mq5        <- Main EA file (compile this)
+-- Include/
    +-- StructureEA/
        +-- Inputs.mqh              <- All input declarations + enums
        +-- Utils.mqh               <- Pip helpers, logging, chart drawing
        +-- Swings.mqh              <- Swing detection (pivot + threshold)
        +-- Structure.mqh           <- BOS/CHoCH state machine
        +-- Trading.mqh             <- Order/position management
```

---

## Known Limitations / Edge Cases

1. **Trend initialisation lag** — The trend starts as `UNKNOWN` and requires a confirmed BOS or CHoCH before the first trade. On very short test periods this may reduce trade count.

2. **Pivot right-edge lag** — With `SWING_PIVOT`, a swing is only confirmed after `PivotRight` bars have formed to its right. Higher `PivotRight` values mean later confirmation but fewer false swings. This is intentional and prevents repainting.

3. **Multi-bar confirmation race** — If `BreakConfirmBars > 1`, a fast reversal can both trigger and invalidate the pending break within `MaxBarsToConfirmBreak` bars, resulting in no event. Reduce `BreakConfirmBars` or `MaxBarsToConfirmBreak` if this causes missed signals.

4. **Single position only** — The EA enforces at most one open position (netting-compatible). On hedging accounts, set MT5 account type correctly; the position-check logic uses magic number filtering.

5. **No regular SL/TP** — Positions are held until CHoCH or the optional emergency stop. Drawdowns can be large if structure signals are infrequent. Always use `UseEmergencyStop=true` in live trading or at least test with realistic drawdown limits.

6. **Early CHoCH noise** — `EARLY_PARTIAL_BREAK` and `EARLY_MICRO_STRUCTURE` modes can produce more signals. Optimise `EarlyBufferPips` and micro pivot settings carefully; tighter buffers increase noise, wider buffers reduce the early advantage.

7. **Retest-failure timing** — `EARLY_RETEST_FAILURE` requires price to both reach the broken level *and* close back inside, all within `RetestWindowBars`. On very fast-moving instruments this window may need to be larger.

8. **Spread/slippage** — Strategy Tester spread can differ from live spread. Set `MaxSpreadPoints` conservatively in live use.

9. **Symbol digit handling** — The EA detects 5-digit and 3-digit symbols automatically (pip = point x 10). Exotic symbols with non-standard digit counts should be tested and `MinSwingPips` values adjusted manually.

10. **Memory** — `MAX_SWINGS = 500` is hard-coded. With very small `PivotLeft/Right` on liquid instruments, the list may fill quickly; increase the constant in `Swings.mqh` if needed.