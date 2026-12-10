//+------------------------------------------------------------------+
//| NORO AI GOLD S&R - New project from scratch                      |
//| Support & Resistance Expert Advisor for MetaTrader 5             |
//| Trading disabled by default. AI/ONNX is not yet connected.        |
//+------------------------------------------------------------------+
#property strict
#property version "1.00"
#property description "NORO AI GOLD S&R - Support and Resistance EA"

#include <Trade/Trade.mqh>
#include "Include/SRTypes.mqh"
#include "Include/ZoneEngine.mqh"
#include "Include/SignalEngine.mqh"
#include "Include/RiskEngine.mqh"
#include "Include/Dashboard.mqh"

input group "General"
input ulong InpMagic=10122026;
input string InpTradeSymbol="";
input ENUM_TIMEFRAMES InpEntryTF=PERIOD_M5;
input ENUM_TIMEFRAMES InpConfirmTF=PERIOD_M15;
input ENUM_TIMEFRAMES InpContextTF=PERIOD_H1;
input bool InpAllowTrading=false;
input bool InpGoldOnly=true;

input group "Support and Resistance"
input int InpLookback=300;
input int InpPivotLeft=3;
input int InpPivotRight=3;
input int InpATRPeriod=14;
input double InpZoneHalfWidthATR=0.25;
input int InpMinimumTouches=2;
input double InpMinimumZoneScore=55.0;
input int InpMaximumZones=8;

input group "Signals"
input bool InpTradeBounces=true;
input bool InpTradeBreakRetests=true;
input double InpMinimumRR=1.5;
input double InpBreakoutBufferATR=0.15;
input double InpRejectionWickRatio=0.35;

input group "Risk"
input double InpRiskPercent=0.25;
input double InpDailyLossLimitPercent=2.0;
input double InpMaxEquityDrawdownPercent=8.0;
input int InpMaxPositions=1;
input int InpMaximumSpreadPoints=250;
input double InpSL_ATR_Multiplier=1.5;
input int InpDeviationPoints=30;

input group "Dashboard"
input bool InpShowDashboard=true;
input int InpDashboardRefreshSeconds=1;

CTrade g_trade;
ZoneEngine g_zones;
SignalEngine g_signals;
RiskEngine g_risk;
Dashboard g_dashboard;

int g_atrHandle=INVALID_HANDLE;
datetime g_lastEntryBar=0;
bool g_tradingEnabled=false;
bool g_emergencyStop=false;
string g_lastStatus="Initialising";
SignalResult g_lastSignal;

