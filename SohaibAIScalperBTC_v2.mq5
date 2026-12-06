//+------------------------------------------------------------------+
//|  Sohaib AI Scalper BTC 2.00  -  بوت سكالبينغ ذكاء اصطناعي للبيتكوين  |
//|  BTCUSD# M5, 24/7. Mavrik-style scalp engine, SL/TP/trailing in   |
//|  H1-ATR units, ONNX AI trained on simulated BTC outcomes.        |
//|                                                                  |
//|  Engine (same as Mavrik, reverse-engineered from 2045 trades):   |
//|   - decision on every M15 slot (hh:00/15/30/45) inside the       |
//|     session window (default 10:00-14:00 server)                  |
//|   - SL 38 USD, TP 33 USD, trailing: at +1.10 USD the SL follows  |
//|     the price at 0.38 USD                                        |
//|   - one open position by default; optional entry guards            |
//|  AI: GradientBoosting model (ONNX, embedded) trained on Mavrik's |
//|  decisions Jan-Aug 2026; output class labels require verification.         |
//|  1.10: automatic news filter (MT5 economic calendar, refreshed   |
//|        every hour), trend filter on by default.                  |
//|        Default: no entries 30 min before/after high USD news and  |
//|        close losing positions 30 min before the release.          |
//+------------------------------------------------------------------+
#property copyright "Sohaib"
#property version   "2.00"
#property description "بوت سكالبينغ للبيتكوين بالذكاء الاصطناعي (ONNX) - Sohaib AI Scalper BTC"
#property description "M15 scalps on BTCUSD#, ATR-scaled SL/TP/trailing, ONNX AI risk filter."
#include <Trade\Trade.mqh>
#include "SohaibAIBtc_selftest.mqh"
#include "SohaibAI_News.mqh"
#resource "\\Experts\\SohaibAI\\Btc\\SohaibAIBtc_B.onnx" as uchar ExtModelB[]

#define N_FEAT 27

enum ENUM_AI_MODE
  {
   AI_FULL      = 0, // الذكاء يقرر الدخول والاتجاه (AI decides entry + direction)
   AI_DIRECTION = 1, // الذكاء يقرر الاتجاه فقط (AI direction only, always trade)
   SELL_ONLY    = 2, // بيع فقط بدون ذكاء (Sell only, no AI)
   BUY_ONLY     = 3  // شراء فقط بدون ذكاء (Buy only, no AI)
  };

input group "=== عام (General) ==="
input double InpLots          = 0.05;     // اللوت (Lots)
input long   InpMagic         = 20261204; // رقم الماجيك (Magic number)
input string InpComment       = "Sohaib AI Scalper"; // تعليق الصفقة (Order comment)
input int    InpMaxPositions  = 1;        // أقصى عدد صفقات مفتوحة (Max open positions)
input int    InpMaxSpreadPts  = 4000;     // أقصى سبريد بالنقاط (Max spread, points)
input int    InpSlippagePts   = 30;     // الانزلاق المسموح بالنقاط (Max slippage, points)
input group "=== حماية الدخول (Entry guards) ==="
input bool   InpNoOppositePos = true;     // لا تفتح عكس اتجاه صفقة قائمة (Block opposite positions)
input int    InpMinGapMinutes = 30;       // أقل فاصل بين دخولين ناجحين؛ 0 يعطل (Minimum gap; 0 disables)
input double InpMaxSpreadATR  = 0.05;     // أقصى السبريد كنسبة من ATR الساعة؛ 0 يعطل (Max spread / H1 ATR; 0 disables)

input group "=== الذكاء الاصطناعي (AI) ==="
input ENUM_AI_MODE InpAIMode  = AI_FULL;  // وضع الذكاء الاصطناعي (AI mode)
input double InpMaxNoTrade    = 0.08;     // عتبة الفلتر الحالية؛ معنى الخانات يتوقف على ترتيب فئات ONNX (existing threshold; verify model labels)
input bool   InpDayLock       = false;    // اتجاه واحد لكل يوم (One direction per day)
input bool   InpLogFeatures   = false;    // تسجيل المدخلات بملف (Log features to CSV)

input group "=== إدارة الصفقة (Trade management, USD) ==="
input double InpSL_USD        = 3.0;      // وقف الخسارة × ATR ساعة (Stop loss, x ATR14 H1)
input double InpTP_USD        = 2.61;     // الهدف × ATR ساعة (Take profit, x ATR14 H1)
input bool   InpTrailOn       = true;     // تفعيل التريلينغ (Enable trailing stop)
input double InpTrailStart    = 0.20;     // بداية التريلينغ بعد ربح × ATR (Trailing start, x ATR14 H1)
input double InpTrailDist     = 0.0667;   // مسافة التريلينغ × ATR (Trailing distance, x ATR14 H1)
input double InpTrailStep     = 0.13;     // خطوة التريلينغ كنسبة من المسافة (Trailing step, fraction of distance)

input group "=== أوقات التداول - توقيت السيرفر (Sessions, server time) ==="
input int    InpS1Start       = 0;        // بداية الفترة الأولى (Session 1 start hour)
input int    InpS1End         = 24;       // نهاية الفترة الأولى (Session 1 end hour)
input bool   InpS2On          = false;    // تفعيل الفترة الثانية (Enable session 2)
input int    InpS2Start       = 19;       // بداية الفترة الثانية = 18 أوسلو (Session 2 start, 19 = Oslo 18)
input int    InpS2End         = 23;       // نهاية الفترة الثانية = 22 أوسلو (Session 2 end, 23 = Oslo 22)
input int    InpSlotMinutes   = 15;       // الدخول كل كم دقيقة (Entry slot, minutes)

