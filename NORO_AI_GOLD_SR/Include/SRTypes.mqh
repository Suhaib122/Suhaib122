#ifndef NORO_SR_TYPES_MQH
#define NORO_SR_TYPES_MQH
enum SignalAction { SIGNAL_HOLD=0, SIGNAL_BUY=1, SIGNAL_SELL=-1 };
struct PriceZone
{
   double low;
   double high;
   double score;
   int touches;
   datetime lastTouch;
   bool isSupport;
   bool active;
   string id;
};
struct SignalResult
{
   SignalAction action;
   double probabilityBuy;
   double probabilitySell;
   double probabilityHold;
   double entryPrice;
   double stopPrice;
   double targetPrice;
   string setup;
   string reason;
};
#endif
