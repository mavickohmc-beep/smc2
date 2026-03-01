//+------------------------------------------------------------------+
//| Structure.mqh — BOS/CHoCH state machine                        |
//+------------------------------------------------------------------+
#ifndef STRUCTURE_EA_STRUCTURE_MQH
#define STRUCTURE_EA_STRUCTURE_MQH

#include "Inputs.mqh"
#include "Utils.mqh"
#include "Swings.mqh"

//=== State types ====================================================

enum ENUM_TREND { TREND_UNKNOWN = 0, TREND_BULL = 1, TREND_BEAR = -1 };
enum ENUM_STRUCT_EVENT { STRUCT_NONE = 0, STRUCT_BOS = 1, STRUCT_CHOCH = 2 };

struct StructureEvent
{
   ENUM_STRUCT_EVENT type;
   ENUM_TREND        direction; // direction of the break
   double            level;     // swing level that was broken
   datetime          barTime;   // time of confirming bar
   bool              isEarly;   // true if triggered by early rule
};

//=== State variables ================================================

ENUM_TREND        g_Trend           = TREND_UNKNOWN;

// Key structural levels used for break detection
double            g_LastHighLevel   = 0.0;  // swing high to watch in bull trend (for CHoCH)
double            g_LastLowLevel    = 0.0;  // swing low  to watch in bear trend (for CHoCH)
double            g_BosHighLevel    = 0.0;  // swing high to watch in bear trend (for BOS)
double            g_BosLowLevel     = 0.0;  // swing low  to watch in bull trend (for BOS)
datetime          g_LastHighTime    = 0;
datetime          g_LastLowTime     = 0;

// Pending break tracking (for multi-bar confirmation)
bool              g_PendingBreak    = false;
ENUM_TREND        g_PendingDir      = TREND_UNKNOWN;
ENUM_STRUCT_EVENT g_PendingType     = STRUCT_NONE;
double            g_PendingLevel    = 0.0;
int               g_PendingBarsOK   = 0;   // consecutive bars confirming
int               g_PendingBarsWait = 0;   // bars elapsed since break started
bool              g_PendingIsEarly  = false;
datetime          g_PendingBarTime  = 0;

// Last confirmed events (to prevent double-fire)
datetime          g_LastBosTime     = 0;
datetime          g_LastChochTime   = 0;
ENUM_TREND        g_LastBosDir      = TREND_UNKNOWN;
ENUM_TREND        g_LastChochDir    = TREND_UNKNOWN;

// Retest-failure tracking
bool              g_RetestActive    = false;
double            g_RetestLevel     = 0.0;
ENUM_TREND        g_RetestDir       = TREND_UNKNOWN;  // direction of original BOS
int               g_RetestBarsElapsed = 0;

//=== Break evaluation ===============================================

// Returns true if bar at shift s constitutes a "break" of 'level' in 'dir'
// dir: TREND_BULL = break above, TREND_BEAR = break below
bool IsBreak(const double &high[], const double &low[],
             const double &open[], const double &close[],
             int s, double level, ENUM_TREND dir, double bufferPrice)
{
   bool brk = false;

   if(dir == TREND_BULL)
   {
      double threshold = level + bufferPrice;
      if(BreakRule == BREAK_CLOSE || BreakRule == BREAK_CLOSE_BUFFER)
         brk = close[s] > threshold;
      else // BREAK_WICK
         brk = high[s] > threshold;

      if(brk && RequireBodyCloseBeyond)
      {
         double bodyHigh = MathMax(open[s], close[s]);
         brk = bodyHigh > threshold;
      }
      if(brk && MinBreakBodyPips > 0.0)
      {
         double bodyHigh = MathMax(open[s], close[s]);
         brk = (bodyHigh - threshold) >= PipsToPrice(MinBreakBodyPips);
      }
   }
   else // TREND_BEAR
   {
      double threshold = level - bufferPrice;
      if(BreakRule == BREAK_CLOSE || BreakRule == BREAK_CLOSE_BUFFER)
         brk = close[s] < threshold;
      else // BREAK_WICK
         brk = low[s] < threshold;

      if(brk && RequireBodyCloseBeyond)
      {
         double bodyLow = MathMin(open[s], close[s]);
         brk = bodyLow < threshold;
      }
      if(brk && MinBreakBodyPips > 0.0)
      {
         double bodyLow = MathMin(open[s], close[s]);
         brk = (threshold - bodyLow) >= PipsToPrice(MinBreakBodyPips);
      }
   }
   return brk;
}

//=== Chart drawing ==================================================

