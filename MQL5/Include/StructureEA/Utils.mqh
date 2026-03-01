//+------------------------------------------------------------------+
//| Utils.mqh — Logging helpers and general utilities               |
//+------------------------------------------------------------------+
#ifndef STRUCTURE_EA_UTILS_MQH
#define STRUCTURE_EA_UTILS_MQH

#include "Inputs.mqh"

//--- Pip/point helpers ----------------------------------------------

// Returns the pip value for the current symbol (handles 5/3-digit)
double PipSize()
{
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   // 5-digit FX or 3-digit JPY pairs use point*10 as one pip
   if(digits == 5 || digits == 3)
      return _Point * 10.0;
   return _Point;
}

double PipsToPrice(double pips)   { return pips * PipSize(); }
double PriceToPips(double price)  { return price / PipSize(); }

//--- Logging --------------------------------------------------------

void DebugLog(const string msg)
{
   if(EnableDebugLogs)
      Print("[DEBUG] ", msg);
}

void InfoLog(const string msg)
{
   Print("[INFO] ", msg);
}

void WarnLog(const string msg)
{
   Print("[WARN] ", msg);
}

//--- Chart object helpers -------------------------------------------

void DrawArrow(const string name, datetime t, double price,
               int arrowCode, color clr, int anchor)
{
   if(!EnableChartObjects) return;
   if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
   ObjectCreate(0, name, OBJ_ARROW, 0, t, price);
   ObjectSetInteger(0, name, OBJPROP_ARROWCODE, arrowCode);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR,    anchor);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,     1);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,false);
}

void DrawLabel(const string name, datetime t, double price,
               const string text, color clr)
{
   if(!EnableChartObjects) return;
   if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
   ObjectCreate(0, name, OBJ_TEXT, 0, t, price);
   ObjectSetString(0, name,  OBJPROP_TEXT,      text);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE,  8);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,false);
}

void DrawHLine(const string name, double price, color clr,
               ENUM_LINE_STYLE style = STYLE_DOT)
{
   if(!EnableChartObjects) return;
   if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
   ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE,     style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,     1);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,false);
}

void DeleteObjectsWithPrefix(const string prefix)
{
   if(!EnableChartObjects) return;
   int total = ObjectsTotal(0, -1, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i, -1, -1);
      if(StringFind(name, prefix) == 0)
         ObjectDelete(0, name);
   }
}

//--- Miscellaneous --------------------------------------------------

// Returns true if current spread is within MaxSpreadPoints
bool SpreadOK()
{
   long spreadPoints = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   return (MaxSpreadPoints <= 0 || spreadPoints <= MaxSpreadPoints);
}

// Normalise a price to symbol digits
double NormalisePrice(double price)
{
   return NormalizeDouble(price, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
}

#endif // STRUCTURE_EA_UTILS_MQH