string TradeSymbol()
{
   return (StringLen(InpTradeSymbol)>0?InpTradeSymbol:_Symbol);
}
bool IsGoldSymbol(const string symbol)
{
   string s=symbol;StringToUpper(s);
   return (StringFind(s,"XAU")>=0 || StringFind(s,"GOLD")>=0);
}
bool ReadATR(double &atr)
{
   double b[1];
   if(g_atrHandle==INVALID_HANDLE || CopyBuffer(g_atrHandle,0,1,1,b)!=1)return false;
   atr=b[0];
   return MathIsValidNumber(atr) && atr>0;
}
bool NewEntryBar()
{
   datetime t=iTime(TradeSymbol(),InpEntryTF,0);
   if(t<=0 || t==g_lastEntryBar)return false;
   g_lastEntryBar=t;return true;
}
int CountOurPositions()
{
   int n=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0 || !PositionSelectByTicket(ticket))continue;
      if(PositionGetString(POSITION_SYMBOL)!=TradeSymbol())continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagic)continue;
      n++;
   }
   return n;
}
bool GuardsOK(string &reason)
{
   string symbol=TradeSymbol();
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)){reason="No connection";return false;}
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED) || !TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {reason="Algo Trading disabled";return false;}
   if(InpGoldOnly && !IsGoldSymbol(symbol)){reason="Not a gold symbol";return false;}
   MqlTick t;if(!SymbolInfoTick(symbol,t)){reason="No live tick";return false;}
   double point=SymbolInfoDouble(symbol,SYMBOL_POINT);
   if(point<=0 || (t.ask-t.bid)/point>InpMaximumSpreadPoints){reason="Spread filter";return false;}
   if(CountOurPositions()>=InpMaxPositions){reason="Position limit";return false;}
   if(g_emergencyStop){reason="Emergency stop is active";return false;}
   if(!g_risk.TradingAllowed(reason))return false;
   return true;
}
void TryExecute(const SignalResult &sig,double atr)
{
   if(!g_tradingEnabled || !InpAllowTrading || sig.action==SIGNAL_HOLD)return;
   string reason="";
   if(!GuardsOK(reason)){g_lastStatus=reason;return;}
   string symbol=TradeSymbol();
   MqlTick t;if(!SymbolInfoTick(symbol,t))return;
   ENUM_ORDER_TYPE type=(sig.action==SIGNAL_BUY?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
   double entry=(type==ORDER_TYPE_BUY?t.ask:t.bid);
   double sl=(type==ORDER_TYPE_BUY?entry-InpSL_ATR_Multiplier*atr:entry+InpSL_ATR_Multiplier*atr);
   double distance=MathAbs(entry-sl);
   if(distance<=0)return;
   double tp=sig.targetPrice;
   if(type==ORDER_TYPE_BUY && tp<=entry)tp=entry+distance*InpMinimumRR;
   if(type==ORDER_TYPE_SELL && tp>=entry)tp=entry-distance*InpMinimumRR;
   if(MathAbs(tp-entry)/distance<InpMinimumRR){g_lastStatus="R:R below minimum";return;}
   double lots=g_risk.CalculateVolume(symbol,entry,sl,InpRiskPercent);
   if(lots<=0){g_lastStatus="Risk sizing rejected";return;}
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpDeviationPoints);
   g_trade.SetTypeFillingBySymbol(symbol);
   bool ok=(type==ORDER_TYPE_BUY?
      g_trade.Buy(lots,symbol,0,sl,tp,"NORO SR BUY"):
      g_trade.Sell(lots,symbol,0,sl,tp,"NORO SR SELL"));
   g_lastStatus=(ok?"Order accepted":g_trade.ResultRetcodeDescription());
}
int OnInit()
{
   string symbol=TradeSymbol();
   if(!SymbolSelect(symbol,true))return INIT_FAILED;
   if(InpGoldOnly && !IsGoldSymbol(symbol))return INIT_PARAMETERS_INCORRECT;
   if(InpRiskPercent<=0 || InpMinimumRR<1.5 || InpMaxPositions<1 ||
      InpLookback<50 || InpPivotLeft<1 || InpPivotRight<1)return INIT_PARAMETERS_INCORRECT;
   g_atrHandle=iATR(symbol,InpEntryTF,InpATRPeriod);
   if(g_atrHandle==INVALID_HANDLE)return INIT_FAILED;
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpDeviationPoints);
   g_tradingEnabled=InpAllowTrading;
   g_zones.Configure(InpLookback,InpPivotLeft,InpPivotRight,InpZoneHalfWidthATR,
      InpMinimumTouches,InpMinimumZoneScore,InpMaximumZones);
   g_signals.Configure(InpTradeBounces,InpTradeBreakRetests,InpMinimumRR,
      InpBreakoutBufferATR,InpRejectionWickRatio);
   g_risk.Configure(InpDailyLossLimitPercent,InpMaxEquityDrawdownPercent);
   if(InpShowDashboard)g_dashboard.Create(InpMagic,symbol,InpEntryTF,InpConfirmTF,InpContextTF);
   EventSetTimer(MathMax(1,InpDashboardRefreshSeconds));
   g_lastSignal.action=SIGNAL_HOLD;
   g_lastSignal.probabilityHold=100;
   g_lastSignal.reason="Waiting for first closed bar";
   g_lastStatus=(InpAllowTrading?"Trading enabled":"SIGNAL-ONLY MODE");
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_atrHandle!=INVALID_HANDLE)IndicatorRelease(g_atrHandle);
   g_dashboard.Destroy();g_zones.ClearChartObjects();
}
void OnTick()
{
   if(!NewEntryBar())return;
   double atr=0;if(!ReadATR(atr)){g_lastStatus="ATR unavailable";return;}
   g_zones.Update(TradeSymbol(),InpEntryTF,atr);
   g_zones.UpdateContext(TradeSymbol(),InpConfirmTF,InpContextTF,atr);
   g_lastSignal=g_signals.Evaluate(TradeSymbol(),InpEntryTF,atr,g_zones);
   g_risk.Update(TradeSymbol(),InpMagic);
   g_lastStatus=g_lastSignal.reason;
   TryExecute(g_lastSignal,atr);
}
void OnTimer()
{
   double atr=0;ReadATR(atr);
   g_risk.Update(TradeSymbol(),InpMagic);
   g_dashboard.Refresh(TradeSymbol(),InpMagic,g_tradingEnabled && !g_emergencyStop,
      g_lastSignal,g_zones,atr,g_lastStatus);
}
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(id!=CHARTEVENT_OBJECT_CLICK)return;
   if(sparam=="NORO_SR_UI_EMERGENCY")g_emergencyStop=true;
   if(g_dashboard.HandleEvent(sparam,g_tradingEnabled,g_zones))
      g_dashboard.Refresh(TradeSymbol(),InpMagic,g_tradingEnabled && !g_emergencyStop,
         g_lastSignal,g_zones,0,g_lastStatus);
}
//+------------------------------------------------------------------+
