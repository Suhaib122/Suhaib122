#ifndef NORO_ZONE_ENGINE_MQH
#define NORO_ZONE_ENGINE_MQH
#include "SRTypes.mqh"
class ZoneEngine
{
private:
   PriceZone m_supports[],m_resistances[];
   int m_lookback,m_left,m_right,m_maxZones,m_minTouches;
   double m_widthATR,m_minScore;
   string m_prefix;
   bool Pivot(const string symbol,ENUM_TIMEFRAMES tf,int shift,bool isHigh)
   {
      double p=(isHigh?iHigh(symbol,tf,shift):iLow(symbol,tf,shift));
      if(p<=0)return false;
      for(int k=1;k<=m_left;k++)
      {
         double v=(isHigh?iHigh(symbol,tf,shift+k):iLow(symbol,tf,shift+k));
         if(isHigh && v>=p)return false;
         if(!isHigh && v<=p)return false;
      }
      for(int k=1;k<=m_right;k++)
      {
         double v=(isHigh?iHigh(symbol,tf,shift-k):iLow(symbol,tf,shift-k));
         if(isHigh && v>p)return false;
         if(!isHigh && v<p)return false;
      }
      return true;
   }
   void Add(PriceZone &arr[],int &count,double price,bool support,double atr)
   {
      double half=MathMax(atr*m_widthATR,SymbolInfoDouble(_Symbol,SYMBOL_POINT)*5);
      double lo=price-half,hi=price+half;
      for(int i=0;i<count;i++)
      {
         if(hi<arr[i].low || lo>arr[i].high)continue;
         arr[i].low=MathMin(arr[i].low,lo);
         arr[i].high=MathMax(arr[i].high,hi);
         return;
      }
      if(count>=m_maxZones)return;
      ArrayResize(arr,count+1);
      arr[count].low=lo;arr[count].high=hi;arr[count].score=0;
      arr[count].touches=0;arr[count].lastTouch=0;
      arr[count].isSupport=support;arr[count].active=true;
      arr[count].id=(support?"S":"R")+IntegerToString(count+1);
      count++;
   }
   void Score(const string symbol,ENUM_TIMEFRAMES tf,PriceZone &arr[],bool support,double atr)
   {
      int bars=MathMin(m_lookback,Bars(symbol,tf)-m_right-2);
      double price=iClose(symbol,tf,1);
      for(int i=0;i<ArraySize(arr);i++)
      {
         int hits=0;datetime last=0;
         for(int s=1;s<bars;s++)
         {
            double hi=iHigh(symbol,tf,s),lo=iLow(symbol,tf,s),cl=iClose(symbol,tf,s);
            bool hit=(support?(lo<=arr[i].high && hi>=arr[i].low && cl>=lo):
                               (hi>=arr[i].low && lo<=arr[i].high && cl<=hi));
            if(hit){hits++;datetime t=iTime(symbol,tf,s);if(t>last)last=t;}
         }
         arr[i].touches=hits;arr[i].lastTouch=last;
         double recency=(last>0?MathMax(0.0,1.0-(double)(TimeCurrent()-last)/(86400.0*30.0)):0);
         double dist=MathAbs(price-(support?arr[i].high:arr[i].low));
         double proximity=(atr>0?MathMax(0.0,1.0-dist/(atr*5.0)):0);
         arr[i].score=MathMin(100.0,MathMin(48.0,hits*12.0)+recency*22.0+proximity*20.0+10.0);
         arr[i].active=(hits>=m_minTouches);
      }
   }
   void Draw(const string symbol,ENUM_TIMEFRAMES tf,PriceZone &arr[],color c)
   {
      datetime from=iTime(symbol,tf,MathMin(m_lookback,Bars(symbol,tf)-2));
      datetime to=TimeCurrent()+PeriodSeconds(tf)*30;
      for(int i=0;i<ArraySize(arr);i++)
      {
         string name=m_prefix+arr[i].id;
         if(!arr[i].active || arr[i].score<m_minScore){ObjectDelete(0,name);continue;}
         if(ObjectFind(0,name)<0)ObjectCreate(0,name,OBJ_RECTANGLE,0,from,arr[i].high,to,arr[i].low);
         ObjectMove(0,name,0,from,arr[i].high);ObjectMove(0,name,1,to,arr[i].low);
         ObjectSetInteger(0,name,OBJPROP_COLOR,c);
         ObjectSetInteger(0,name,OBJPROP_FILL,true);
         ObjectSetInteger(0,name,OBJPROP_BACK,true);
      }
   }
public:
   void Configure(int lookback,int left,int right,double widthATR,int minTouches,double minScore,int maxZones)
   {
      m_lookback=lookback;m_left=left;m_right=right;m_widthATR=widthATR;
      m_minTouches=minTouches;m_minScore=minScore;m_maxZones=maxZones;
      m_prefix="NORO_SR_ZONE_";
   }
   void Update(const string symbol,ENUM_TIMEFRAMES tf,double atr)
   {
      ArrayResize(m_supports,0);ArrayResize(m_resistances,0);
      int ns=0,nr=0;
      int bars=MathMin(m_lookback,Bars(symbol,tf)-m_right-2);
      if(bars<=m_left+m_right+5)return;
      for(int s=m_right+1;s<bars;s++)
      {
         if(Pivot(symbol,tf,s,false))Add(m_supports,ns,iLow(symbol,tf,s),true,atr);
         if(Pivot(symbol,tf,s,true))Add(m_resistances,nr,iHigh(symbol,tf,s),false,atr);
      }
      Score(symbol,tf,m_supports,true,atr);Score(symbol,tf,m_resistances,false,atr);
      Draw(symbol,tf,m_supports,clrSeaGreen);Draw(symbol,tf,m_resistances,clrIndianRed);
   }
   void UpdateContext(const string symbol,ENUM_TIMEFRAMES confirmTF,ENUM_TIMEFRAMES contextTF,double atr){}
   int SupportCount(){return ArraySize(m_supports);}
   int ResistanceCount(){return ArraySize(m_resistances);}
   bool GetSupport(int i,PriceZone &z){if(i<0||i>=ArraySize(m_supports))return false;z=m_supports[i];return true;}
   bool GetResistance(int i,PriceZone &z){if(i<0||i>=ArraySize(m_resistances))return false;z=m_resistances[i];return true;}
   int NearestSupport(double p,double minScore)
   {
      int b=-1;double d=DBL_MAX;
      for(int i=0;i<ArraySize(m_supports);i++){double x=MathAbs(p-m_supports[i].high);if(m_supports[i].active&&m_supports[i].score>=minScore&&m_supports[i].high<=p&&x<d){d=x;b=i;}}
      return b;
   }
   int NearestResistance(double p,double minScore)
   {
      int b=-1;double d=DBL_MAX;
      for(int i=0;i<ArraySize(m_resistances);i++){double x=MathAbs(m_resistances[i].low-p);if(m_resistances[i].active&&m_resistances[i].score>=minScore&&m_resistances[i].low>=p&&x<d){d=x;b=i;}}
      return b;
   }
   void ClearChartObjects(){for(int i=ObjectsTotal(0)-1;i>=0;i--){string n=ObjectName(0,i);if(StringFind(n,m_prefix)==0)ObjectDelete(0,n);}}
};
#endif