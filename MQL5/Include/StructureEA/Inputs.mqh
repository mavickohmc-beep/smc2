//+------------------------------------------------------------------+
//| Inputs.mqh — All input declarations + enums for StructureEA     |
//+------------------------------------------------------------------+
#ifndef STRUCTURE_EA_INPUTS_MQH
#define STRUCTURE_EA_INPUTS_MQH

//=== Enums ==========================================================

enum ENUM_SWING_METHOD
{
   SWING_PIVOT   = 0, // Pivot/Fractal (Left+Right bars)
   SWING_THRESH  = 1  // Threshold (window + min pips)
};

enum ENUM_BREAK_RULE
{
   BREAK_CLOSE        = 0, // Close beyond level
   BREAK_WICK         = 1, // Wick beyond level
   BREAK_CLOSE_BUFFER = 2  // Close beyond level + buffer
};

enum ENUM_EARLY_CHOCH_MODE
{
   EARLY_OFF             = 0, // Disabled
   EARLY_PARTIAL_BREAK   = 1, // Partial break (close beyond level - smaller buffer)
   EARLY_RETEST_FAILURE  = 2, // Retest failure after BOS
   EARLY_MICRO_STRUCTURE = 3  // Micro-structure flip
};

//=== [General] ======================================================

input group              "=== General ==="
input ENUM_TIMEFRAMES    StructureTF          = PERIOD_H1;   // Timeframe for structure evaluation
input int                LookbackBars         = 300;         // Max closed bars to scan
input bool               UseOnlyClosedBars    = true;        // Use only closed bars (shift>=1)
input bool               EnableDebugLogs      = false;       // Print debug messages
input bool               EnableChartObjects   = true;        // Draw swings/BOS/CHoCH on chart

//=== [Swing Detection] ==============================================

input group              "=== Swing Detection ==="
input ENUM_SWING_METHOD  SwingMethod          = SWING_PIVOT; // Swing detection method

// Method A – Pivot/Fractal
input int                PivotLeft            = 5;           // Pivot: bars to the left
input int                PivotRight           = 5;           // Pivot: bars to the right

// Method B – Threshold
input int                CandleCompareWindow  = 5;           // Threshold: comparison window (bars)
input double             MinSwingPips         = 5.0;         // Threshold: min pips from surrounding bars

// ATR filter (0 = disabled)
input double             MinSwingATRMult      = 0.0;         // ATR mult for min swing size (0=off)
input int                ATRPeriod            = 14;          // ATR period

// Merge nearby swings
input bool               MergeNearbySwings    = false;       // Merge swings within distance
input double             MergeDistancePips    = 10.0;        // Merge distance in pips

//=== [Break Detection: BOS/CHoCH] ===================================

input group              "=== Break Detection ==="
input ENUM_BREAK_RULE    BreakRule            = BREAK_CLOSE; // What constitutes a break
input double             BreakBufferPips      = 0.0;         // Extra buffer beyond swing level (pips)
input int                BreakConfirmBars     = 1;           // Consecutive closes needed to confirm
input int                MaxBarsToConfirmBreak= 3;           // Abandon pending break after N bars
input bool               RequireBodyCloseBeyond = false;     // Require candle body (not wick) close
input double             MinBreakBodyPips     = 0.0;         // Min body size beyond level (pips)

//=== [CHoCH Early-Trigger] ==========================================

input group              "=== CHoCH Early Trigger ==="
input ENUM_EARLY_CHOCH_MODE EarlyChochMode   = EARLY_OFF;   // Early CHoCH mode
input double             EarlyBufferPips      = 2.0;         // Partial-break: smaller buffer (pips)
input int                RetestWindowBars     = 5;           // Retest-failure: window bars after BOS
input double             RetestFailurePips    = 3.0;         // Retest-failure: pips back inside level
input int                MicroPivotLeft       = 2;           // Micro-structure: pivot left
input int                MicroPivotRight      = 2;           // Micro-structure: pivot right
input double             MicroMinSwingPips    = 2.0;         // Micro-structure: min swing pips

//=== [Trading] ======================================================

input group              "=== Trading ==="
input double             Lots                 = 0.01;        // Fixed lot size
input int                MaxSlippagePoints    = 30;          // Max slippage in points
input ulong              MagicNumber          = 20240101;    // EA magic number
input bool               AllowBuy             = true;        // Allow BUY orders
input bool               AllowSell            = true;        // Allow SELL orders
input bool               CloseAndReverseOnChoch = true;      // Close+reverse on CHoCH
input bool               UseEmergencyStop     = false;       // Enable emergency stop loss
input double             EmergencyStopPips    = 200.0;       // Emergency stop distance (pips)
input bool               TradeOnNewBarOnly    = true;        // Only trade at bar open
input int                MaxSpreadPoints      = 30;          // Skip if spread > this (points)
input int                MinBarsBetweenTrades = 1;           // Minimum bars between trades

#endif // STRUCTURE_EA_INPUTS_MQH
