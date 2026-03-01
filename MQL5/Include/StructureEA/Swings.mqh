//+------------------------------------------------------------------+
//| Swings.mqh — Swing high/low detection and management           |
//+------------------------------------------------------------------+
#ifndef STRUCTURE_EA_SWINGS_MQH
#define STRUCTURE_EA_SWINGS_MQH

#include "Inputs.mqh"
#include "Utils.mqh"

//=== Data types =====================================================

enum ENUM_SWING_TYPE { SWING_NONE = 0, SWING_HIGH = 1, SWING_LOW = 2 };

struct SwingPoint
{
   ENUM_SWING_TYPE type;
   double          price;
   datetime        barTime;
   int             barIndex;  // shift from current bar at detection time
   bool            confirmed;
   string          objName;   // chart object name
};

//=== Swing list =====================================================

#define MAX_SWINGS 500

SwingPoint g_Swings[];          // confirmed swing list (most-recent first)
int        g_SwingCount = 0;

// Minor / micro swings for early CHoCH micro-structure mode
SwingPoint g_MicroSwings[];
int        g_MicroSwingCount = 0;

//--- ATR buffer cache
double g_ATRBuffer[];
int    g_ATRHandle = INVALID_HANDLE;

//=== Init / Deinit ==================================================

bool SwingsInit()
{
   g_SwingCount = 0;
   g_MicroSwingCount = 0;
   ArrayResize(g_Swings,      MAX_SWINGS);
   ArrayResize(g_MicroSwings, MAX_SWINGS);

   if(MinSwingATRMult > 0.0 || EarlyChochMode == EARLY_MICRO_STRUCTURE)
   {
      g_ATRHandle = iATR(_Symbol, StructureTF, ATRPeriod);
      if(g_ATRHandle == INVALID_HANDLE)
      {
         WarnLog("SwingsInit: failed to create ATR indicator handle");
         return false;
      }
   }
   return true;
}

void SwingsDeinit()
{
   if(g_ATRHandle != INVALID_HANDLE)
   {
      IndicatorRelease(g_ATRHandle);
      g_ATRHandle = INVALID_HANDLE;
   }
}

//=== Helpers ========================================================

// Get current ATR value at shift s (returns 0 if ATR disabled/unavailable)
double GetATR(int s)
{
   if(g_ATRHandle == INVALID_HANDLE) return 0.0;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(g_ATRHandle, 0, s, 1, buf) != 1) return 0.0;
   return buf[0];
}

// Check if a new swing would duplicate an existing one
bool IsDuplicateSwing(SwingPoint &arr[], int cnt,
                      ENUM_SWING_TYPE t, datetime bt)
{
   for(int i = 0; i < cnt; i++)
      if(arr[i].type == t && arr[i].barTime == bt) return true;
   return false;
}

// Insert swing at front of array (most-recent-first order)
void InsertSwing(SwingPoint &arr[], int &cnt,
                 ENUM_SWING_TYPE t, double price,
                 datetime bt, int bidx)
{
   if(cnt >= MAX_SWINGS) cnt = MAX_SWINGS - 1; // keep array bounded
   // Shift everything right by one
   for(int i = cnt; i > 0; i--)
      arr[i] = arr[i-1];
   arr[0].type      = t;
   arr[0].price     = price;
   arr[0].barTime   = bt;
   arr[0].barIndex  = bidx;
   arr[0].confirmed = true;
   arr[0].objName   = "";
   cnt++;
}

//--- Merge nearby swings of the same type
void MergeSwings(SwingPoint &arr[], int &cnt)
{
   if(!MergeNearbySwings || cnt < 2) return;
   double distPrice = PipsToPrice(MergeDistancePips);
   bool merged = true;
   while(merged)
   {
      merged = false;
      for(int i = 0; i < cnt - 1; i++)
      {
         if(arr[i].type != arr[i+1].type) continue;
         if(MathAbs(arr[i].price - arr[i+1].price) <= distPrice)
         {
            // Keep the extremum: max for HIGH, min for LOW
            if(arr[i].type == SWING_HIGH)
               arr[i].price = MathMax(arr[i].price, arr[i+1].price);
            else
               arr[i].price = MathMin(arr[i].price, arr[i+1].price);
            // Remove arr[i+1]
            for(int j = i+1; j < cnt-1; j++)
               arr[j] = arr[j+1];
            cnt--;
            merged = true;
            break;
         }
      }
   }
}

