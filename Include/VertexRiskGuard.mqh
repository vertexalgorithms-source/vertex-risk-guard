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
//|    choose, closes the positions it is responsible for. Closes    |
//|    that fail are retried every few seconds while it is stopped.  |
//|  - Saves its state in terminal global variables, so a restart    |
//|    of the terminal or the chart does not reset the day.          |
//|                                                                  |
//| What it does NOT do                                              |
//|  - It cannot prevent losses from gaps, slippage or a terminal    |
//|    that is switched off. Prices can move past a limit before     |
//|    the next check.                                               |
//|  - It does not know your prop firm's exact rules. Set the limits |
//|    below your firm's, and check how your firm measures them.     |
//+------------------------------------------------------------------+
#property copyright "Vertex Algorithms"
#property link      "https://vertexalgorithms.com"

#include <Trade/Trade.mqh>

//--- why trading was stopped (saved as a number, because terminal global variables hold doubles)
enum ENUM_VXRG_REASON
  {
   VXRG_NONE     = 0,
   VXRG_DAILY    = 1,
   VXRG_TOTAL_DD = 2
  };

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
   ENUM_VXRG_REASON  m_reason;
   uint              m_lastCloseTry;      // GetTickCount() of the last close attempt
   CTrade            m_trade;

   string            Key(const string name) { return m_prefix + name; }

   datetime          Now()
     {
      //--- In the Strategy Tester, TimeCurrent() follows the simulated time.
      //--- Live, TimeTradeServer() keeps moving even when no ticks arrive.
      return MQLInfoInteger(MQL_TESTER) ? TimeCurrent() : TimeTradeServer();
     }

   datetime          CurrentDayStart()
     {
      datetime now = Now();
      MqlDateTime t;
      TimeToStruct(now, t);
      datetime midnight = now - (t.hour * 3600 + t.min * 60 + t.sec);
      datetime reset    = midnight + m_resetHour * 3600;
      return (now >= reset) ? reset : reset - 86400;
     }

   void              Save()
     {
      GlobalVariableSet(Key("dayStart"),  (double)m_dayStart);
      GlobalVariableSet(Key("dayEquity"), m_dayStartEquity);
      GlobalVariableSet(Key("halted"),    m_halted ? 1.0 : 0.0);
      GlobalVariableSet(Key("reason"),    (double)m_reason);
      GlobalVariablesFlush();                       // write now, not only at shutdown
     }

   void              Load()
     {
      m_dayStart       = GlobalVariableCheck(Key("dayStart"))  ? (datetime)GlobalVariableGet(Key("dayStart")) : 0;
      m_dayStartEquity = GlobalVariableCheck(Key("dayEquity")) ? GlobalVariableGet(Key("dayEquity")) : 0.0;
      m_halted         = GlobalVariableCheck(Key("halted"))    ? (GlobalVariableGet(Key("halted")) > 0.5) : false;
      m_reason         = GlobalVariableCheck(Key("reason"))    ? (ENUM_VXRG_REASON)(int)GlobalVariableGet(Key("reason")) : VXRG_NONE;
     }

   void              StartNewDay(const datetime dayStart)
     {
      m_dayStart       = dayStart;
      m_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      m_halted         = false;                     // a new day lifts the daily stop ...
      m_reason         = VXRG_NONE;
      Save();
      PrintFormat("RiskGuard: new trading day, start equity %.2f", m_dayStartEquity);
     }

   bool              IsOwn()
     {
      return (m_magic == 0 || PositionGetInteger(POSITION_MAGIC) == m_magic);
     }

   int               CountOwnPositions()
     {
      int n = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
         if(PositionGetTicket(i) > 0 && IsOwn())
            n++;
      return n;
     }

   void              CloseOwnPositions()
     {
      m_lastCloseTry = GetTickCount();
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !IsOwn())
            continue;
         //--- true only means the request was sent; the result code says whether it was executed
         if(!m_trade.PositionClose(ticket) || m_trade.ResultRetcode() != TRADE_RETCODE_DONE)
            PrintFormat("RiskGuard: could not close #%I64u, retcode %u (%s), will retry",
                        ticket, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
        }
     }

   void              Halt(const ENUM_VXRG_REASON reason, const double pct)
     {
      if(m_halted)
         return;
      m_halted = true;
      m_reason = reason;
      Save();
      PrintFormat("RiskGuard: trading stopped (%s, %.2f%%)", Reason(), pct);
      if(m_closeOnBreach)
         CloseOwnPositions();
     }

public:
                     CVertexRiskGuard(void) : m_dayStartEquity(0.0), m_dayStart(0), m_halted(false),
                                              m_reason(VXRG_NONE), m_lastCloseTry(0) {}

   //--- Call once from OnInit(). Returns false for impossible settings.
   bool              Init(const double maxDailyLossPct, const double maxTotalDDPct, const double startBalance,
                          const int resetHourServer, const long magic, const bool closeOnBreach)
     {
      if(maxDailyLossPct <= 0 || maxDailyLossPct >= 100 || maxTotalDDPct <= 0 || maxTotalDDPct >= 100)
         return false;
      if(startBalance <= 0 || resetHourServer < 0 || resetHourServer > 23 || magic < 0)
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
      if(m_halted)
         PrintFormat("RiskGuard: restored a stopped state (%s)", Reason());
      Update();
      return true;
     }

   //--- Call on every tick, and from OnTimer() so it also checks between ticks.
   void              Update()
     {
      datetime dayStart = CurrentDayStart();
      if(dayStart != m_dayStart || m_dayStartEquity <= 0)
         StartNewDay(dayStart);

      double equity  = AccountInfoDouble(ACCOUNT_EQUITY);
      double dayLoss = (m_dayStartEquity - equity) / m_dayStartEquity * 100.0;
      double totalDD = (m_startBalance - equity) / m_startBalance * 100.0;

      if(totalDD >= m_maxTotalDDPct)
         Halt(VXRG_TOTAL_DD, totalDD);
      else
         if(dayLoss >= m_maxDailyLossPct)
            Halt(VXRG_DAILY, dayLoss);
      //--- A breached maximum drawdown is checked again right after each new day starts,
      //--- so it keeps trading stopped for as long as equity stays below the limit.

      //--- While stopped, keep trying to close what is still open (at most every 5 seconds).
      //--- This covers closes rejected by the broker, a closed market or disabled Algo Trading.
      if(m_halted && m_closeOnBreach && GetTickCount() - m_lastCloseTry >= 5000 && CountOwnPositions() > 0)
         CloseOwnPositions();
     }

   bool              TradingAllowed() { return !m_halted; }
   double            DailyLossPct()   { return m_dayStartEquity > 0 ? (m_dayStartEquity - AccountInfoDouble(ACCOUNT_EQUITY)) / m_dayStartEquity * 100.0 : 0.0; }
   double            DayStartEquity() { return m_dayStartEquity; }
   string            Reason()
     {
      switch(m_reason)
        {
         case VXRG_DAILY:    return "daily loss limit reached";
         case VXRG_TOTAL_DD: return "maximum drawdown reached";
         default:            return "";
        }
     }
  };
//+------------------------------------------------------------------+