input group "=== الأيام (Days) ==="
input bool   InpSat           = true;     // السبت (Saturday)
input bool   InpSun           = true;     // الأحد (Sunday)
input bool   InpMon           = true;     // الإثنين (Monday)
input bool   InpTue           = true;     // الثلاثاء (Tuesday)
input bool   InpWed           = true;     // الأربعاء (Wednesday)
input bool   InpThu           = true;     // الخميس (Thursday)
input bool   InpFri           = true;     // الجمعة (Friday)

input group "=== الحماية (Protection) ==="
input bool   InpTrendFilter   = true;     // فلتر الترند القوي (Strong-trend filter)
input double InpTrendATR      = 10.0;     // بعد السعر عن SMA200 ساعة بوحدات ATR (Distance from H1 SMA200, x ATR14 H1)
input bool   InpDailyStopOn   = false;    // حد خسارة يومي (Daily loss stop)
input double InpDailyStop     = 20.0;     // حد الخسارة اليومي بعملة الحساب (Daily loss limit, account currency)

input group "=== فلتر الأخبار التلقائي (Automatic news filter) ==="
input bool   InpNewsOn        = true;     // تفعيل فلتر الأخبار (Enable news filter)
input int    InpNewsBefore    = 30;       // دقائق قبل الخبر بدون دخول (No new entries, minutes before news)
input int    InpNewsAfter     = 30;       // دقائق بعد الخبر بدون دخول (No new entries, minutes after news)
input ENUM_NEWS_IMPORTANCE InpNewsImportance = NEWS_HIGH; // مستوى أهمية الخبر (News importance)
input string InpNewsCurrencies = "USD";   // العملات مفصولة بفاصلة (Currencies, comma separated)
input ENUM_NEWS_ACTION InpNewsAction = NEWS_CLOSE_LOSING; // ماذا يفعل عند الخبر (What to do at news)
input int    InpNewsCloseMin  = 30;       // إغلاق الصفقات قبل الخبر بكم دقيقة (Close positions, minutes before news)
input string InpNewsSkipNames = "Crude Oil,Auction"; // أخبار يتجاهلها (Ignore events containing)
input string InpNewsOnlyNames = "";       // فقط هذه الأخبار - فارغ = الكل (Only events containing, empty = all)
input int    InpNewsRefreshMin = 60;      // تحديث الأخبار كل كم دقيقة (Refresh calendar every N minutes)
input bool   InpNewsSaveCSV   = true;     // حفظ نسخة من الأخبار للاختبار (Save a CSV copy for backtests)
input int    InpServerGMT     = 2;        // توقيت السيرفر شتاءً للاختبار (Server GMT offset in winter, tester only)

input group "=== لوحة المعلومات (Dashboard) ==="
input bool   InpShowPanel     = true;     // إظهار لوحة المعلومات (Show info panel)
input int    InpPanelX        = 12;       // مكان اللوحة أفقياً بالبكسل (Panel X offset, px)
input int    InpPanelY        = 22;       // مكان اللوحة عمودياً بالبكسل (Panel Y offset, px)
input int    InpPanelFont     = 11;       // حجم الخط 8-20 (Font size)

int      gB_Model = 0, gB_S1S = 0, gB_S1E = 24, gB_Mode = 0, gB_Trend = 1;
bool     gB_Sat = true, gB_Sun = true, gB_Lock = false;
double   gB_TrendATR = 10.0, gB_MaxP = 0.08, g_AH = 0;
CTrade   g_trade;
long     g_onnx = INVALID_HANDLE;
datetime g_lastSlot = 0;
long     g_dayKey = -1;
int      g_dayDir = 0;
int      g_logH = INVALID_HANDLE;
datetime g_lastEntry = 0;
string   g_status = "";

//--------------------------------------------------------------------
void Log(string s) { Print("[SohaibAI] ", s); }

bool InitONNX()
  {
   g_onnx = OnnxCreateFromBuffer(ExtModelB, ONNX_DEFAULT);
   if(g_onnx == INVALID_HANDLE) { Log("ONNX load failed, error " + (string)GetLastError()); return false; }
   const ulong in[] = {1, N_FEAT};
   const ulong o0[] = {1};
   const ulong o1[] = {1, 3};
   if(!OnnxSetInputShape(g_onnx, 0, in) || !OnnxSetOutputShape(g_onnx, 0, o0) || !OnnxSetOutputShape(g_onnx, 1, o1))
     { Log("ONNX shape error " + (string)GetLastError()); return false; }
   return true;
  }

// Raw ONNX output slots copied in tensor order; class meanings are not verified here.
bool RunAI(const double &f[], double &p[])
  {
   matrixf x; x.Resize(1, N_FEAT);
   for(int k = 0; k < N_FEAT; k++) x[0][k] = (float)f[k];
   long lbl[]; ArrayResize(lbl, 1);
   matrixf prb; prb.Resize(1, 3);
   if(!OnnxRun(g_onnx, ONNX_NO_CONVERSION, x, lbl, prb)) { Log("ONNX run error " + (string)GetLastError()); return false; }
   ArrayResize(p, 3);
   for(int k = 0; k < 3; k++)
     {
      p[k] = (double)prb[0][k];
      if(!MathIsValidNumber(p[k]) || p[k] < 0.0 || p[k] > 1.0)
        {
         Log(StringFormat("AI invalid output slot %d: %.8f", k, p[k]));
         return false;
        }
     }
   return true;
  }

bool SelfTest()
  {
   bool ok = true;
   for(int r = 0; r < ST_N; r++)
     {
      double f[N_FEAT], p[];
      for(int k = 0; k < N_FEAT; k++) f[k] = (double)ST_X[r][k];
      if(!RunAI(f, p)) return false;
      float e[3];
      for(int k = 0; k < 3; k++) e[k] = (gB_Model == 0) ? ST_PA[r][k] : ST_PB[r][k];
      for(int k = 0; k < 3; k++) if(MathAbs(p[k] - (double)e[k]) > 0.0005) ok = false;
      Log(StringFormat("ONNX self-test %d: got %.5f/%.5f/%.5f expected %.5f/%.5f/%.5f", r, p[0], p[1], p[2], e[0], e[1], e[2]));
     }
   Log(ok ? "ONNX self-test OK" : "ONNX self-test MISMATCH");
   return ok;
  }

