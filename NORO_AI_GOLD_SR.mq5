//+------------------------------------------------------------------+
//| NORO_AI_GOLD_SR.mq5                                              |
//| Support & Resistance zone EA + integrated MT5 dashboard         |
//| Build baseline: deterministic S/R signals; no trained AI model. |
//+------------------------------------------------------------------+
#property strict
#property version   "1.00"
#property description "NORO AI GOLD S&R - XAUUSD support/resistance EA and dashboard"

#include <Trade/Trade.mqh>
CTrade trade;

input group "General"
input ulong InpMagic=17122026;
input ENUM_TIMEFRAMES InpEntryTF=PERIOD_M5;
input ENUM_TIMEFRAMES InpContextTF=PERIOD_M15;
input ENUM_TIMEFRAMES InpMajorTF=PERIOD_H1;
input bool InpOnlyGold=true;
input bool InpEnableTrading=false;
input bool InpShowDashboard=true;

input group "Support / Resistance"
input int InpLookbackBars=180;
input int InpPivotLeft=3;
input int InpPivotRight=3;
input int InpATRPeriod=14;
input double InpZoneATRWidth=0.35;
input int InpMinTouches=2;
input double InpMinZoneStrength=55.0;
input double InpEntryDistanceATR=0.35;
input bool InpTradeBounces=true;
input bool InpTradeBreakouts=true;
input double InpBreakoutBodyATR=0.60;

input group "Risk"
input double InpRiskPercent=0.25;
input double InpMaxDailyLossPercent=2.0;
input double InpMaxDrawdownPercent=10.0;
input double InpMinRR=1.5;
input int InpMaxPositions=1;
input int InpMaxSpreadPoints=250;
input int InpSlippagePoints=30;
input double InpSL_ATR=1.5;

input group "Dashboard"
input int InpPanelX=10;
input int InpPanelY=20;
input int InpPanelW=520;
input int InpPanelH=390;
input int InpRefreshSeconds=1;

struct Zone
{
   double low;
   double high;
   double strength;
   int touches;
   datetime lastTouch;
   bool support;
   bool valid;
   string label;
};

Zone supports[8], resistances[8];
int supportCount=0, resistanceCount=0;
int hATR=INVALID_HANDLE;
bool g_tradingEnabled=false;
bool g_panelVisible=true;
string P="NORO_SR_";
string g_status="INITIALIZING";
string g_decision="HOLD";
string g_reason="Waiting for market data";
double g_buyProb=0,g_sellProb=0,g_holdProb=100;
double g_atr=0,g_dailyStartEquity=0,g_peakEquity=0;
datetime g_day=0,g_lastBar=0;
int g_wins=0,g_losses=0,g_trades=0;
double g_closedPnL=0,g_profitFactor=0;
bool g_emergency=false;

