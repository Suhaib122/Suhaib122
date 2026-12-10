#ifndef NORO_RISK_ENGINE_MQH
#define NORO_RISK_ENGINE_MQH
class RiskEngine
{
private:
   double m_dailyLimit,m_ddLimit,m_dayStart,m_peak;
   datetime m_day;
public:
   void Configure(double dailyLoss,double maxDD)
   {
      m_dailyLimit=dailyLoss; m_ddLimit=maxDD;
      m_dayStart=AccountInfoDouble(ACCOUNT_EQUITY);
      m_peak=m_dayStart; m_day=0;
   }
   void Update(const string symbol,ulong magic)
   {
      MqlDateTime d; TimeToStruct(TimeTradeServer(),d);
      d.hour=0; d.min=0; d.sec=0;
      datetime today=StructToTime(d);
      double eq=AccountInfoDouble(ACCOUNT_EQUITY);
      if(today!=m_day){m_day=today; m_dayStart=eq;}
      if(eq>m_peak)m_peak=eq;
   }
   bool TradingAllowed(string &reason)
   {
      double eq=AccountInfoDouble(ACCOUNT_EQUITY);
      if(m_dayStart>0 && (m_dayStart-eq)/m_dayStart*100.0>=m_dailyLimit)
      {reason="Daily equity loss limit reached";return false;}
      if(m_peak>0 && (m_peak-eq)/m_peak*100.0>=m_ddLimit)
      {reason="Maximum equity drawdown reached";return false;}
      reason="OK"; return true;
   }
   double CalculateVolume(const string symbol,double entry,double sl,double riskPct)
   {
      double cash=AccountInfoDouble(ACCOUNT_EQUITY)*riskPct/100.0;
      double tickSize=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
      double tickValue=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue<=0)tickValue=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_VALUE);
      if(tickSize<=0 || tickValue<=0)return 0;
      double perLot=MathAbs(entry-sl)/tickSize*tickValue;
      if(perLot<=0)return 0;
      double step=SymbolInfoDouble(symbol,SYMBOL_VOLUME_STEP);
      double minv=SymbolInfoDouble(symbol,SYMBOL_VOLUME_MIN);
      double maxv=SymbolInfoDouble(symbol,SYMBOL_VOLUME_MAX);
      if(step<=0)return 0;
      double lots=MathFloor((cash/perLot)/step)*step;
      if(lots<minv)return 0;
      lots=MathMin(lots,maxv);
      if(lots*perLot>cash*1.001)return 0;
      return NormalizeDouble(lots,2);
   }
};
#endif