//--------------------------------------------------------------------
// Features (identical to features.py). All from completed bars.
double ATR14(const MqlRates &r[], int i)
  {
   double s = 0;
   for(int q = i - 13; q <= i; q++) s += MathMax(r[q].high, r[q-1].close) - MathMin(r[q].low, r[q-1].close);
   return s / 14.0;
  }
double RSI14(const MqlRates &r[], int i)
  {
   double g = 0, l = 0;
   for(int q = i - 13; q <= i; q++) { double d = r[q].close - r[q-1].close; if(d > 0) g += d; else l -= d; }
   return (g + l == 0) ? 50.0 : 100.0 * g / (g + l);
  }
double SMA(const MqlRates &r[], int i, int n)
  {
   double s = 0; for(int q = i - n + 1; q <= i; q++) s += r[q].close; return s / n;
  }

bool BuildFeatures(datetime s, double &f[])
  {
   MqlRates m[], h[];
   ArraySetAsSeries(m, false); ArraySetAsSeries(h, false);
   int nm = CopyRates(_Symbol, PERIOD_M5, 0, 420, m);
   int nh = CopyRates(_Symbol, PERIOD_H1, 0, 300, h);
   if(nm < 400 || nh < 260) return false;
   int i = nm - 1; while(i >= 0 && m[i].time >= s) i--;              // last M5 bar that opened before s
   int j = nh - 1; while(j >= 0 && h[j].time > s - 3600) j--;        // last H1 bar fully closed at s
   if(i < 300 || j < 220) return false;
   double A = ATR14(m, i), px = m[i].close;
   if(A <= 0) return false;
   ArrayResize(f, N_FEAT);
   int k = 0;
   int lb[8] = {1, 3, 6, 12, 24, 48, 96, 288};
   for(int q = 0; q < 8; q++) f[k++] = (px - m[i - lb[q]].close) / A;
   f[k++] = (px - SMA(m, i, 20)) / A;
   f[k++] = (px - SMA(m, i, 50)) / A;
   f[k++] = (px - SMA(m, i, 200)) / A;
   f[k++] = RSI14(m, i);
   f[k++] = 100.0 * A / px;
   double hi = -DBL_MAX, lo = DBL_MAX;
   for(int q = i - 11; q <= i; q++) { hi = MathMax(hi, m[q].high); lo = MathMin(lo, m[q].low); }
   f[k++] = (hi - lo) / A;
   double AH = ATR14(h, j);
   if(AH <= 0) return false;
   g_AH = AH;
   int hl[4] = {1, 4, 12, 24};
   for(int q = 0; q < 4; q++) f[k++] = (px - h[j - hl[q]].close) / AH;
   f[k++] = (px - SMA(h, j, 50)) / AH;
   f[k++] = (px - SMA(h, j, 200)) / AH;
   f[k++] = RSI14(h, j);
   f[k++] = 100.0 * AH / px;
   // today (server day) from M5
   datetime d0 = s - (s % 86400);
   int a = i; while(a > 0 && m[a-1].time >= d0) a--;
   if(m[a].time < d0) return false;                                  // no bar of today yet
   double dop = m[a].open, dhi = -DBL_MAX, dlo = DBL_MAX;
   for(int q = a; q <= i; q++) { dhi = MathMax(dhi, m[q].high); dlo = MathMin(dlo, m[q].low); }
   f[k++] = (px - dop) / AH;
   f[k++] = (px - dlo) / (dhi - dlo + 1e-9);
   f[k++] = (dhi - dlo) / AH;
   // previous day from H1 bars
   int e = nh - 1; while(e >= 0 && h[e].time >= d0) e--;
   if(e < 1) return false;
   long pdk = (long)h[e].time / 86400;
   int b = e; while(b > 0 && (long)h[b-1].time / 86400 == pdk) b--;
   double po = h[b].open, pc = h[e].close, ph = -DBL_MAX, pl = DBL_MAX;
   for(int q = b; q <= e; q++) { ph = MathMax(ph, h[q].high); pl = MathMin(pl, h[q].low); }
   f[k++] = (pc - po) / AH;
   f[k++] = (px - pl) / (ph - pl + 1e-9);
   return (k == N_FEAT);
  }

//--------------------------------------------------------------------
int CountPositions()
  {
   int n = 0;
   for(int q = PositionsTotal() - 1; q >= 0; q--)
     {
      ulong t = PositionGetTicket(q);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic) n++;
     }
   return n;
  }

bool HasOppositePosition(const int dir)
  {
   if(dir == 0) return false;
   long opposite = (dir > 0) ? POSITION_TYPE_SELL : POSITION_TYPE_BUY;
   for(int q = PositionsTotal() - 1; q >= 0; q--)
     {
      ulong t = PositionGetTicket(q);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetInteger(POSITION_TYPE) == opposite) return true;
     }
   return false;
  }