//=== Method A: Pivot/Fractal swing detection ========================

// Returns SWING_HIGH, SWING_LOW, or SWING_NONE for bar at shift s
// Requires PivotLeft bars to the LEFT of s  →  shift s + PivotLeft
// Requires PivotRight bars to the RIGHT of s → shift s - PivotRight
// So the earliest fully-confirmed bar is at shift = PivotRight+1 (if UseOnlyClosedBars)
ENUM_SWING_TYPE PivotType(const double &high[], const double &low[],
                           int s, int total)
{
   int leftEdge  = s + PivotLeft;
   int rightEdge = s - PivotRight;
   if(leftEdge >= total || rightEdge < 0) return SWING_NONE;

   double h = high[s];
   double l = low[s];
   bool isHigh = true, isLow = true;

   // Check left bars (higher shift index = older bar in series array)
   for(int i = s+1; i <= s+PivotLeft && i < total; i++)
   {
      if(high[i] >= h) { isHigh = false; }
      if(low[i]  <= l) { isLow  = false; }
      if(!isHigh && !isLow) return SWING_NONE;
   }
   // Check right bars (lower shift = newer bar)
   for(int i = s-1; i >= s-PivotRight && i >= 0; i--)
   {
      if(high[i] >= h) { isHigh = false; }
      if(low[i]  <= l) { isLow  = false; }
      if(!isHigh && !isLow) return SWING_NONE;
   }

   if(isHigh) return SWING_HIGH;
   if(isLow)  return SWING_LOW;
   return SWING_NONE;
}

//=== Method B: Threshold swing detection ============================

ENUM_SWING_TYPE ThresholdType(const double &high[], const double &low[],
                               const double &open[], const double &close[],
                               int s, int total)
{
   int w = CandleCompareWindow;
   if(s + w >= total || s - w < 0) return SWING_NONE;

   double minPipsPrice = PipsToPrice(MinSwingPips);
   double h = high[s];
   double l = low[s];
   bool isHigh = true, isLow = true;

   for(int i = s - w; i <= s + w; i++)
   {
      if(i == s) continue;
      if(i < 0 || i >= total) continue;
      if(high[i] >= h - minPipsPrice) isHigh = false;
      if(low[i]  <= l + minPipsPrice) isLow  = false;
      if(!isHigh && !isLow) return SWING_NONE;
   }
   if(isHigh) return SWING_HIGH;
   if(isLow)  return SWING_LOW;
   return SWING_NONE;
}

//=== Draw swing on chart ============================================

void DrawSwing(SwingPoint &sw)
{
   if(!EnableChartObjects) return;
   string prefix = (sw.type == SWING_HIGH) ? "SEA_SH_" : "SEA_SL_";
   string name   = prefix + TimeToString(sw.barTime, TIME_DATE|TIME_MINUTES);
   sw.objName    = name;

   if(sw.type == SWING_HIGH)
      DrawArrow(name, sw.barTime, sw.price, 218, clrDodgerBlue, ANCHOR_BOTTOM);
   else
      DrawArrow(name, sw.barTime, sw.price, 217, clrOrange,     ANCHOR_TOP);
}

//=== Full swing scan ================================================

