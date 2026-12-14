//+------------------------------------------------------------------+
//| VertexRiskGuard.mqh                                              |
//| A daily-loss and maximum-drawdown guard for MetaTrader 5 EAs.    |
//| MIT licence. Copyright (c) 2026 Vertex Algorithms                |
//| https://vertexalgorithms.com                                     |
//|                                                                  |
//| What it does                                                     |
//|  - Records the account equity at the start of each trading day   |
//|    (at a reset hour you set, in broker server time).             |
//|  - On every call to Update(), compares current equity (including |
//|    floating profit and loss) with that start value and with a    |
//|    fixed starting balance.                                       |
//|  - When a limit is reached, it stops new trades and, if you      |
//|    choose, closes the positions it is responsible for.           |
//|  - Saves its state in terminal global variables, so a restart    |
//|    of the terminal or the chart does not reset the day.          |
//|                                                                  |
//| What it does NOT do                                              |
//|  - It cannot prevent losses from gaps, slippage or a terminal    |
//|    that is switched off. Prices can move past a limit before     |
//|    the next tick arrives.                                        |
//|  - It does not know your prop firm's exact rules. Set the limits |
//|    below your firm's, and check how your firm measures them.     |
//+------------------------------------------------------------------+
#property copyright "Vertex Algorithms"
#property link      "https://vertexalgorithms.com"

#include <Trade/Trade.mqh>

class CVertexRiskGuard
  {
private:
   double            m_maxDailyLossPct;   // e.g. 4.0 = stop at a 4% loss for the day
   double            m_maxTotalDDPct;     // e.g. 8.0 = stop at 8% below the starting balance
   double            m_startBalance;      // the balance your drawdown limit is measured from
   int               m_resetHour;         // hour (0-23, server time) when the trading day starts
   long              m_magic;             // 0 = manage every position on the account
   bool              m_closeOnBreach;
   string            m_prefix;            // keeps the saved state of each guard separate

   double            m_dayStartEquity;
   datetime          m_dayStart;
   bool              m_halted;
   string            m_reason;
   CTrade            m_trade;

   string            Key(const string name) { return m_prefix + name; }

   datetime          CurrentDayStart()
     {
      datetime now = TimeTradeServer();             // keeps moving even without ticks
      MqlDateTime t;
      TimeToStruct(now, t);
      datetime midnight = now - (t.hour * 3600 + t.min * 60 + t.sec);
      datetime reset    = midnight + m_resetHour * 3600;
      return (now >= reset) ? reset : reset - 86400;
     }

   void              Save()
     {
      GlobalVariableSet(Key("dayStart"), (double)m_dayStart);
      GlobalVariableSet(Key("dayEquity"), m_dayStartEquity);
      GlobalVariableSet(Key("halted"), m_halted ? 1.0 : 0.0);
      GlobalVariablesFlush();                       // write now, not only at shutdown
     }

   void              Load()
     {
      m_dayStart       = GlobalVariableCheck(Key("dayStart"))  ? (datetime)GlobalVariableGet(Key("dayStart")) : 0;
      m_dayStartEquity = GlobalVariableCheck(Key("dayEquity")) ? GlobalVariableGet(Key("dayEquity")) : 0.0;
      m_halted         = GlobalVariableCheck(Key("halted"))    ? (GlobalVariableGet(Key("halted")) > 0.5) : false;
     }

   void              StartNewDay(const datetime dayStart)
     {
      m_dayStart       = dayStart;
      m_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      m_halted         = false;                     // a new day lifts the daily stop ...
      m_reason         = "";
      Save();
      PrintFormat("RiskGuard: new trading day, start equity %.2f", m_dayStartEquity);
     }

   void              CloseOwnPositions()
     {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;
         if(m_magic != 0 && PositionGetInteger(POSITION_MAGIC) != m_magic)
            continue;
         if(!m_trade.PositionClose(ticket))
            PrintFormat("RiskGuard: could not close #%I64u, retcode %u", ticket, m_trade.ResultRetcode());
        }
     }

   void              Halt(const string reason)
     {
      if(m_halted)
         return;
      m_halted = true;
      m_reason = reason;
      Save();
      PrintFormat("RiskGuard: trading stopped (%s)", reason);
      if(m_closeOnBreach)
         CloseOwnPositions();
     }

public:
                     CVertexRiskGuard(void) : m_halted(false), m_dayStart(0), m_dayStartEquity(0.0) {}

   //--- Call once from OnInit(). Returns false for impossible settings.
   bool              Init(const double maxDailyLossPct, const double maxTotalDDPct, const double startBalance,
                          const int resetHourServer, const long magic, const bool closeOnBreach)
     {
      if(maxDailyLossPct <= 0 || maxDailyLossPct >= 100 || maxTotalDDPct <= 0 || maxTotalDDPct >= 100)
         return false;
      if(startBalance <= 0 || resetHourServer < 0 || resetHourServer > 23)
         return false;
      m_maxDailyLossPct = maxDailyLossPct;
      m_maxTotalDDPct   = maxTotalDDPct;
      m_startBalance    = startBalance;
      m_resetHour       = resetHourServer;
      m_magic           = magic;
      m_closeOnBreach   = closeOnBreach;
      m_prefix          = StringFormat("VxRG_%I64d_%I64d_", AccountInfoInteger(ACCOUNT_LOGIN), magic);
      m_trade.SetExpertMagicNumber((ulong)magic);
      Load();                                       // restore today's state after a restart
      Update();
      return true;
     }

   //--- Call on every tick (and from OnTimer if you want checks between ticks).
   void              Update()
     {
      datetime dayStart = CurrentDayStart();
      if(dayStart != m_dayStart || m_dayStartEquity <= 0)
         StartNewDay(dayStart);

      double equity  = AccountInfoDouble(ACCOUNT_EQUITY);
      double dayLoss = (m_dayStartEquity - equity) / m_dayStartEquity * 100.0;
      double totalDD = (m_startBalance - equity) / m_startBalance * 100.0;

      if(totalDD >= m_maxTotalDDPct)
         Halt(StringFormat("maximum drawdown %.2f%% reached", totalDD));
      else
         if(dayLoss >= m_maxDailyLossPct)
            Halt(StringFormat("daily loss %.2f%% reached", dayLoss));
      // A breached maximum drawdown is checked again right after each new day starts,
      // so it keeps trading stopped for as long as equity stays below the limit.
     }

   //--- Check before every new entry.
   bool              TradingAllowed() { return !m_halted; }
   string            Reason()         { return m_reason; }
   double            DailyLossPct()   { return (m_dayStartEquity - AccountInfoDouble(ACCOUNT_EQUITY)) / m_dayStartEquity * 100.0; }
  };
//+------------------------------------------------------------------+
