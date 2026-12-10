#ifndef NORO_DASHBOARD_MQH
#define NORO_DASHBOARD_MQH
#include "SRTypes.mqh"
#include "ZoneEngine.mqh"
class Dashboard
{
private:
   string m_prefix,m_symbol;
   bool m_visible;
   int m_x,m_y,m_w,m_h;
   void Rect(string name,int x,int y,int w,int h,color bg,color border)
   {
      string id=m_prefix+name;if(ObjectFind(0,id)<0)ObjectCreate(0,id,OBJ_RECTANGLE_LABEL,0,0,0);
      ObjectSetInteger(0,id,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,id,OBJPROP_XDISTANCE,x);ObjectSetInteger(0,id,OBJPROP_YDISTANCE,y);
      ObjectSetInteger(0,id,OBJPROP_XSIZE,w);ObjectSetInteger(0,id,OBJPROP_YSIZE,h);
      ObjectSetInteger(0,id,OBJPROP_BGCOLOR,bg);ObjectSetInteger(0,id,OBJPROP_COLOR,border);
      ObjectSetInteger(0,id,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   }
   void Text(string name,string value,int x,int y,color c,int size=9)
   {
      string id=m_prefix+name;if(ObjectFind(0,id)<0)ObjectCreate(0,id,OBJ_LABEL,0,0,0);
      ObjectSetInteger(0,id,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,id,OBJPROP_XDISTANCE,x);ObjectSetInteger(0,id,OBJPROP_YDISTANCE,y);
      ObjectSetInteger(0,id,OBJPROP_COLOR,c);ObjectSetInteger(0,id,OBJPROP_FONTSIZE,size);
      ObjectSetString(0,id,OBJPROP_FONT,"Tahoma");ObjectSetString(0,id,OBJPROP_TEXT,value);
   }
   void Btn(string name,string caption,int x,int y,int w,color bg)
   {
      string id=m_prefix+name;if(ObjectFind(0,id)<0)ObjectCreate(0,id,OBJ_BUTTON,0,0,0);
      ObjectSetInteger(0,id,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,id,OBJPROP_XDISTANCE,x);ObjectSetInteger(0,id,OBJPROP_YDISTANCE,y);
      ObjectSetInteger(0,id,OBJPROP_XSIZE,w);ObjectSetInteger(0,id,OBJPROP_YSIZE,24);
      ObjectSetInteger(0,id,OBJPROP_BGCOLOR,bg);ObjectSetInteger(0,id,OBJPROP_COLOR,clrWhite);
      ObjectSetInteger(0,id,OBJPROP_BORDER_COLOR,clrDeepSkyBlue);ObjectSetString(0,id,OBJPROP_TEXT,caption);
   }
   void RemoveObjects()
   {for(int i=ObjectsTotal(0)-1;i>=0;i--){string n=ObjectName(0,i);if(StringFind(n,m_prefix)==0)ObjectDelete(0,n);}}
public:
   Dashboard(){m_prefix="NORO_SR_UI_";m_visible=true;m_x=10;m_y=20;m_w=520;m_h=390;}
   void Create(ulong magic,const string symbol,ENUM_TIMEFRAMES entry,ENUM_TIMEFRAMES confirm,ENUM_TIMEFRAMES context)
   {
      m_symbol=symbol;m_visible=true;
      Rect("BG",m_x,m_y,m_w,m_h,C'5,12,24',clrDeepSkyBlue);
      Rect("HEADER",m_x+8,m_y+8,m_w-16,42,C'9,23,40',clrDeepSkyBlue);
      Text("TITLE","NORO AI GOLD S&R  |  XAUUSD",m_x+20,m_y+18,clrGold,13);
      Text("SUB","Support & Resistance Trading System",m_x+20,m_y+38,clrDeepSkyBlue,8);
      Btn("PAUSE","PAUSE / RESUME",m_x+12,m_y+m_h-33,120,clrDarkSlateBlue);
      Btn("EMERGENCY","EMERGENCY STOP",m_x+140,m_y+m_h-33,130,clrFireBrick);
      Btn("ZONES","ZONES ON / OFF",m_x+280,m_y+m_h-33,115,clrDarkSlateBlue);
      Btn("HIDE","HIDE",m_x+405,m_y+m_h-33,95,clrDarkSlateBlue);
   }
   void Refresh(const string symbol,ulong magic,bool trading,const SignalResult &sig,
                ZoneEngine &zones,double atr,const string status)
   {
      if(!m_visible)return;
      Text("AI","AI: NOT CONNECTED   |   ML MODEL: NOT TRAINED",m_x+18,m_y+65,clrOrange,9);
      Text("STATE",StringFormat("EA: %s    SIGNAL: %s",trading?"ENABLED":"PAUSED",
         sig.action==SIGNAL_BUY?"BUY":(sig.action==SIGNAL_SELL?"SELL":"HOLD")),
         m_x+18,m_y+88,sig.action==SIGNAL_BUY?clrLime:(sig.action==SIGNAL_SELL?clrTomato:clrSilver),11);
      MqlTick t;SymbolInfoTick(symbol,t);
      double point=SymbolInfoDouble(symbol,SYMBOL_POINT);
      Text("PRICE",StringFormat("Bid %.2f   Ask %.2f   Spread %.1f pts   ATR %.2f",
         t.bid,t.ask,point>0?(t.ask-t.bid)/point:0,atr),m_x+18,m_y+113,clrWhite,9);
      Text("ACCOUNT",StringFormat("Balance %.2f   Equity %.2f",
         AccountInfoDouble(ACCOUNT_BALANCE),AccountInfoDouble(ACCOUNT_EQUITY)),
         m_x+18,m_y+137,clrWhite,9);
      Text("RISK","Risk engine: active  |  default mode: signal-only",m_x+18,m_y+160,clrSilver,8);
      Text("SUPHEAD","SUPPORT ZONES",m_x+18,m_y+188,clrLime,10);
      int y=m_y+209;
      for(int i=0;i<MathMin(3,zones.SupportCount());i++)
      {
         PriceZone z;if(!zones.GetSupport(i,z))continue;
         Text("S"+IntegerToString(i),StringFormat("%s %.2f-%.2f Score %.0f Touches %d",
            z.id,z.low,z.high,z.score,z.touches),m_x+18,y,clrLime,8);y+=17;
      }
      Text("RESHEAD","RESISTANCE ZONES",m_x+18,y+3,clrTomato,10);y+=23;
      for(int i=0;i<MathMin(3,zones.ResistanceCount());i++)
      {
         PriceZone z;if(!zones.GetResistance(i,z))continue;
         Text("R"+IntegerToString(i),StringFormat("%s %.2f-%.2f Score %.0f Touches %d",
            z.id,z.low,z.high,z.score,z.touches),m_x+18,y,clrTomato,8);y+=17;
      }
      Text("STATUS","Status: "+status,m_x+18,m_y+m_h-55,clrKhaki,8);
      ChartRedraw(0);
   }
   bool HandleEvent(const string eventName,bool &trading,ZoneEngine &zones)
   {
      if(eventName==m_prefix+"PAUSE"){trading=!trading;return true;}
      if(eventName==m_prefix+"EMERGENCY"){trading=false;return true;}
      if(eventName==m_prefix+"ZONES")
      {
         zones.ClearChartObjects();
         return true;
      }
      if(eventName==m_prefix+"HIDE"){RemoveObjects();m_visible=false;return true;}
      if(eventName==m_prefix+"SHOW"){m_visible=true;Create(0,m_symbol,PERIOD_M5,PERIOD_M15,PERIOD_H1);return true;}
      return false;
   }
   void Destroy(){RemoveObjects();}
};
#endif