void RestoreLastEntryTime()
  {
   g_lastEntry = 0;
   if(InpMinGapMinutes <= 0) return;
   datetime now = TimeCurrent();
   long fromSeconds = (long)now - (long)InpMinGapMinutes * 60 - 60;
   if(fromSeconds < 0) fromSeconds = 0;
   if(!HistorySelect((datetime)fromSeconds, now + 60)) return;
   for(int q = 0; q < HistoryDealsTotal(); q++)
     {
      ulong t = HistoryDealGetTicket(q);
      if(t == 0) continue;
      if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol || HistoryDealGetInteger(t, DEAL_MAGIC) != InpMagic) continue;
      if(HistoryDealGetInteger(t, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      datetime entryTime = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
      if(entryTime > g_lastEntry) g_lastEntry = entryTime;
     }
  }

// realized P/L of today (server day) + floating, own magic only. Also returns today's first direction.
double TodayPL(datetime d0, int &firstDir)
  {
   double pl = 0; firstDir = 0; datetime firstT = 0;
   if(HistorySelect(d0, TimeCurrent() + 60))
     {
      for(int q = 0; q < HistoryDealsTotal(); q++)
        {
         ulong t = HistoryDealGetTicket(q);
         if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol || HistoryDealGetInteger(t, DEAL_MAGIC) != InpMagic) continue;
         long en = HistoryDealGetInteger(t, DEAL_ENTRY);
         if(en == DEAL_ENTRY_IN)
           {
            datetime tt = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
            if(firstT == 0 || tt < firstT) { firstT = tt; firstDir = (HistoryDealGetInteger(t, DEAL_TYPE) == DEAL_TYPE_BUY) ? 1 : -1; }
           }
         pl += HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_COMMISSION);
        }
     }
   for(int q = PositionsTotal() - 1; q >= 0; q--)
     {
      ulong t = PositionGetTicket(q);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic)
         pl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return pl;
  }

bool DayAllowed(int wd)
  {
   switch(wd) { case 0: return gB_Sun; case 6: return gB_Sat; case 1: return InpMon; case 2: return InpTue; case 3: return InpWed; case 4: return InpThu; case 5: return InpFri; }
   return false;
  }
bool InSession(int hr)
  {
   if(hr >= gB_S1S && hr < gB_S1E) return true;
   if(InpS2On && hr >= InpS2Start && hr < InpS2End) return true;
   return false;
  }

void WriteLog(datetime s, const double &f[], const double &p[], int act, string why)
  {
   if(!InpLogFeatures) return;
   if(g_logH == INVALID_HANDLE)
     {
      g_logH = FileOpen("SohaibAIScalper_features.csv", FILE_WRITE | FILE_CSV | FILE_ANSI, ';');
      if(g_logH == INVALID_HANDLE) return;
     }
   string line = (string)(long)s;
   for(int k = 0; k < ArraySize(f); k++) line += ";" + DoubleToString(f[k], 8);
   for(int k = 0; k < ArraySize(p); k++) line += ";" + DoubleToString(p[k], 6);
   line += ";" + (string)act + ";" + why;
   FileWriteString(g_logH, line + "\n");
  }

//--------------------------------------------------------------------
void Decide(datetime s)
  {
   MqlDateTime t; TimeToStruct(s, t);
   if(!DayAllowed(t.day_of_week)) return;
   if(!InSession(t.hour)) return;
   if(InpSlotMinutes > 0 && (t.min % InpSlotMinutes) != 0) return;

   double f[], p[] = {0, 0, 0};
   if(!BuildFeatures(s, f)) { Log("features not ready at " + TimeToString(s)); return; }
   bool needAI = (gB_Mode == AI_FULL || gB_Mode == AI_DIRECTION);
   if(needAI && !RunAI(f, p)) return;

   datetime d0 = s - (s % 86400);
   int firstDir = 0;
   double dayPL = TodayPL(d0, firstDir);
   string why = "";
   int dir = 0;
   if(gB_Mode == SELL_ONLY) dir = -1;
   else if(gB_Mode == BUY_ONLY) dir = 1;
   else
     {
      // Keep the original slot-based decision until the ONNX class labels are verified.
      dir = (p[1] <= p[2]) ? -1 : 1;
      if(gB_Mode == AI_FULL && MathMin(p[1], p[2]) > gB_MaxP) { why = "ai_risk"; dir = 0; }
     }
   g_pDir0 = dir; g_pHave = needAI; g_pPs = p[1]; g_pPb = p[2]; g_pT = s;
   g_pLean = (gB_Mode == SELL_ONLY) ? -1 : ((gB_Mode == BUY_ONLY) ? 1 : ((p[1] <= p[2]) ? -1 : 1));
   if(dir != 0 && gB_Lock && firstDir != 0) dir = firstDir;
   if(dir != 0 && gB_Trend != 0)
     {
      double x = f[19];   // h_dsma200: (price - SMA200 H1) / ATR14 H1
      if(dir < 0 && x > gB_TrendATR)  { why = "trend_block"; dir = 0; }
      if(dir > 0 && x < -gB_TrendATR) { why = "trend_block"; dir = 0; }
     }
   if(dir != 0) { string nw = ""; if(NewsBlocked(s, nw)) { why = "news_block (" + nw + ")"; dir = 0; } }
   if(dir != 0 && InpDailyStopOn && dayPL <= -InpDailyStop) { why = "daily_stop"; dir = 0; }
   if(dir != 0 && CountPositions() >= InpMaxPositions) { why = "max_positions"; dir = 0; }
   if(dir != 0 && InpNoOppositePos && HasOppositePosition(dir)) { why = "opposite_position"; dir = 0; }
   if(dir != 0 && InpMinGapMinutes > 0 && g_lastEntry > 0 &&
      (TimeCurrent() - g_lastEntry) < (long)InpMinGapMinutes * 60) { why = "entry_cooldown"; dir = 0; }
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(dir != 0 && InpMaxSpreadPts > 0 && (ask - bid) / pt > InpMaxSpreadPts) { why = "spread"; dir = 0; }
   if(dir != 0 && InpMaxSpreadATR > 0.0 && (g_AH <= 0.0 || (ask - bid) > InpMaxSpreadATR * g_AH))
     { why = "spread_atr"; dir = 0; }

   if(dir != 0)
     {
      int dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      bool ok;
      if(dir < 0) ok = g_trade.Sell(InpLots, _Symbol, bid, NormalizeDouble(bid + InpSL_USD * g_AH, dg), InpTP_USD > 0 ? NormalizeDouble(bid - InpTP_USD * g_AH, dg) : 0, InpComment);
      else        ok = g_trade.Buy(InpLots, _Symbol, ask, NormalizeDouble(ask - InpSL_USD * g_AH, dg), InpTP_USD > 0 ? NormalizeDouble(ask + InpTP_USD * g_AH, dg) : 0, InpComment);
      if(ok) g_lastEntry = TimeCurrent();
      why = ok ? (dir < 0 ? "SELL" : "BUY") : "order_failed_" + (string)g_trade.ResultRetcode();
     }
   WriteLog(s, f, p, dir, why);
   g_pWhy = why;
   g_status = StringFormat("%s  ONNX[0..2]=%.2f/%.2f/%.2f -> %s | day P/L %.2f", TimeToString(s), p[0], p[1], p[2], why, dayPL);
  }

