//+------------------------------------------------------------------+
//| Trading.mqh — Order/position management for StructureEA        |
//+------------------------------------------------------------------+
#ifndef STRUCTURE_EA_TRADING_MQH
#define STRUCTURE_EA_TRADING_MQH

#include "Inputs.mqh"
#include "Utils.mqh"
#include "Structure.mqh"

#include <Trade\Trade.mqh>

//=== State ===========================================================

CTrade  g_Trade;
int     g_BarsSinceLastTrade = 999;  // bars elapsed since last trade
int     g_LastTradeBar       = -1;   // ChartGetInteger bar index of last trade

//=== Init ============================================================

void TradingInit()
{
   g_Trade.SetExpertMagicNumber(MagicNumber);
   g_Trade.SetDeviationInPoints((ulong)MaxSlippagePoints);
   g_Trade.SetTypeFilling(ORDER_FILLING_IOC);
   g_Trade.LogLevel(LOG_LEVEL_ERRORS);
}

//=== Position queries ================================================

bool HasOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == (long)MagicNumber &&
         PositionGetString(POSITION_SYMBOL) == _Symbol)
         return true;
   }
   return false;
}

ENUM_POSITION_TYPE GetPositionType()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == (long)MagicNumber &&
         PositionGetString(POSITION_SYMBOL) == _Symbol)
         return (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   }
   return (ENUM_POSITION_TYPE)-1;
}

double GetPositionOpenPrice()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == (long)MagicNumber &&
         PositionGetString(POSITION_SYMBOL) == _Symbol)
         return PositionGetDouble(POSITION_PRICE_OPEN);
   }
   return 0.0;
}

//=== Close position ==================================================

bool ClosePosition()
{
   bool closed = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == (long)MagicNumber &&
         PositionGetString(POSITION_SYMBOL) == _Symbol)
      {
         if(g_Trade.PositionClose(ticket))
         {
            closed = true;
            InfoLog("Position closed ticket=" + IntegerToString(ticket));
         }
         else
         {
            WarnLog("Failed to close position ticket=" + IntegerToString(ticket) +
                    " err=" + IntegerToString(GetLastError()));
         }
      }
   }
   return closed;
}

//=== Set emergency stop (if enabled) =================================

bool SetEmergencyStop(ulong ticket, ENUM_POSITION_TYPE posType)
{
   if(!UseEmergencyStop || EmergencyStopPips <= 0.0) return true;

   double stopDist = PipsToPrice(EmergencyStopPips);
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double sl = 0.0;

   if(posType == POSITION_TYPE_BUY)
      sl = NormalisePrice(openPrice - stopDist);
   else
      sl = NormalisePrice(openPrice + stopDist);

   // Only set SL if not already set (or if worse than current)
   double currentSL = PositionGetDouble(POSITION_SL);
   if(posType == POSITION_TYPE_BUY)
   {
      if(currentSL > 0.0 && currentSL >= sl) return true; // already protected
   }
   else
   {
      if(currentSL > 0.0 && currentSL <= sl) return true;
   }

   if(!g_Trade.PositionModify(ticket, sl, 0.0))
   {
      WarnLog("Failed to set emergency SL: " + IntegerToString(GetLastError()));
      return false;
   }
   DebugLog("Emergency SL set at " + DoubleToString(sl, _Digits));
   return true;
}

//=== Apply emergency stop to existing positions ======================

void ApplyEmergencyStops()
{
   if(!UseEmergencyStop) return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == (long)MagicNumber &&
         PositionGetString(POSITION_SYMBOL) == _Symbol)
      {
         ENUM_POSITION_TYPE pt =
            (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         SetEmergencyStop(ticket, pt);
      }
   }
}

//=== Open position ===================================================

bool OpenBuy()
{
   if(!AllowBuy) return false;
   if(!SpreadOK())
   {
      DebugLog("Spread too wide, skip BUY");
      return false;
   }

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double sl  = 0.0;
   // Emergency SL pre-set on order only if needed (otherwise SL=0 per spec)
   if(UseEmergencyStop && EmergencyStopPips > 0.0)
      sl = NormalisePrice(ask - PipsToPrice(EmergencyStopPips));

   bool ok = g_Trade.Buy(Lots, _Symbol, ask, sl, 0.0, "StructureEA BUY");
   if(ok)
   {
      InfoLog("BUY opened lots=" + DoubleToString(Lots, 2) +
              " price=" + DoubleToString(ask, _Digits));
      g_BarsSinceLastTrade = 0;
   }
   else
      WarnLog("BUY failed: " + IntegerToString(GetLastError()));

   return ok;
}

bool OpenSell()
{
   if(!AllowSell) return false;
   if(!SpreadOK())
   {
      DebugLog("Spread too wide, skip SELL");
      return false;
   }

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sl  = 0.0;
   if(UseEmergencyStop && EmergencyStopPips > 0.0)
      sl = NormalisePrice(bid + PipsToPrice(EmergencyStopPips));

   bool ok = g_Trade.Sell(Lots, _Symbol, bid, sl, 0.0, "StructureEA SELL");
   if(ok)
   {
      InfoLog("SELL opened lots=" + DoubleToString(Lots, 2) +
              " price=" + DoubleToString(bid, _Digits));
      g_BarsSinceLastTrade = 0;
   }
   else
      WarnLog("SELL failed: " + IntegerToString(GetLastError()));

   return ok;
}

//=== Main decision function ==========================================
// Called on each new bar (after structure has been evaluated).
// event: the structure event detected this bar (may be STRUCT_NONE).

void OnStructureEvent(const StructureEvent &ev)
{
   g_BarsSinceLastTrade++;

   // Check MinBarsBetweenTrades
   bool canTrade = (g_BarsSinceLastTrade >= MinBarsBetweenTrades);

   bool hasPos  = HasOpenPosition();
   ENUM_POSITION_TYPE posType = GetPositionType();

   //--- CHoCH → close current position and possibly reverse
   if(ev.type == STRUCT_CHOCH)
   {
      if(hasPos)
      {
         bool shouldClose =
            (ev.direction == TREND_BEAR && posType == POSITION_TYPE_BUY) ||
            (ev.direction == TREND_BULL && posType == POSITION_TYPE_SELL);

         if(shouldClose)
         {
            ClosePosition();
            hasPos  = false;
            g_BarsSinceLastTrade = 0;

            if(CloseAndReverseOnChoch && canTrade)
            {
               if(ev.direction == TREND_BEAR) OpenSell();
               else                           OpenBuy();
            }
            return;
         }
      }
      else if(canTrade)
      {
         // No position but CHoCH → open in new direction
         if(ev.direction == TREND_BULL) OpenBuy();
         else                           OpenSell();
         return;
      }
   }

   //--- BOS → if no position, open in trend direction
   if(ev.type == STRUCT_BOS)
   {
      if(!hasPos && canTrade)
      {
         if(ev.direction == TREND_BULL) OpenBuy();
         else                           OpenSell();
         return;
      }
   }

   //--- No event but trend is known and no position → open
   if(ev.type == STRUCT_NONE && !hasPos && canTrade && g_Trend != TREND_UNKNOWN)
   {
      if(g_Trend == TREND_BULL) OpenBuy();
      else                      OpenSell();
   }

   // Apply emergency stops to existing positions
   ApplyEmergencyStops();
}

#endif // STRUCTURE_EA_TRADING_MQH