void DrawStructureEvent(const StructureEvent &ev)
{
   if(!EnableChartObjects) return;
   string prefix = (ev.type == STRUCT_BOS) ? "SEA_BOS_" : "SEA_CHOCH_";
   string name   = prefix + TimeToString(ev.barTime, TIME_DATE|TIME_MINUTES);
   string lbl    = (ev.type == STRUCT_BOS) ? "BOS" : (ev.isEarly ? "eCHoCH" : "CHoCH");
   color  clr    = (ev.direction == TREND_BULL) ? clrLime : clrRed;
   if(ev.isEarly) clr = (ev.direction == TREND_BULL) ? clrAqua : clrMagenta;

   DrawLabel(name, ev.barTime, ev.level, lbl, clr);
   DebugLog(lbl + " @ " + DoubleToString(ev.level, _Digits) +
            " dir=" + (ev.direction == TREND_BULL ? "BULL" : "BEAR") +
            " t=" + TimeToString(ev.barTime));
}

void UpdateTrendLabel()
{
   if(!EnableChartObjects) return;
   string name = "SEA_TREND";
   string txt  = "Trend: ";
   color  clr  = clrGray;
   if(g_Trend == TREND_BULL) { txt += "BULLISH"; clr = clrLime; }
   else if(g_Trend == TREND_BEAR) { txt += "BEARISH"; clr = clrRed; }
   else txt += "UNKNOWN";

   if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
   ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetString(0,  name, OBJPROP_TEXT,      txt);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE,  10);
   ObjectSetInteger(0, name, OBJPROP_CORNER,    CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 10);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 20);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,false);
}

//=== Level management ===============================================

// After a new swing scan, refresh the key structural levels
// Strategy:
//  - Use the 2nd most-recent swing high as BOS level in BEAR (BosHighLevel)
//  - Use the 2nd most-recent swing low  as BOS level in BULL (BosLowLevel)
//  - Use the most-recent swing high as CHoCH level in BULL (LastHighLevel)
//  - Use the most-recent swing low  as CHoCH level in BEAR (LastLowLevel)
void RefreshLevels()
{
   SwingPoint sh0, sh1, sl0, sl1;
   bool hasH0 = GetSwingByTypeIndex(SWING_HIGH, 0, sh0);
   bool hasH1 = GetSwingByTypeIndex(SWING_HIGH, 1, sh1);
   bool hasL0 = GetSwingByTypeIndex(SWING_LOW,  0, sl0);
   bool hasL1 = GetSwingByTypeIndex(SWING_LOW,  1, sl1);

   if(hasH0) { g_LastHighLevel = sh0.price; g_LastHighTime = sh0.barTime; }
   if(hasL0) { g_LastLowLevel  = sl0.price; g_LastLowTime  = sl0.barTime; }
   if(hasH1)   g_BosHighLevel  = sh1.price;
   if(hasL1)   g_BosLowLevel   = sl1.price;
}

//=== Main structure evaluation ======================================

