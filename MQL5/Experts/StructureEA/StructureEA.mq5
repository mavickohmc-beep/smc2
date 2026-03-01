//+------------------------------------------------------------------+
//|                                                  StructureEA.mq5 |
//| Market Structure EA — BOS and CHoCH detection with trading      |
//| Detects Break of Structure (BOS) and Change of Character (CHoCH)|
//| on a selectable timeframe using swing highs/lows.               |
//| Fully optimisable via MT5 Strategy Tester.                      |
//+------------------------------------------------------------------+
#property copyright "StructureEA"
#property link      ""
#property version   "1.00"
#property strict
#property description "Market Structure EA — BOS/CHoCH detection and trading"

//--- Include all modules (order matters: Inputs first, then deps)
#include <StructureEA\Inputs.mqh>
#include <StructureEA\Utils.mqh>
#include <StructureEA\Swings.mqh>
#include <StructureEA\Structure.mqh>
#include <StructureEA\Trading.mqh>

//=== Internal state =================================================

datetime g_LastBarTime   = 0;   // time of last processed bar on StructureTF
int      g_TFHandle      = 0;   // not used for iBarShift (handled per-call)
bool     g_Initialised   = false;

//=== Price buffers ===================================================
// Declared globally to avoid repeated stack allocation
double g_High[], g_Low[], g_Open[], g_Close[];
datetime g_Time[];

//=== Self-check =====================================================

bool SelfCheck()
{
   bool ok = true;

   if(PivotLeft <= 0)
   {
      Print("[INIT ERROR] PivotLeft must be > 0 (got ", PivotLeft, ")");
      ok = false;
   }
   if(PivotRight <= 0)
   {
      Print("[INIT ERROR] PivotRight must be > 0 (got ", PivotRight, ")");
      ok = false;
   }
   if(LookbackBars < (PivotLeft + PivotRight + 10))
   {
      Print("[INIT ERROR] LookbackBars (", LookbackBars,
            ") is too small for PivotLeft+PivotRight+10=",
            PivotLeft + PivotRight + 10);
      ok = false;
   }
   if(LookbackBars > 5000)
   {
      Print("[INIT WARN] LookbackBars=", LookbackBars,
            " is large — may be slow on first load");
   }
   if(CandleCompareWindow <= 0)
   {
      Print("[INIT ERROR] CandleCompareWindow must be > 0");
      ok = false;
   }
   if(BreakConfirmBars < 1)
   {
      Print("[INIT ERROR] BreakConfirmBars must be >= 1");
      ok = false;
   }
   if(MaxBarsToConfirmBreak < BreakConfirmBars)
   {
      Print("[INIT ERROR] MaxBarsToConfirmBreak must be >= BreakConfirmBars");
      ok = false;
   }
   if(Lots <= 0.0)
   {
      Print("[INIT ERROR] Lots must be > 0");
      ok = false;
   }
   if(MicroPivotLeft <= 0 || MicroPivotRight <= 0)
   {
      Print("[INIT ERROR] MicroPivotLeft/Right must be > 0");
      ok = false;
   }
   if(UseEmergencyStop && EmergencyStopPips <= 0.0)
   {
      Print("[INIT ERROR] UseEmergencyStop=true but EmergencyStopPips<=0");
      ok = false;
   }
   if(MinBarsBetweenTrades < 0)
   {
      Print("[INIT ERROR] MinBarsBetweenTrades must be >= 0");
      ok = false;
   }
   if(MagicNumber == 0)
   {
      Print("[INIT WARN] MagicNumber=0 — may conflict with other EAs");
   }
   return ok;
}

//=== Helpers ========================================================

// Copy price arrays from StructureTF into global buffers
// Returns number of bars copied, or -1 on failure.
int CopyPriceBars()
{
   int bars = (int)SeriesInfoInteger(_Symbol, StructureTF, SERIES_BARS_COUNT);
   int want = MathMin(bars, LookbackBars + 20);
   if(want < 10) return -1;

   ArraySetAsSeries(g_High,  true);
   ArraySetAsSeries(g_Low,   true);
   ArraySetAsSeries(g_Open,  true);
   ArraySetAsSeries(g_Close, true);
   ArraySetAsSeries(g_Time,  true);

   int copied = CopyHigh (_Symbol, StructureTF, 0, want, g_High);
   if(copied < 5) return -1;
   CopyLow  (_Symbol, StructureTF, 0, want, g_Low);
   CopyOpen (_Symbol, StructureTF, 0, want, g_Open);
   CopyClose(_Symbol, StructureTF, 0, want, g_Close);
   CopyTime (_Symbol, StructureTF, 0, want, g_Time);

   return copied;
}