void Trail()
  {
   if(!InpTrailOn) return;
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double minD = MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * pt;
   for(int q = PositionsTotal() - 1; q >= 0; q--)
     {
      ulong t = PositionGetTicket(q);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      double op = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      // ATR at entry is recovered from the take-profit distance (TP = InpTP_USD x ATR14 H1 at entry)
      double ahe = (tp > 0 && InpTP_USD > 0) ? MathAbs(tp - op) / InpTP_USD : g_AH;
      if(ahe <= 0) continue;
      double tstart = InpTrailStart * ahe, dist = MathMax(InpTrailDist * ahe, minD + pt), step = MathMax(InpTrailStep * dist, pt);
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL)
        {
         if(op - ask < tstart) continue;
         double nsl = NormalizeDouble(ask + dist, dg);
         if(sl == 0 || nsl <= sl - step) g_trade.PositionModify(t, nsl, tp);
        }
      else
        {
         if(bid - op < tstart) continue;
         double nsl = NormalizeDouble(bid - dist, dg);
         if(sl == 0 || nsl >= sl + step) g_trade.PositionModify(t, nsl, tp);
        }
     }
  }

void CloseForNews()
  {
   for(int q = PositionsTotal() - 1; q >= 0; q--)
     {
      ulong t = PositionGetTicket(q);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      double pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(gN_Action == NEWS_CLOSE_LOSING && pl >= 0) continue;
      if(g_trade.PositionClose(t)) { gN_Closed++; Log(StringFormat("closed #%I64u before news (P/L %.2f): %s", t, pl, NewsNextText(TimeCurrent() - gN_After * 60))); }
     }
  }

void SetNewsParams()
  {
   gN_On = InpNewsOn; gN_Before = InpNewsBefore; gN_After = InpNewsAfter; gN_Imp = (int)InpNewsImportance;
   gN_Cur = InpNewsCurrencies; gN_Action = (int)InpNewsAction; gN_CloseMin = InpNewsCloseMin;
   gN_Skip = InpNewsSkipNames; gN_Only = InpNewsOnlyNames; gN_Refresh = InpNewsRefreshMin;
   gN_Save = InpNewsSaveCSV; gN_GMTWinter = InpServerGMT; gN_UsDst = true;
  }

//--------------------------------------------------------------------
//====================================================================
//  لوحة المعلومات (Dashboard) - display only, never touches trading
//====================================================================
#define PN "SAIB_"
#define PN_ROWS 17
datetime g_pT = 0;                 // time of the last AI reading (slot)
int      g_pDir0 = 0, g_pLean = 0; // signal before filters / leaning side
bool     g_pHave = false;
double   g_pPs = 0, g_pPb = 0;     // ONNX output slots 1 and 2; meanings unverified
string   g_pWhy = "";
bool     g_pOn = false, g_pDirty = false;
ulong    g_pLastTick = 0, g_pLastPL = 0;
double   g_pRealD = 0, g_pRealW = 0, g_pFloat = 0;
double   g_pAHlive = 0, g_pTrendX = 0;
ulong    g_pLastSlow = 0;
int      g_pFS = 11, g_pRH = 22, g_pW = 385, g_pX = 12, g_pY = 22;
string   g_pTxt[PN_ROWS * 3 + 4];
color    g_pCol[PN_ROWS * 3 + 4];

color PC_BG = C'16,20,30', PC_BORDER = C'70,82,110', PC_LABEL = C'160,172,195', PC_WHITE = C'238,242,250';
color PC_GREEN = C'70,225,130', PC_RED = C'255,95,95', PC_AMBER = C'255,195,70', PC_BLUE = C'110,180,255', PC_GRAY = C'120,130,150';

string PFmt(double v, int dg, bool sign = false)
  {
   string s = DoubleToString(MathAbs(v), dg);
   int p = StringFind(s, ".");
   string ip = (p < 0) ? s : StringSubstr(s, 0, p), fp = (p < 0) ? "" : StringSubstr(s, p);
   string o = ""; int n = StringLen(ip);
   for(int i = 0; i < n; i++) { if(i > 0 && (n - i) % 3 == 0) o += ","; o += ShortToString((ushort)StringGetCharacter(ip, i)); }
   string sg = (v < 0 && MathAbs(v) >= MathPow(10, -dg) / 2) ? "-" : (sign && v > 0 ? "+" : "");
   return sg + o + fp;
  }
color PPnl(double v) { return v > 0.004 ? PC_GREEN : (v < -0.004 ? PC_RED : PC_WHITE); }

// index map: 0 bg, 1 title, 2 subtitle, then rows: label = 3+r*3, value1 = 4+r*3, value2 = 5+r*3
void PMake(string name, ENUM_OBJECT type)
  {
   if(ObjectFind(0, PN + name) >= 0) ObjectDelete(0, PN + name);
   ObjectCreate(0, PN + name, type, 0, 0, 0);
   ObjectSetInteger(0, PN + name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, PN + name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, PN + name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, PN + name, OBJPROP_BACK, false);
  }