// Called once per new closed bar.  Returns the event detected (or STRUCT_NONE).
StructureEvent EvaluateStructure(const double &high[], const double &low[],
                                  const double &open[], const double &close[],
                                  const datetime &time[], int total)
{
   StructureEvent result;
   result.type      = STRUCT_NONE;
   result.direction = TREND_UNKNOWN;
   result.level     = 0;
   result.barTime   = 0;
   result.isEarly   = false;

   // We evaluate bar s=1 (most recent closed bar)
   int s = 1;
   if(s >= total) return result;

   double bufPrice = PipsToPrice(BreakBufferPips);

   //--- Handle pending multi-bar confirmation ---
   if(g_PendingBreak)
   {
      g_PendingBarsWait++;

      // Check if confirmation still holds
      bool stillBreaking = IsBreak(high, low, open, close, s,
                                   g_PendingLevel,
                                   g_PendingDir, bufPrice);

      if(stillBreaking)
      {
         g_PendingBarsOK++;
         if(g_PendingBarsOK >= BreakConfirmBars)
         {
            // Confirmed!
            g_PendingBreak = false;
            result.type      = g_PendingType;
            result.direction = g_PendingDir;
            result.level     = g_PendingLevel;
            result.barTime   = time[s];
            result.isEarly   = g_PendingIsEarly;

            // Update state
            g_Trend = g_PendingDir;
            if(result.type == STRUCT_BOS)
               g_LastBosTime = time[s];
            else
               g_LastChochTime = time[s];

            DrawStructureEvent(result);
            UpdateTrendLabel();
            RefreshLevels();
            return result;
         }
      }
      else
      {
         // Break failed (closed back inside)
         if(g_PendingBarsWait >= MaxBarsToConfirmBreak)
         {
            DebugLog("Pending break abandoned after " +
                     IntegerToString(g_PendingBarsWait) + " bars");
            g_PendingBreak = false;
         }
      }
      // If confirmation in progress, don't start another pending break
      if(g_PendingBreak) return result;
   }

   //--- No pending break → check for new break events ---

   // === CHoCH detection (reversal signals) ===
   // In BULL trend: CHoCH if price breaks last swing LOW downward
   // In BEAR trend: CHoCH if price breaks last swing HIGH upward
   // In UNKNOWN trend: pick whichever fires first (initial trend determination)

   if(g_Trend == TREND_BULL || g_Trend == TREND_UNKNOWN)
   {
      if(g_LastLowLevel > 0.0 && g_LastLowTime > 0 &&
         time[s] > g_LastLowTime)
      {
         if(IsBreak(high, low, open, close, s,
                    g_LastLowLevel, TREND_BEAR, bufPrice))
         {
            // Prevent double-fire
            if(time[s] != g_LastChochTime)
            {
               if(BreakConfirmBars <= 1)
               {
                  // Immediate confirmation
                  g_Trend         = TREND_BEAR;
                  g_LastChochTime = time[s];
                  g_LastChochDir  = TREND_BEAR;
                  result.type      = STRUCT_CHOCH;
                  result.direction = TREND_BEAR;
                  result.level     = g_LastLowLevel;
                  result.barTime   = time[s];
                  DrawStructureEvent(result);
                  UpdateTrendLabel();
                  RefreshLevels();
                  return result;
               }
               else
               {
                  g_PendingBreak    = true;
                  g_PendingDir      = TREND_BEAR;
                  g_PendingType     = STRUCT_CHOCH;
                  g_PendingLevel    = g_LastLowLevel;
                  g_PendingBarsOK   = 1;
                  g_PendingBarsWait = 1;
                  g_PendingIsEarly  = false;
                  g_PendingBarTime  = time[s];
                  return result;
               }
            }
         }
      }
   }

   if(g_Trend == TREND_BEAR || g_Trend == TREND_UNKNOWN)
   {
      if(g_LastHighLevel > 0.0 && g_LastHighTime > 0 &&
         time[s] > g_LastHighTime)
      {
         if(IsBreak(high, low, open, close, s,
                    g_LastHighLevel, TREND_BULL, bufPrice))
         {
            if(time[s] != g_LastChochTime)
            {
               if(BreakConfirmBars <= 1)
               {
                  g_Trend         = TREND_BULL;
                  g_LastChochTime = time[s];
                  g_LastChochDir  = TREND_BULL;
                  result.type      = STRUCT_CHOCH;
                  result.direction = TREND_BULL;
                  result.level     = g_LastHighLevel;
                  result.barTime   = time[s];
                  DrawStructureEvent(result);
                  UpdateTrendLabel();
                  RefreshLevels();
                  return result;
               }
               else
               {
                  g_PendingBreak    = true;
                  g_PendingDir      = TREND_BULL;
                  g_PendingType     = STRUCT_CHOCH;
                  g_PendingLevel    = g_LastHighLevel;
                  g_PendingBarsOK   = 1;
                  g_PendingBarsWait = 1;
                  g_PendingIsEarly  = false;
                  g_PendingBarTime  = time[s];
                  return result;
               }
            }
         }
      }
   }

   // === BOS detection (trend continuation) ===
   // In BULL trend: BOS when price breaks last BOS swing HIGH upward
   // In BEAR trend: BOS when price breaks last BOS swing LOW downward
   if(g_Trend == TREND_BULL && g_BosLowLevel > 0.0)
   {
      // BOS in bull: price should break a HIGHER swing high
      if(g_LastHighLevel > 0.0 && g_LastHighTime > 0 &&
         time[s] > g_LastHighTime)
      {
         if(IsBreak(high, low, open, close, s,
                    g_LastHighLevel, TREND_BULL, bufPrice))
         {
            if(time[s] != g_LastBosTime)
            {
               if(BreakConfirmBars <= 1)
               {
                  g_LastBosTime = time[s];
                  g_LastBosDir  = TREND_BULL;
                  result.type      = STRUCT_BOS;
                  result.direction = TREND_BULL;
                  result.level     = g_LastHighLevel;
                  result.barTime   = time[s];
                  DrawStructureEvent(result);
                  RefreshLevels();
                  // Retest tracking reset
                  g_RetestActive = true;
                  g_RetestLevel  = g_LastHighLevel;
                  g_RetestDir    = TREND_BULL;
                  g_RetestBarsElapsed = 0;
                  return result;
               }
               else
               {
                  g_PendingBreak    = true;
                  g_PendingDir      = TREND_BULL;
                  g_PendingType     = STRUCT_BOS;
                  g_PendingLevel    = g_LastHighLevel;
                  g_PendingBarsOK   = 1;
                  g_PendingBarsWait = 1;
                  g_PendingIsEarly  = false;
                  g_PendingBarTime  = time[s];
                  return result;
               }
            }
         }
      }
   }

   if(g_Trend == TREND_BEAR && g_BosHighLevel > 0.0)
   {
      if(g_LastLowLevel > 0.0 && g_LastLowTime > 0 &&
         time[s] > g_LastLowTime)
      {
         if(IsBreak(high, low, open, close, s,
                    g_LastLowLevel, TREND_BEAR, bufPrice))
         {
            if(time[s] != g_LastBosTime)
            {
               if(BreakConfirmBars <= 1)
               {
                  g_LastBosTime = time[s];
                  g_LastBosDir  = TREND_BEAR;
                  result.type      = STRUCT_BOS;
                  result.direction = TREND_BEAR;
                  result.level     = g_LastLowLevel;
                  result.barTime   = time[s];
                  DrawStructureEvent(result);
                  RefreshLevels();
                  g_RetestActive = true;
                  g_RetestLevel  = g_LastLowLevel;
                  g_RetestDir    = TREND_BEAR;
                  g_RetestBarsElapsed = 0;
                  return result;
               }
               else
               {
                  g_PendingBreak    = true;
                  g_PendingDir      = TREND_BEAR;
                  g_PendingType     = STRUCT_BOS;
                  g_PendingLevel    = g_LastLowLevel;
                  g_PendingBarsOK   = 1;
                  g_PendingBarsWait = 1;
                  g_PendingIsEarly  = false;
                  g_PendingBarTime  = time[s];
                  return result;
               }
            }
         }
      }
   }

   //--- Early CHoCH logic ---
   if(EarlyChochMode != EARLY_OFF)
      result = CheckEarlyCHoCH(high, low, open, close, time, total);

   return result;
}

