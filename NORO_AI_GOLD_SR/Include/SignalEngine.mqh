#ifndef NORO_SIGNAL_ENGINE_MQH
#define NORO_SIGNAL_ENGINE_MQH
#include "SRTypes.mqh"
#include "ZoneEngine.mqh"
class SignalEngine
{
private:
   bool m_bounces,m_breakouts;
   double m_minRR,m_breakBuffer,m_wickRatio,m_minZoneScore;
   bool Rejection(const string symbol,ENUM_TIMEFRAMES tf,bool bullish)
   {
      double o=iOpen(symbol,tf,1),c=iClose(symbol,tf,1),h=iHigh(symbol,tf,1),l=iLow(symbol,tf,1);
      double range=h-l;if(range<=0)return false;
      if(bullish&&c<=o)return false;if(!bullish&&c>=o)return false;
      double wick=(bullish?MathMin(o,c)-l:h-MathMax(o,c));
      return wick/range>=m_wickRatio;
   }
   bool ContextAllows(const string symbol,ENUM_TIMEFRAMES tf,bool bullish)
   {
      int h=iMA(symbol,tf,50,0,MODE_EMA,PRICE_CLOSE);if(h==INVALID_HANDLE)return false;
      double b[1];bool ok=CopyBuffer(h,0,1,1,b)==1;IndicatorRelease(h);
      if(!ok)return false;double c=iClose(symbol,tf,1);
      return bullish?c>b[0]:c<b[0];
   }
public:
   void Configure(bool bounces,bool breakouts,double minRR,double breakBuffer,double wickRatio)
   {m_bounces=bounces;m_breakouts=breakouts;m_minRR=minRR;m_breakBuffer=breakBuffer;m_wickRatio=wickRatio;m_minZoneScore=55.0;}
   SignalResult Evaluate(const string symbol,ENUM_TIMEFRAMES tf,double atr,ZoneEngine &zones)
   {
      SignalResult r;r.action=SIGNAL_HOLD;r.probabilityBuy=0;r.probabilitySell=0;r.probabilityHold=100;
      r.entryPrice=0;r.stopPrice=0;r.targetPrice=0;r.setup="NONE";r.reason="No qualified setup";
      if(atr<=0)return r;
      double close=iClose(symbol,tf,1),low=iLow(symbol,tf,1),high=iHigh(symbol,tf,1);
      PriceZone z;int s=zones.NearestSupport(close,m_minZoneScore);
      int res=zones.NearestResistance(close,m_minZoneScore);
      bool buy=false,sell=false;
      if(m_bounces&&s>=0&&zones.GetSupport(s,z))
         buy=(low<=z.high&&close>z.high&&Rejection(symbol,tf,true)&&ContextAllows(symbol,PERIOD_M15,true)&&ContextAllows(symbol,PERIOD_H1,true));
      if(m_bounces&&res>=0&&zones.GetResistance(res,z))
         sell=(high>=z.low&&close<z.low&&Rejection(symbol,tf,false)&&ContextAllows(symbol,PERIOD_M15,false)&&ContextAllows(symbol,PERIOD_H1,false));
      if(m_breakouts&&res>=0&&zones.GetResistance(res,z))
         buy=buy||(close>z.high+atr*m_breakBuffer&&close>iOpen(symbol,tf,1)&&ContextAllows(symbol,PERIOD_M15,true));
      if(m_breakouts&&s>=0&&zones.GetSupport(s,z))
         sell=sell||(close<z.low-atr*m_breakBuffer&&close<iOpen(symbol,tf,1)&&ContextAllows(symbol,PERIOD_M15,false));
      if(buy&&!sell)
      {
         r.action=SIGNAL_BUY;r.probabilityBuy=70;r.probabilityHold=30;r.setup="SUPPORT BOUNCE / BREAKOUT";
         r.reason="Bullish zone reaction and MTF confirmation";
         int target=zones.NearestResistance(close,m_minZoneScore);
         if(target>=0&&zones.GetResistance(target,z))r.targetPrice=z.low;else r.targetPrice=close+atr*m_minRR*1.5;
      }
      else if(sell&&!buy)
      {
         r.action=SIGNAL_SELL;r.probabilitySell=70;r.probabilityHold=30;r.setup="RESISTANCE REJECTION / BREAKDOWN";
         r.reason="Bearish zone reaction and MTF confirmation";
         int target=zones.NearestSupport(close,m_minZoneScore);
         if(target>=0&&zones.GetSupport(target,z))r.targetPrice=z.high;else r.targetPrice=close-atr*m_minRR*1.5;
      }
      else if(buy&&sell)r.reason="Conflicting setups - HOLD";
      return r;
   }
};
#endif