void PLabel(string name, int x, int y, ENUM_ANCHOR_POINT anc, int fs, string font, color c)
  {
   PMake(name, OBJ_LABEL);
   ObjectSetInteger(0, PN + name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, PN + name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, PN + name, OBJPROP_ANCHOR, anc);
   ObjectSetInteger(0, PN + name, OBJPROP_FONTSIZE, fs);
   ObjectSetString(0, PN + name, OBJPROP_FONT, font);
   ObjectSetInteger(0, PN + name, OBJPROP_COLOR, c);
   ObjectSetString(0, PN + name, OBJPROP_TEXT, " ");
  }
// update only when text or colour changed (no flicker)
void PSet(int idx, string name, string txt, color c)
  {
   if(txt == "") txt = ShortToString(0x00A0);
   if(g_pTxt[idx] != txt) { g_pTxt[idx] = txt; ObjectSetString(0, PN + name, OBJPROP_TEXT, txt); g_pDirty = true; }
   if(g_pCol[idx] != c)   { g_pCol[idx] = c;   ObjectSetInteger(0, PN + name, OBJPROP_COLOR, c); g_pDirty = true; }
  }
void PRow(int r, string label, string v1, color c1, string v2 = "", color c2 = clrWhite)
  {
   PSet(3 + r * 3, "L" + (string)r, label, PC_LABEL);
   PSet(4 + r * 3, "A" + (string)r, v1, c1);
   PSet(5 + r * 3, "B" + (string)r, v2, c2);
  }

void PanelUpdate(bool force);
void PanelInit()
  {
   g_pOn = InpShowPanel && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));
   if(!g_pOn) return;
   g_pFS = (int)MathMax(8, MathMin(20, InpPanelFont));
   g_pRH = (int)MathRound(g_pFS * 2.05);
   g_pW = g_pFS * 36; g_pX = InpPanelX; g_pY = InpPanelY;
   int top = g_pFS * 5 + 6;
   int H = top + PN_ROWS * g_pRH + 12;
   PMake("bg", OBJ_RECTANGLE_LABEL);
   ObjectSetInteger(0, PN + "bg", OBJPROP_XDISTANCE, g_pX);
   ObjectSetInteger(0, PN + "bg", OBJPROP_YDISTANCE, g_pY);
   ObjectSetInteger(0, PN + "bg", OBJPROP_XSIZE, g_pW);
   ObjectSetInteger(0, PN + "bg", OBJPROP_YSIZE, H);
   ObjectSetInteger(0, PN + "bg", OBJPROP_BGCOLOR, PC_BG);
   ObjectSetInteger(0, PN + "bg", OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, PN + "bg", OBJPROP_COLOR, PC_BORDER);
   ObjectSetInteger(0, PN + "bg", OBJPROP_WIDTH, 1);
   int xr = g_pX + g_pW - 14, xl = g_pX + 14;
   PLabel("T", xr, g_pY + 8, ANCHOR_RIGHT_UPPER, g_pFS + 3, "Tahoma Bold", PC_AMBER);
   PLabel("S", xr, g_pY + 8 + g_pFS * 2 + 4, ANCHOR_RIGHT_UPPER, g_pFS - 2, "Tahoma", PC_GRAY);
   PLabel("V", xl, g_pY + 8 + 2, ANCHOR_LEFT_UPPER, g_pFS - 1, "Tahoma Bold", PC_BLUE);
   for(int i = 0; i < PN_ROWS * 3 + 4; i++) { g_pTxt[i] = "\x01"; g_pCol[i] = clrNONE; }
   for(int r = 0; r < PN_ROWS; r++)
     {
      int y = g_pY + top + r * g_pRH;
      PLabel("L" + (string)r, xr, y, ANCHOR_RIGHT_UPPER, g_pFS, "Tahoma", PC_LABEL);
      if(r == 0 || r == 14)   // status banner and news name: one line, right aligned, no label
         PLabel("A" + (string)r, xr, y, ANCHOR_RIGHT_UPPER, r == 0 ? g_pFS + 1 : g_pFS - 1, r == 0 ? "Tahoma Bold" : "Tahoma", PC_WHITE);
      else
         PLabel("A" + (string)r, xl + (int)(g_pFS * 9.2), y, ANCHOR_LEFT_UPPER, g_pFS, "Tahoma Bold", PC_WHITE);
      PLabel("B" + (string)r, xl, y, ANCHOR_LEFT_UPPER, g_pFS, "Tahoma Bold", PC_WHITE);
     }
   EventSetTimer(1);
   PanelUpdate(true);
  }

void PanelDelete()
  {
   ObjectsDeleteAll(0, PN);
   ChartRedraw(0);
  }

string PNewsReason()
  {
   string nw = "";
   if(NewsBlocked(TimeCurrent(), nw)) return nw;
   return "";
  }