//=== Early CHoCH Logic ==============================================

StructureEvent CheckEarlyCHoCH(const double &high[], const double &low[],
                                 const double &open[], const double &close[],
                                 const datetime &time[], int total)
{
   StructureEvent result;
   result.type    = STRUCT_NONE;
   result.isEarly = true;
   int s = 1;

   // ---- Mode A: Partial break ----------------------------------------
   if(EarlyChochMode == EARLY_PARTIAL_BREAK)
   {
      double earlyBuf = PipsToPrice(EarlyBufferPips);

      // CHoCH in BULL: early if close breaks below lastLow + earlyBuf
      if(g_Trend == TREND_BULL && g_LastLowLevel > 0.0)
      {
         double partialThresh = g_LastLowLevel - earlyBuf; // easier to break
         bool earlyBreak = (close[s] < partialThresh);
         if(earlyBreak && time[s] != g_LastChochTime)
         {
            g_Trend         = TREND_BEAR;
            g_LastChochTime = time[s];
            result.type      = STRUCT_CHOCH;
            result.direction = TREND_BEAR;
            result.level     = g_LastLowLevel;
            result.barTime   = time[s];
            DrawStructureEvent(result);
            UpdateTrendLabel();
            RefreshLevels();
            return result;
         }
      }

      // CHoCH in BEAR: early if close breaks above lastHigh - earlyBuf
      if(g_Trend == TREND_BEAR && g_LastHighLevel > 0.0)
      {
         double partialThresh = g_LastHighLevel + earlyBuf;
         bool earlyBreak = (close[s] > partialThresh);
         if(earlyBreak && time[s] != g_LastChochTime)
         {
            g_Trend         = TREND_BULL;
            g_LastChochTime = time[s];
            result.type      = STRUCT_CHOCH;
            result.direction = TREND_BULL;
            result.level     = g_LastHighLevel;
            result.barTime   = time[s];
            DrawStructureEvent(result);
            UpdateTrendLabel();
            RefreshLevels();
            return result;
         }
      }
   }

   // ---- Mode B: Retest failure ---------------------------------------
   if(EarlyChochMode == EARLY_RETEST_FAILURE && g_RetestActive)
   {
      g_RetestBarsElapsed++;
      if(g_RetestBarsElapsed > RetestWindowBars)
      {
         g_RetestActive = false;
      }
      else
      {
         double failPips = PipsToPrice(RetestFailurePips);
         // After a BULL BOS, if price retests the broken high and then
         // CLOSES back below (level + failPips) → early CHoCH (BEAR)
         if(g_RetestDir == TREND_BULL)
         {
            bool retestBackInside = close[s] < (g_RetestLevel + failPips);
            bool priceReachedLevel = (high[s] >= g_RetestLevel);
            if(priceReachedLevel && retestBackInside &&
               time[s] != g_LastChochTime)
            {
               g_RetestActive  = false;
               g_Trend         = TREND_BEAR;
               g_LastChochTime = time[s];
               result.type      = STRUCT_CHOCH;
               result.direction = TREND_BEAR;
               result.level     = g_RetestLevel;
               result.barTime   = time[s];
               DrawStructureEvent(result);
               UpdateTrendLabel();
               RefreshLevels();
               return result;
            }
         }
         // After a BEAR BOS, if price retests the broken low and
         // CLOSES back above (level - failPips) → early CHoCH (BULL)
         if(g_RetestDir == TREND_BEAR)
         {
            bool retestBackInside = close[s] > (g_RetestLevel - failPips);
            bool priceReachedLevel = (low[s] <= g_RetestLevel);
            if(priceReachedLevel && retestBackInside &&
               time[s] != g_LastChochTime)
            {
               g_RetestActive  = false;
               g_Trend         = TREND_BULL;
               g_LastChochTime = time[s];
               result.type      = STRUCT_CHOCH;
               result.direction = TREND_BULL;
               result.level     = g_RetestLevel;
               result.barTime   = time[s];
               DrawStructureEvent(result);
               UpdateTrendLabel();
               RefreshLevels();
               return result;
            }
         }
      }
   }

   // ---- Mode C: Micro-structure flip --------------------------------
   if(EarlyChochMode == EARLY_MICRO_STRUCTURE)
   {
      // If micro-structure flips vs main trend → early CHoCH
      // Micro-structure BULL: last micro swing high broke above prior micro high
      // Micro-structure BEAR: last micro swing low broke below prior micro low
      SwingPoint mh0, mh1, ml0, ml1;
      bool hasH0 = GetLastMicroSwing(SWING_HIGH, mh0);
      bool hasL0 = GetLastMicroSwing(SWING_LOW,  ml0);

      if(g_Trend == TREND_BULL && hasL0 && g_LastLowLevel > 0.0)
      {
         // Micro CHoCH: micro low broke below last regular low → early BEAR
         if(mh0.price < g_LastLowLevel && time[s] != g_LastChochTime)
         {
            // Verify: micro high was already formed before this low break
            g_Trend         = TREND_BEAR;
            g_LastChochTime = time[s];
            result.type      = STRUCT_CHOCH;
            result.direction = TREND_BEAR;
            result.level     = g_LastLowLevel;
            result.barTime   = time[s];
            DrawStructureEvent(result);
            UpdateTrendLabel();
            RefreshLevels();
            return result;
         }
      }

      if(g_Trend == TREND_BEAR && hasH0 && g_LastHighLevel > 0.0)
      {
         if(ml0.price > g_LastHighLevel && time[s] != g_LastChochTime)
         {
            g_Trend         = TREND_BULL;
            g_LastChochTime = time[s];
            result.type      = STRUCT_CHOCH;
            result.direction = TREND_BULL;
            result.level     = g_LastHighLevel;
            result.barTime   = time[s];
            DrawStructureEvent(result);
            UpdateTrendLabel();
            RefreshLevels();
            return result;
         }
      }
   }

   return result;
}

//=== State reset ====================================================

void StructureReset()
{
   g_Trend           = TREND_UNKNOWN;
   g_LastHighLevel   = 0.0;
   g_LastLowLevel    = 0.0;
   g_BosHighLevel    = 0.0;
   g_BosLowLevel     = 0.0;
   g_LastHighTime    = 0;
   g_LastLowTime     = 0;
   g_PendingBreak    = false;
   g_PendingDir      = TREND_UNKNOWN;
   g_PendingType     = STRUCT_NONE;
   g_PendingLevel    = 0.0;
   g_PendingBarsOK   = 0;
   g_PendingBarsWait = 0;
   g_LastBosTime     = 0;
   g_LastChochTime   = 0;
   g_RetestActive    = false;
}

#endif // STRUCTURE_EA_STRUCTURE_MQH