//=== OnInit =========================================================

int OnInit()
{
   Print("StructureEA v1.00 initialising on ", _Symbol, " / ",
         EnumToString(StructureTF));

   if(!SelfCheck())
      return INIT_PARAMETERS_INCORRECT;

   if(!SwingsInit())
      return INIT_FAILED;

   TradingInit();
   StructureReset();

   // Remove old chart objects
   DeleteObjectsWithPrefix("SEA_");

   g_LastBarTime  = 0;
   g_Initialised  = true;

   // Pre-populate arrays
   ArrayResize(g_High,  LookbackBars + 20);
   ArrayResize(g_Low,   LookbackBars + 20);
   ArrayResize(g_Open,  LookbackBars + 20);
   ArrayResize(g_Close, LookbackBars + 20);
   ArrayResize(g_Time,  LookbackBars + 20);

   Print("StructureEA initialised OK");
   return INIT_SUCCEEDED;
}

//=== OnDeinit =======================================================

void OnDeinit(const int reason)
{
   SwingsDeinit();
   if(EnableChartObjects)
      DeleteObjectsWithPrefix("SEA_");
   Print("StructureEA deinitialised, reason=", reason);
}

//=== New bar detection ==============================================

bool IsNewBar()
{
   datetime currentBarTime = (datetime)SeriesInfoInteger(
                              _Symbol, StructureTF, SERIES_LASTBAR_DATE);
   if(currentBarTime != g_LastBarTime)
   {
      g_LastBarTime = currentBarTime;
      return true;
   }
   return false;
}

//=== OnTick =========================================================

void OnTick()
{
   if(!g_Initialised) return;

   // Check if we have a new bar on the structure timeframe
   if(TradeOnNewBarOnly && !IsNewBar()) return;
   if(!TradeOnNewBarOnly)
   {
      // Still only process when a new bar forms to avoid O(N) each tick
      if(!IsNewBar()) return;
   }

   //--- Copy price data
   int total = CopyPriceBars();
   if(total < 10)
   {
      DebugLog("Not enough bars: " + IntegerToString(total));
      return;
   }

   //--- Scan swings (full rescan each bar — efficient because LookbackBars
   //    is bounded and arrays are pre-sized; only runs once per bar)
   DeleteObjectsWithPrefix("SEA_SH_");
   DeleteObjectsWithPrefix("SEA_SL_");
   ScanSwings(g_High, g_Low, g_Open, g_Close, g_Time, total);

   // Micro swings (only when early CHoCH micro mode active)
   if(EarlyChochMode == EARLY_MICRO_STRUCTURE)
      ScanMicroSwings(g_High, g_Low, g_Open, g_Close, g_Time, total);

   //--- Refresh structural levels from latest swings
   RefreshLevels();

   //--- Evaluate structure → detect BOS / CHoCH
   StructureEvent ev = EvaluateStructure(
                          g_High, g_Low, g_Open, g_Close, g_Time, total);

   DebugLog("Bar processed: trend=" +
            EnumToString(g_Trend) +
            " event=" + EnumToString(ev.type) +
            " swings=" + IntegerToString(g_SwingCount));

   //--- Act on structure events (trade management)
   OnStructureEvent(ev);

   //--- Refresh trend label
   UpdateTrendLabel();
}

//+------------------------------------------------------------------+
//| Strategy Tester: OnTester (optional — return custom metric)     |
//| Returning 0 uses default MT5 profit factor optimisation.        |
//+------------------------------------------------------------------+
double OnTester()
{
   // Return profit factor as the custom optimisation criterion.
   // MT5 calculates this automatically — we just expose it here
   // so the user can select "Custom max" in the tester.
   double grossProfit = TesterStatistics(STAT_GROSS_PROFIT);
   double grossLoss   = MathAbs(TesterStatistics(STAT_GROSS_LOSS));
   if(grossLoss == 0.0) return (grossProfit > 0) ? 10.0 : 0.0;
   return grossProfit / grossLoss;
}