void PanelUpdate(bool force)
  {
   if(!g_pOn) return;
   ulong now = GetTickCount64();
   if(!force && now - g_pLastTick < 450) return;
   g_pLastTick = now;
   g_pDirty = false;
   datetime tc = TimeCurrent();
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   string cur = AccountInfoString(ACCOUNT_CURRENCY);

   // ---- slow data (every ~1.5 s): P/L, ATR, trend
   if(force || now - g_pLastSlow >= 1500)
     {
      g_pLastSlow = now;
      datetime d0 = tc - (tc % 86400);
      MqlDateTime t; TimeToStruct(tc, t);
      datetime w0 = d0 - (datetime)(((t.day_of_week + 6) % 7) * 86400);
      g_pRealD = 0; g_pRealW = 0;
      if(HistorySelect(w0, tc + 60))
        {
         for(int q = 0; q < HistoryDealsTotal(); q++)
           {
            ulong tk = HistoryDealGetTicket(q);
            if(tk == 0) continue;
            if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol || HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic) continue;
            double v = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_SWAP) + HistoryDealGetDouble(tk, DEAL_COMMISSION);
            g_pRealW += v;
            if((datetime)HistoryDealGetInteger(tk, DEAL_TIME) >= d0) g_pRealD += v;
           }
        }
      MqlRates h[];
      ArraySetAsSeries(h, false);
      int nh = CopyRates(_Symbol, PERIOD_H1, 0, 260, h);
      if(nh >= 230)
        {
         int j = nh - 2;    // last closed H1 bar
         double a = ATR14(h, j);
         if(a > 0) { g_pAHlive = a; g_pTrendX = (h[nh - 1].close - SMA(h, j, 200)) / a; }
        }
     }
   int nb = 0, ns = 0; double fl = 0;
   for(int q = PositionsTotal() - 1; q >= 0; q--)
     {
      ulong tk = PositionGetTicket(q);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) nb++; else ns++;
      fl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   double bal = AccountInfoDouble(ACCOUNT_BALANCE), eq = AccountInfoDouble(ACCOUNT_EQUITY), fm = AccountInfoDouble(ACCOUNT_MARGIN_FREE);

   // ---- status (live checks first, then the last decision)
   string st; color sc = PC_GREEN;
   MqlDateTime tm; TimeToStruct(tc, tm);
   double mg = 0; bool mgok = OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, InpLots, ask, mg);
   double spPts = (ask - bid) / pt;
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED) || !TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
     { st = "متوقف: التداول الآلي مغلق"; sc = PC_RED; }
   else if(PNewsReason() != "")
     { st = "متوقف: فلتر الأخبار"; sc = PC_AMBER; }
   else if(!DayAllowed(tm.day_of_week) || !InSession(tm.hour))
     { st = "متوقف: خارج وقت التداول"; sc = PC_AMBER; }
   else if(mgok && fm < mg * 1.05)
     { st = "متوقف: الهامش غير كافٍ"; sc = PC_RED; }
   else if(InpMaxSpreadPts > 0 && spPts > InpMaxSpreadPts)
     { st = "متوقف: السبريد مرتفع"; sc = PC_AMBER; }
   else if(g_pWhy == "trend_block") { st = "متوقف: فلتر الترند"; sc = PC_AMBER; }
   else if(g_pWhy == "daily_stop")  { st = "متوقف: حد الخسارة اليومي"; sc = PC_RED; }
   else if(StringFind(g_pWhy, "order_failed") == 0)
     { st = (g_pWhy == "order_failed_10019") ? "متوقف: الهامش غير كافٍ" : "فشل تنفيذ الأمر"; sc = PC_RED; }
   else if(g_pWhy == "max_positions") { st = "شغّال - وصل الحد الأقصى للصفقات"; sc = PC_AMBER; }
   else if(g_pWhy == "ai_risk") { st = "شغّال - ينتظر فرصة آمنة"; sc = PC_GREEN; }
   else { st = "شغّال"; sc = PC_GREEN; }
   PRow(0, "", "● " + st, sc);

   // ---- AI signal
   string sg = "لا توجد قراءة"; color sgc = PC_GRAY;
   string tt = (g_pT > 0) ? TimeToString(g_pT, TIME_MINUTES) : "";
   if(g_pT > 0)
     {
      if(g_pDir0 > 0)      { sg = "شراء"; sgc = PC_GREEN; }
      else if(g_pDir0 < 0) { sg = "بيع";  sgc = PC_RED; }
      else                 { sg = "لا إشارة"; sgc = PC_AMBER; }
      if(!g_pHave && g_pDir0 != 0) sg += " (بدون ذكاء)";
     }
   PRow(1, "إشارة الذكاء", sg, sgc, tt, PC_GRAY);
   if(g_pT > 0 && g_pHave)
     {
      double cb = 100.0 * g_pPb, cs = 100.0 * g_pPs;
      PRow(2, "ONNX slot [2] / [1]", DoubleToString(cb, 1) + "%", PC_GRAY, DoubleToString(cs, 1) + "%", PC_GRAY);
     }
   else PRow(2, "ONNX slot [2] / [1]", "-", PC_GRAY, "", PC_GRAY);

   // ---- trend
   string tr = "جانبي"; color trc = PC_AMBER;
   if(g_pTrendX > 1.0) { tr = "صاعد"; trc = PC_GREEN; } else if(g_pTrendX < -1.0) { tr = "هابط"; trc = PC_RED; }
   if(g_pAHlive > 0) PRow(3, "اتجاه الترند", tr, trc, DoubleToString(g_pTrendX, 1) + " ATR", PC_GRAY);
   else PRow(3, "اتجاه الترند", "-", PC_GRAY);

   // ---- ATR + SL/TP
   if(g_pAHlive > 0)
     {
      PRow(4, "متوسط حركة الساعة", PFmt(g_pAHlive, 1) + " USD", PC_WHITE);
      int ld = (g_pDir0 != 0) ? g_pDir0 : ((g_pLean != 0) ? g_pLean : 1);
      double slp = (ld < 0) ? bid + InpSL_USD * g_pAHlive : ask - InpSL_USD * g_pAHlive;
      double tpp = (ld < 0) ? bid - InpTP_USD * g_pAHlive : ask + InpTP_USD * g_pAHlive;
      PRow(5, ld < 0 ? "وقف الخسارة / الهدف (بيع)" : "وقف الخسارة / الهدف (شراء)", PFmt(slp, 1), PC_RED, PFmt(tpp, 1), PC_GREEN);
     }
   else { PRow(4, "متوسط حركة الساعة", "-", PC_GRAY); PRow(5, "وقف الخسارة / الهدف", "-", PC_GRAY); }

   // ---- positions and P/L
   PRow(6, "الصفقات المفتوحة (شراء/بيع)", "▲ " + (string)nb, nb > 0 ? PC_GREEN : PC_GRAY, "▼ " + (string)ns, ns > 0 ? PC_RED : PC_GRAY);
   PRow(7, "الربح العائم", PFmt(fl, 2, true) + " " + cur, PPnl(fl));
   PRow(8, "ربح اليوم", PFmt(g_pRealD + fl, 2, true) + " " + cur, PPnl(g_pRealD + fl));
   PRow(9, "ربح الأسبوع", PFmt(g_pRealW + fl, 2, true) + " " + cur, PPnl(g_pRealW + fl));
   PRow(10, "الرصيد", PFmt(bal, 2) + " " + cur, PC_WHITE);
   PRow(11, "الإكويتي", PFmt(eq, 2) + " " + cur, eq >= bal ? PC_GREEN : PC_RED);
   PRow(12, "الهامش الحر", PFmt(fm, 2) + " " + cur, PC_WHITE);

   // ---- news
   if(gN_On)
     {
      int i = NewsFirstFrom(tc);
      if(i < gN_N)
        {
         long sec = (long)(gN_T[i] - tc), mn = sec / 60;
         string cd = (mn >= 1440) ? StringFormat("%dd %dh", (int)(mn / 1440), (int)((mn % 1440) / 60)) : (mn >= 60 ? StringFormat("%dh %dm", (int)(mn / 60), (int)(mn % 60)) : StringFormat("%dm", (int)MathMax(0, mn)));
         string nm = gN_Name[i]; if(StringLen(nm) > 30) nm = StringSubstr(nm, 0, 29) + "…";
         PRow(13, "الخبر القادم (بعد)", cd, (mn <= 60) ? PC_AMBER : PC_WHITE, TimeToString(gN_T[i], TIME_MINUTES), PC_GRAY);
         PRow(14, "", nm, PC_GRAY);
        }
      else { PRow(13, "الخبر القادم", "لا يوجد", PC_GRAY); PRow(14, "", "", PC_GRAY); }
     }
   else { PRow(13, "الخبر القادم", "الفلتر متوقف", PC_GRAY); PRow(14, "", "", PC_GRAY); }

   // ---- spread
   double sp = ask - bid;
   PRow(15, "السبريد", DoubleToString(sp, 2) + " USD", (InpMaxSpreadPts > 0 && spPts > InpMaxSpreadPts * 0.5) ? PC_AMBER : PC_GREEN);
   PRow(16, "النموذج / اللوت", StringFormat("B / %.2f", InpLots), PC_BLUE);

   PSet(1, "T", "بوت البيتكوين الذكي", PC_AMBER);
   PSet(2, "S", _Symbol + " " + StringSubstr(EnumToString(_Period), 7) + "  |  Sohaib AI Scalper BTC", PC_GRAY);
   PSet(0, "V", "v2.00", PC_BLUE);
   if(g_pDirty) ChartRedraw(0);
  }

