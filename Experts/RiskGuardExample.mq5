//+------------------------------------------------------------------+
//| RiskGuardExample.mq5                                             |
//| Shows how to use VertexRiskGuard.mqh inside your own EA.         |
//| It does not trade on its own: put your entry logic where marked. |
//| MIT licence. Copyright (c) 2026 Vertex Algorithms                |
//+------------------------------------------------------------------+
#property copyright "Vertex Algorithms"
#property link      "https://vertexalgorithms.com"
#property version   "1.00"

#include <VertexRiskGuard.mqh>

input double InpMaxDailyLossPct = 4.0;     // Stop for the day at this loss (% of day-start equity)
input double InpMaxTotalDDPct   = 8.0;     // Stop completely at this drawdown (% of start balance)
input double InpStartBalance    = 10000;   // The balance your drawdown limit is measured from
input int    InpResetHour       = 0;       // Hour the trading day starts, in broker server time
input long   InpMagic           = 240101;  // Your EA's magic number (0 = guard every position)
input bool   InpCloseOnBreach   = true;    // Close positions when a limit is reached

CVertexRiskGuard Guard;

int OnInit()
  {
   if(!Guard.Init(InpMaxDailyLossPct, InpMaxTotalDDPct, InpStartBalance, InpResetHour, InpMagic, InpCloseOnBreach))
      return INIT_PARAMETERS_INCORRECT;
   EventSetTimer(5);                        // check every 5 seconds, even without new ticks
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason) { EventKillTimer(); }

void OnTimer() { Guard.Update(); }

void OnTick()
  {
   Guard.Update();
   Comment(StringFormat("Daily loss: %.2f%%  |  Trading %s %s",
                        Guard.DailyLossPct(),
                        Guard.TradingAllowed() ? "allowed" : "STOPPED:",
                        Guard.Reason()));

   if(!Guard.TradingAllowed())
      return;

   // Your entry logic goes here. Every new trade should pass this check first.
  }
//+------------------------------------------------------------------+