double PointValue(){ return SymbolInfoDouble(_Symbol,SYMBOL_POINT); }
int PriceDigits(){ return (int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS); }
double NP(double v){ return NormalizeDouble(v,PriceDigits()); }
bool IsGold()
{
   string s=_Symbol; StringToUpper(s);
   return StringFind(s,"XAU")>=0 || StringFind(s,"GOLD")>=0;
}
bool ReadATR(double &v,int shift=1)
{
   double b[1];
   if(hATR==INVALID_HANDLE || CopyBuffer(hATR,0,shift,1,b)!=1) return false;
   v=b[0]; return MathIsValidNumber(v) && v>0;
}
bool NewEntryBar()
{
   datetime t=iTime(_Symbol,InpEntryTF,0);
   if(t<=0 || t==g_lastBar) return false;
   g_lastBar=t; return true;
}
double CurrentSpread()
{
   MqlTick t; if(!SymbolInfoTick(_Symbol,t) || PointValue()<=0) return 1e9;
   return (t.ask-t.bid)/PointValue();
}
bool PivotHigh(int shift)
{
   double v=iHigh(_Symbol,InpEntryTF,shift);
   if(v<=0) return false;
   for(int k=1;k<=InpPivotLeft;k++) if(iHigh(_Symbol,InpEntryTF,shift+k)>=v) return false;
   for(int k=1;k<=InpPivotRight;k++) if(iHigh(_Symbol,InpEntryTF,shift-k)>v) return false;
   return true;
}
bool PivotLow(int shift)
{
   double v=iLow(_Symbol,InpEntryTF,shift);
   if(v<=0) return false;
   for(int k=1;k<=InpPivotLeft;k++) if(iLow(_Symbol,InpEntryTF,shift+k)<=v) return false;
   for(int k=1;k<=InpPivotRight;k++) if(iLow(_Symbol,InpEntryTF,shift-k)<v) return false;
   return true;
}
void AddZone(Zone &arr[],int &count,double price,bool isSupport,double atr)
{
   double half=MathMax(atr*InpZoneATRWidth,PointValue()*10);
   double lo=price-half,hi=price+half;
   int found=-1;
   for(int i=0;i<count;i++)
      if(!(hi<arr[i].low || lo>arr[i].high)){ found=i; break; }
   if(found<0)
   {
      if(count>=8) return;
      found=count++;
      arr[found].low=lo; arr[found].high=hi;
      arr[found].touches=0; arr[found].strength=0;
      arr[found].lastTouch=0; arr[found].support=isSupport;
      arr[found].valid=true; arr[found].label=(isSupport?"S":"R")+IntegerToString(found+1);
   }
   else
   {
      arr[found].low=MathMin(arr[found].low,lo);
      arr[found].high=MathMax(arr[found].high,hi);
   }
   arr[found].touches++;
}
void BuildZones(ENUM_TIMEFRAMES tf,Zone &sup[],int &ns,Zone &res[],int &nr,double atr)
{
   ns=0; nr=0;
   int bars=MathMin(InpLookbackBars,Bars(_Symbol,tf)-InpPivotLeft-InpPivotRight-2);
   if(bars<30) return;
   for(int s=InpPivotRight+1;s<bars;s++)
   {
      if(tf==InpEntryTF)
      {
         if(PivotLow(s)) AddZone(sup,ns,iLow(_Symbol,tf,s),true,atr);
         if(PivotHigh(s)) AddZone(res,nr,iHigh(_Symbol,tf,s),false,atr);
      }
      else
      {
         double h=iHigh(_Symbol,tf,s),l=iLow(_Symbol,tf,s);
         bool ph=true,pl=true;
         for(int k=1;k<=InpPivotLeft;k++){ if(iHigh(_Symbol,tf,s+k)>=h) ph=false; if(iLow(_Symbol,tf,s+k)<=l) pl=false; }
         for(int k=1;k<=InpPivotRight;k++){ if(iHigh(_Symbol,tf,s-k)>h) ph=false; if(iLow(_Symbol,tf,s-k)<l) pl=false; }
         if(pl) AddZone(sup,ns,l,true,atr);
         if(ph) AddZone(res,nr,h,false,atr);
      }
   }
   double price=iClose(_Symbol,tf,1);
   for(int i=0;i<ns;i++)
   {
      int reactions=0; datetime recent=0;
      for(int s=1;s<bars;s++)
      {
         double l=iLow(_Symbol,tf,s),c=iClose(_Symbol,tf,s);
         if(l<=sup[i].high && l>=sup[i].low-atr*0.5 && c>l)
         { reactions++; datetime tt=iTime(_Symbol,tf,s); if(tt>recent) recent=tt; }
      }
      sup[i].touches=reactions; sup[i].lastTouch=recent;
      double recency=(recent>0?MathMax(0.0,1.0-(double)(TimeCurrent()-recent)/(86400.0*30.0)):0);
      sup[i].strength=MathMin(100.0,MathMin(45.0,reactions*12.0)+recency*20.0+
            (price>=sup[i].low && price<=sup[i].high?15.0:0)+20.0);
      sup[i].valid=(sup[i].touches>=1 && sup[i].high<price+atr*5);
   }
   for(int i=0;i<nr;i++)
   {
      int reactions=0; datetime recent=0;
      for(int s=1;s<bars;s++)
      {
         double h=iHigh(_Symbol,tf,s),c=iClose(_Symbol,tf,s);
         if(h>=res[i].low && h<=res[i].high+atr*0.5 && c<h)
         { reactions++; datetime tt=iTime(_Symbol,tf,s); if(tt>recent) recent=tt; }
      }
      res[i].touches=reactions; res[i].lastTouch=recent;
      double recency=(recent>0?MathMax(0.0,1.0-(double)(TimeCurrent()-recent)/(86400.0*30.0)):0);
      res[i].strength=MathMin(100.0,MathMin(45.0,reactions*12.0)+recency*20.0+
            (price>=res[i].low && price<=res[i].high?15.0:0)+20.0);
      res[i].valid=(res[i].touches>=1 && res[i].low>price-atr*5);
   }
}
int NearestZone(Zone &arr[],int count,double price,bool below)
{
   int best=-1; double dist=DBL_MAX;
   for(int i=0;i<count;i++)
   {
      if(!arr[i].valid || arr[i].strength<InpMinZoneStrength || arr[i].touches<InpMinTouches) continue;
      double d=(below?MathAbs(price-arr[i].high):MathAbs(arr[i].low-price));
      if((below && arr[i].high<=price && d<dist) || (!below && arr[i].low>=price && d<dist))
      { best=i; dist=d; }
   }
   return best;
}
bool BullReject(int shift)
{
   double o=iOpen(_Symbol,InpEntryTF,shift),c=iClose(_Symbol,InpEntryTF,shift);
   double h=iHigh(_Symbol,InpEntryTF,shift),l=iLow(_Symbol,InpEntryTF,shift);
   double range=h-l; if(range<=0 || c<=o) return false;
   return (MathMin(o,c)-l)/range>=0.30 && (c-l)/range>=0.60;
}
bool BearReject(int shift)
{
   double o=iOpen(_Symbol,InpEntryTF,shift),c=iClose(_Symbol,InpEntryTF,shift);
   double h=iHigh(_Symbol,InpEntryTF,shift),l=iLow(_Symbol,InpEntryTF,shift);
   double range=h-l; if(range<=0 || c>=o) return false;
   return (h-MathMax(o,c))/range>=0.30 && (h-c)/range>=0.60;
}
bool HigherTrend(bool bullish)
{
   double fast=iClose(_Symbol,InpContextTF,1),slow=iClose(_Symbol,InpMajorTF,1);
   double e15[1],e1[1];
   int h15=iMA(_Symbol,InpContextTF,50,0,MODE_EMA,PRICE_CLOSE);
   int h1=iMA(_Symbol,InpMajorTF,50,0,MODE_EMA,PRICE_CLOSE);
   bool ok=CopyBuffer(h15,0,1,1,e15)==1 && CopyBuffer(h1,0,1,1,e1)==1;
   IndicatorRelease(h15); IndicatorRelease(h1);
   if(!ok) return false;
   return bullish?(fast>e15[0] && slow>e1[0]):(fast<e15[0] && slow<e1[0]);
}
int CountOurPositions()
{
   int n=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong t=PositionGetTicket(i);
      if(t>0 && PositionSelectByTicket(t) &&
         PositionGetString(POSITION_SYMBOL)==_Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC)==InpMagic) n++;
   }
   return n;
}
double CalcLots(double entry,double sl)
{
   double risk=AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPercent/100.0;
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickValue<=0) tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   if(tickSize<=0 || tickValue<=0) return 0;
   double oneLot=MathAbs(entry-sl)/tickSize*tickValue;
   if(oneLot<=0) return 0;
   double vol=risk/oneLot;
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   double minv=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double maxv=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   if(step<=0) return 0;
   vol=MathFloor(vol/step)*step;
   if(vol<minv) return 0;
   return NormalizeDouble(MathMin(vol,maxv),2);
}
bool PlaceTrade(ENUM_ORDER_TYPE type,double targetZone)
{
   MqlTick t; if(!SymbolInfoTick(_Symbol,t)) return false;
   double entry=(type==ORDER_TYPE_BUY?t.ask:t.bid);
   double sl=(type==ORDER_TYPE_BUY?entry-InpSL_ATR*g_atr:entry+InpSL_ATR*g_atr);
   double risk=MathAbs(entry-sl);
   double tp=(type==ORDER_TYPE_BUY?MathMax(targetZone,entry+risk*InpMinRR):MathMin(targetZone,entry-risk*InpMinRR));
   if(MathAbs(tp-entry)/risk<InpMinRR) {g_reason="RR below minimum"; return false;}
   double lots=CalcLots(entry,sl); if(lots<=0){g_reason="Lot below broker minimum or risk invalid";return false;}
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippagePoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   bool ok=(type==ORDER_TYPE_BUY?trade.Buy(lots,_Symbol,0,NP(sl),NP(tp),"NORO SR BUY"):
                                  trade.Sell(lots,_Symbol,0,NP(sl),NP(tp),"NORO SR SELL"));
   if(!ok) g_reason="Broker rejected: "+trade.ResultRetcodeDescription();
   else g_reason="Trade opened";
   return ok;
}
void Evaluate()
{
   g_decision="HOLD"; g_buyProb=0; g_sellProb=0; g_holdProb=100;
   if(!g_tradingEnabled || g_emergency){g_reason="Trading disabled";return;}
   if(InpOnlyGold && !IsGold()){g_reason="Symbol is not gold";return;}
   if(CurrentSpread()>InpMaxSpreadPoints){g_reason="Spread filter";return;}
   if(CountOurPositions()>=InpMaxPositions){g_reason="Maximum positions";return;}
   double eq=AccountInfoDouble(ACCOUNT_EQUITY);
   if(g_dailyStartEquity>0 && (g_dailyStartEquity-eq)/g_dailyStartEquity*100.0>=InpMaxDailyLossPercent)
   {g_reason="Daily loss limit";g_tradingEnabled=false;return;}
   if(g_peakEquity>0 && (g_peakEquity-eq)/g_peakEquity*100.0>=InpMaxDrawdownPercent)
   {g_reason="Drawdown limit";g_tradingEnabled=false;return;}
   if(!ReadATR(g_atr)){g_reason="ATR unavailable";return;}
   BuildZones(InpEntryTF,supports,supportCount,resistances,resistanceCount,g_atr);
   double price=iClose(_Symbol,InpEntryTF,1);
   int s=NearestZone(supports,supportCount,price,true);
   int r=NearestZone(resistances,resistanceCount,price,false);
   double low=iLow(_Symbol,InpEntryTF,1),high=iHigh(_Symbol,InpEntryTF,1);
   bool buy=(InpTradeBounces && s>=0 && low<=supports[s].high &&
      price>supports[s].high && BullReject(1) && HigherTrend(true));
   bool sell=(InpTradeBounces && r>=0 && high>=resistances[r].low &&
      price<resistances[r].low && BearReject(1) && HigherTrend(false));
   bool breakUp=(InpTradeBreakouts && r>=0 && price>resistances[r].high &&
      (price-iOpen(_Symbol,InpEntryTF,1))>InpBreakoutBodyATR*g_atr);
   bool breakDown=(InpTradeBreakouts && s>=0 && price<supports[s].low &&
      (iOpen(_Symbol,InpEntryTF,1)-price)>InpBreakoutBodyATR*g_atr);
   if(buy || breakDown){g_decision="BUY";g_buyProb=70;g_holdProb=30;}
   else if(sell || breakUp){g_decision="SELL";g_sellProb=70;g_holdProb=30;}
   else {g_reason="No confirmed zone reaction or breakout";return;}
   if(!InpEnableTrading){g_reason="Signal only: auto trading disabled";return;}
   if(g_decision=="BUY")
   {
      double target=(r>=0?resistances[r].low:price+g_atr*InpMinRR*InpSL_ATR);
      PlaceTrade(ORDER_TYPE_BUY,target);
   }
   else
   {
      double target=(s>=0?supports[s].high:price-g_atr*InpMinRR*InpSL_ATR);
      PlaceTrade(ORDER_TYPE_SELL,target);
   }
}
void DrawZone(string name,Zone &z,color c)
{
   string id=P+name;
   datetime t1=iTime(_Symbol,InpEntryTF,MathMin(InpLookbackBars,Bars(_Symbol,InpEntryTF)-1));
   datetime t2=TimeCurrent()+PeriodSeconds(InpEntryTF)*20;
   if(ObjectFind(0,id)<0) ObjectCreate(0,id,OBJ_RECTANGLE,0,t1,z.high,t2,z.low);
   ObjectMove(0,id,0,t1,z.high); ObjectMove(0,id,1,t2,z.low);
   ObjectSetInteger(0,id,OBJPROP_COLOR,c);
   ObjectSetInteger(0,id,OBJPROP_FILL,true);
   ObjectSetInteger(0,id,OBJPROP_BACK,true);
   ObjectSetInteger(0,id,OBJPROP_STYLE,STYLE_SOLID);
   ObjectSetInteger(0,id,OBJPROP_WIDTH,1);
}
void Label(string name,string txt,int x,int y,color c,int size=9)
{
   string id=P+name;
   if(ObjectFind(0,id)<0) ObjectCreate(0,id,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,id,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,id,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,id,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,id,OBJPROP_COLOR,c);
   ObjectSetInteger(0,id,OBJPROP_FONTSIZE,size);
   ObjectSetString(0,id,OBJPROP_FONT,"Tahoma");
   ObjectSetString(0,id,OBJPROP_TEXT,txt);
}
void Button(string name,string txt,int x,int y,int w,int h,color bg)
{
   string id=P+name;
   if(ObjectFind(0,id)<0) ObjectCreate(0,id,OBJ_BUTTON,0,0,0);
   ObjectSetInteger(0,id,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,id,OBJPROP_XDISTANCE,x); ObjectSetInteger(0,id,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,id,OBJPROP_XSIZE,w); ObjectSetInteger(0,id,OBJPROP_YSIZE,h);
   ObjectSetInteger(0,id,OBJPROP_BGCOLOR,bg); ObjectSetInteger(0,id,OBJPROP_COLOR,clrWhite);
   ObjectSetInteger(0,id,OBJPROP_BORDER_COLOR,clrDeepSkyBlue);
   ObjectSetString(0,id,OBJPROP_TEXT,txt);
}
void CreateDashboard()
{
   if(!InpShowDashboard) return;
   g_panelVisible=true;
   string bg=P+"BG";
   if(ObjectFind(0,bg)<0) ObjectCreate(0,bg,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,bg,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,bg,OBJPROP_XDISTANCE,InpPanelX);
   ObjectSetInteger(0,bg,OBJPROP_YDISTANCE,InpPanelY);
   ObjectSetInteger(0,bg,OBJPROP_XSIZE,InpPanelW);
   ObjectSetInteger(0,bg,OBJPROP_YSIZE,InpPanelH);
   ObjectSetInteger(0,bg,OBJPROP_BGCOLOR,C'5,12,24');
   ObjectSetInteger(0,bg,OBJPROP_COLOR,clrDeepSkyBlue);
   ObjectSetInteger(0,bg,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   Button("PAUSE","PAUSE / RESUME",InpPanelX+10,InpPanelY+InpPanelH-35,120,25,clrDarkSlateBlue);
   Button("STOP","EMERGENCY STOP",InpPanelX+140,InpPanelY+InpPanelH-35,140,25,clrFireBrick);
   Button("ZONES","SHOW / HIDE ZONES",InpPanelX+290,InpPanelY+InpPanelH-35,150,25,clrDarkSlateBlue);
   Button("HIDE","HIDE",InpPanelX+445,InpPanelY+InpPanelH-35,60,25,clrDarkSlateBlue);
}
void DeletePanel()
{
   for(int i=ObjectsTotal(0)-1;i>=0;i--)
   {
      string n=ObjectName(0,i);
      if(StringFind(n,P)==0 && StringFind(n,"ZONE_")!=0) ObjectDelete(0,n);
   }
}
void RefreshDashboard()
{
   if(!g_panelVisible || !InpShowDashboard) return;
   BuildZones(InpEntryTF,supports,supportCount,resistances,resistanceCount,g_atr);
   int y=InpPanelY+12,x=InpPanelX+14;
   Label("TITLE","NORO AI GOLD S&R v1.0  |  XAUUSD",x,y,clrGold,12); y+=25;
   Label("SUB","Smart Support & Resistance Trading EA",x,y,clrDeepSkyBlue,9); y+=24;
   Label("AI","AI ENGINE: RULE-BASED S/R  |  MODEL: NOT TRAINED",x,y,clrOrange,9); y+=23;
   Label("STATE","STATUS: "+string(g_tradingEnabled?"TRADING ENABLED":"SIGNAL / PAUSED")+
         "   DECISION: "+g_decision,x,y,g_decision=="BUY"?clrLime:(g_decision=="SELL"?clrTomato:clrSilver),10); y+=24;
   Label("PRICE","Price: "+DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_BID),PriceDigits())+
         "   Spread: "+DoubleToString(CurrentSpread(),1)+" pts   ATR: "+DoubleToString(g_atr,PriceDigits()),x,y,clrWhite); y+=24;
   Label("BAL","Balance: "+DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2)+
         "   Equity: "+DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2),x,y,clrWhite); y+=22;
   Label("RISK","Risk/trade: "+DoubleToString(InpRiskPercent,2)+"%   Open positions: "+
         IntegerToString(CountOurPositions()),x,y,clrWhite); y+=24;
   Label("ZHEAD","SUPPORT ZONES",x,y,clrLime,10); y+=20;
   for(int i=0;i<MathMin(3,supportCount);i++)
   {
      string t=supports[i].label+"  "+DoubleToString(supports[i].low,PriceDigits())+
         " - "+DoubleToString(supports[i].high,PriceDigits())+
         "  Strength "+DoubleToString(supports[i].strength,0)+"%  Touches "+IntegerToString(supports[i].touches);
      Label("S"+IntegerToString(i),t,x,y,clrLime,8); y+=17;
   }
   Label("RHEAD","RESISTANCE ZONES",x,y,clrTomato,10); y+=20;
   for(int i=0;i<MathMin(3,resistanceCount);i++)
   {
      string t=resistances[i].label+"  "+DoubleToString(resistances[i].low,PriceDigits())+
         " - "+DoubleToString(resistances[i].high,PriceDigits())+
         "  Strength "+DoubleToString(resistances[i].strength,0)+"%  Touches "+IntegerToString(resistances[i].touches);
      Label("R"+IntegerToString(i),t,x,y,clrTomato,8); y+=17;
   }
   Label("REASON","Last status: "+g_reason,x,y,clrKhaki,8);
   ChartRedraw(0);
}
void DrawAllZones()
{
   for(int i=0;i<supportCount;i++) if(supports[i].valid) DrawZone("ZONE_S"+IntegerToString(i),supports[i],clrSeaGreen);
   for(int i=0;i<resistanceCount;i++) if(resistances[i].valid) DrawZone("ZONE_R"+IntegerToString(i),resistances[i],clrIndianRed);
}
void UpdateDailyState()
{
   datetime now=TimeTradeServer();
   MqlDateTime d; TimeToStruct(now,d); d.hour=0;d.min=0;d.sec=0;
   datetime today=StructToTime(d);
   if(today!=g_day){g_day=today;g_dailyStartEquity=AccountInfoDouble(ACCOUNT_EQUITY);}
   double eq=AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq>g_peakEquity) g_peakEquity=eq;
}
int OnInit()
{
   if(InpOnlyGold && !IsGold()) return INIT_FAILED;
   if(InpRiskPercent<=0 || InpMinRR<1.5 || InpMaxPositions<1 || InpLookbackBars<40) return INIT_PARAMETERS_INCORRECT;
   hATR=iATR(_Symbol,InpEntryTF,InpATRPeriod);
   if(hATR==INVALID_HANDLE) return INIT_FAILED;
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippagePoints);
   g_tradingEnabled=InpEnableTrading;
   g_dailyStartEquity=AccountInfoDouble(ACCOUNT_EQUITY);
   g_peakEquity=g_dailyStartEquity;
   g_day=0; UpdateDailyState();
   CreateDashboard();
   EventSetTimer(MathMax(1,InpRefreshSeconds));
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(hATR!=INVALID_HANDLE) IndicatorRelease(hATR);
   for(int i=ObjectsTotal(0)-1;i>=0;i--){string n=ObjectName(0,i);if(StringFind(n,P)==0)ObjectDelete(0,n);}
}
void OnTick()
{
   UpdateDailyState();
   if(NewEntryBar()) Evaluate();
   if(g_atr>0){BuildZones(InpEntryTF,supports,supportCount,resistances,resistanceCount,g_atr);DrawAllZones();}
}
void OnTimer()
{
   ReadATR(g_atr);
   RefreshDashboard();
}
void OnChartEvent(const int id,const long &lp,const double &dp,const string &sp)
{
   if(id!=CHARTEVENT_OBJECT_CLICK) return;
   if(sp==P+"PAUSE"){g_tradingEnabled=!g_tradingEnabled;ObjectSetInteger(0,sp,OBJPROP_STATE,false);}
   else if(sp==P+"STOP"){g_emergency=true;g_tradingEnabled=false;g_reason="Emergency stop: new entries disabled";ObjectSetInteger(0,sp,OBJPROP_STATE,false);}
   else if(sp==P+"ZONES")
   {
      for(int i=ObjectsTotal(0)-1;i>=0;i--){string n=ObjectName(0,i);if(StringFind(n,P+"ZONE_")==0)ObjectDelete(0,n);}
      ObjectSetInteger(0,sp,OBJPROP_STATE,false);
   }
   else if(sp==P+"HIDE")
   {
      g_panelVisible=false;
      for(int i=ObjectsTotal(0)-1;i>=0;i--){string n=ObjectName(0,i);if(StringFind(n,P)==0)ObjectDelete(0,n);}
      Button("SHOW","SHOW PANEL",InpPanelX+10,InpPanelY+10,120,25,clrDarkSlateBlue);
   }
   else if(sp==P+"SHOW"){g_panelVisible=true;ObjectSetInteger(0,sp,OBJPROP_STATE,false);CreateDashboard();}
   RefreshDashboard();
}
//+------------------------------------------------------------------+