void PanelTick() { PanelUpdate(false); }

void SetBtcVariant() { }
void SetBtcVariant2() { }
void SetBtcParams()
  {
   gB_Model = 1; gB_S1S = InpS1Start; gB_S1E = InpS1End; gB_Mode = (int)InpAIMode; gB_Trend = InpTrendFilter ? 1 : 0;
   gB_Sat = InpSat; gB_Sun = InpSun; gB_Lock = InpDayLock; gB_TrendATR = InpTrendATR; gB_MaxP = InpMaxNoTrade;
  }

int OnInit()
  {
   SetBtcParams();
   SetBtcVariant();
   if(!InitONNX()) return INIT_FAILED;
   if(!SelfTest()) { Log("AI model self-test failed - EA stopped."); return INIT_FAILED; }
   SetNewsParams();
   SetBtcVariant2();
   NewsInit();
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpSlippagePts);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   RestoreLastEntryTime();
   PanelInit();
   if(_Period != PERIOD_M5) Log("Note: designed for M5 charts; decisions still use M5/H1 data.");
   Log(StringFormat("started: lots %.2f, model %d, AI mode %d, AI threshold %.2f, max positions %d, SL %.2f TP %.2f ATR, trail %.3f/%.4f ATR, session %d-%d, trend %d/%.1f, lock %d",
       InpLots, gB_Model, gB_Mode, gB_MaxP, InpMaxPositions, InpSL_USD, InpTP_USD, InpTrailStart, InpTrailDist, gB_S1S, gB_S1E, gB_Trend, gB_TrendATR, (int)gB_Lock));
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(g_onnx != INVALID_HANDLE) OnnxRelease(g_onnx);
   if(g_logH != INVALID_HANDLE) FileClose(g_logH);
   PanelDelete();
   Comment("");
  }

void OnTimer() { NewsTimer(); PanelUpdate(false); }

void OnTick()
  {
   if(gN_Action != NEWS_SKIP_NEW && NewsCloseTime(TimeCurrent())) CloseForNews();
   Trail();
   PanelTick();
   datetime s = iTime(_Symbol, PERIOD_M5, 0);
   if(s != 0 && s != g_lastSlot)
     {
      g_lastSlot = s;
      Decide(s);
      if(!MQLInfoInteger(MQL_TESTER) && !InpShowPanel) Comment("Sohaib AI Scalper BTC 2.00\n", g_status,
         gN_On ? "\nnext news: " + NewsNextText(TimeTradeServer()) + StringFormat(" | %d events, refreshed %s", gN_N, TimeToString(gN_LastRefresh, TIME_MINUTES)) : "\nnews filter off");
     }
  }
//+------------------------------------------------------------------+