void ScanSwings(const double &high[], const double &low[],
                const double &open[], const double &close[],
                const datetime &time[], int total)
{
   // Determine earliest shift to consider
   // For pivot: bars PivotLeft+PivotRight+1 needed; newest confirmed = PivotRight+1
   int startShift = (SwingMethod == SWING_PIVOT)
                    ? MathMax(1, PivotRight + 1)
                    : MathMax(1, CandleCompareWindow + 1);
   int endShift = MathMin(total - PivotLeft - 1, LookbackBars);

   g_SwingCount = 0;

   for(int s = startShift; s <= endShift; s++)
   {
      ENUM_SWING_TYPE st;
      if(SwingMethod == SWING_PIVOT)
         st = PivotType(high, low, s, total);
      else
         st = ThresholdType(high, low, open, close, s, total);

      if(st == SWING_NONE) continue;

      // ATR filter
      if(MinSwingATRMult > 0.0)
      {
         double atr = GetATR(s);
         if(atr > 0.0)
         {
            // Measure swing "height" vs. neighbours
            double swingSize = 0;
            if(st == SWING_HIGH)
            {
               double nbLow = low[s];
               for(int k = MathMax(0,s-PivotRight); k <= MathMin(total-1,s+PivotLeft); k++)
                  nbLow = MathMin(nbLow, low[k]);
               swingSize = high[s] - nbLow;
            }
            else
            {
               double nbHigh = high[s];
               for(int k = MathMax(0,s-PivotRight); k <= MathMin(total-1,s+PivotLeft); k++)
                  nbHigh = MathMax(nbHigh, high[k]);
               swingSize = nbHigh - low[s];
            }
            if(swingSize < atr * MinSwingATRMult) continue;
         }
      }

      // Skip duplicates
      if(IsDuplicateSwing(g_Swings, g_SwingCount, st, time[s])) continue;

      InsertSwing(g_Swings, g_SwingCount,
                  st, (st == SWING_HIGH) ? high[s] : low[s],
                  time[s], s);
   }

   MergeSwings(g_Swings, g_SwingCount);

   // Draw all swings
   for(int i = 0; i < g_SwingCount; i++)
      DrawSwing(g_Swings[i]);
}

//=== Micro-swing scan (for early CHoCH micro-structure mode) ========

void ScanMicroSwings(const double &high[], const double &low[],
                     const double &open[], const double &close[],
                     const datetime &time[], int total)
{
   int pivL = MicroPivotLeft;
   int pivR = MicroPivotRight;
   double minPips = MicroMinSwingPips;
   double minPipsPrice = PipsToPrice(minPips);

   int startShift = MathMax(1, pivR + 1);
   int endShift   = MathMin(total - pivL - 1, LookbackBars);

   g_MicroSwingCount = 0;

   for(int s = startShift; s <= endShift; s++)
   {
      int leftEdge  = s + pivL;
      int rightEdge = s - pivR;
      if(leftEdge >= total || rightEdge < 0) continue;

      double h = high[s];
      double l = low[s];
      bool isHigh = true, isLow = true;

      for(int i = s+1; i <= s+pivL && i < total; i++)
      {
         if(high[i] >= h - minPipsPrice) isHigh = false;
         if(low[i]  <= l + minPipsPrice) isLow  = false;
      }
      for(int i = s-1; i >= s-pivR && i >= 0; i--)
      {
         if(high[i] >= h - minPipsPrice) isHigh = false;
         if(low[i]  <= l + minPipsPrice) isLow  = false;
      }

      ENUM_SWING_TYPE st = SWING_NONE;
      if(isHigh)      st = SWING_HIGH;
      else if(isLow)  st = SWING_LOW;
      if(st == SWING_NONE) continue;

      if(IsDuplicateSwing(g_MicroSwings, g_MicroSwingCount, st, time[s])) continue;
      InsertSwing(g_MicroSwings, g_MicroSwingCount,
                  st, (st == SWING_HIGH) ? high[s] : low[s],
                  time[s], s);
   }
}

//=== Accessors ======================================================

// Get most-recent confirmed swing high (shift from current bar)
bool GetLastSwingHigh(SwingPoint &out)
{
   for(int i = 0; i < g_SwingCount; i++)
      if(g_Swings[i].type == SWING_HIGH) { out = g_Swings[i]; return true; }
   return false;
}

bool GetLastSwingLow(SwingPoint &out)
{
   for(int i = 0; i < g_SwingCount; i++)
      if(g_Swings[i].type == SWING_LOW) { out = g_Swings[i]; return true; }
   return false;
}

// Get nth swing of type (0-based)
bool GetSwingByTypeIndex(ENUM_SWING_TYPE t, int idx, SwingPoint &out)
{
   int cnt = 0;
   for(int i = 0; i < g_SwingCount; i++)
   {
      if(g_Swings[i].type == t)
      {
         if(cnt == idx) { out = g_Swings[i]; return true; }
         cnt++;
      }
   }
   return false;
}

// Micro-structure: get last micro swing of given type
bool GetLastMicroSwing(ENUM_SWING_TYPE t, SwingPoint &out)
{
   for(int i = 0; i < g_MicroSwingCount; i++)
      if(g_MicroSwings[i].type == t) { out = g_MicroSwings[i]; return true; }
   return false;
}

#endif // STRUCTURE_EA_SWINGS_MQH
