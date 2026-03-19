//+------------------------------------------------------------------+
//|                              XAUUSD_Strategy_No2_TrendMomentum.mq5 |
//|                     XAUUSD 趋势动量 No.2（固定 0.1 手，止盈 120u/止损 50u） |
//+------------------------------------------------------------------+
#property copyright "Seraph"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include "..\Common\Logger\PLogger.mqh"

//--- 输入参数
input group "=== 趋势 ==="
input int      InpFastMA   = 8;    // 快速 EMA 周期
input int      InpSlowMA   = 21;   // 慢速 EMA 周期

input group "=== 动量过滤 ==="
input int      InpRSILength = 14;  // RSI 周期
input int      InpRSILong   = 65;  // 做多时 RSI 需低于
input int      InpRSIShort  = 35;  // 做空时 RSI 需高于

input group "=== 风控 ==="
input double   InpLots     = 0.1;  // 固定手数
input double   InpTPMoney  = 120;  // 止盈金额(账户货币)
input double   InpSLMoney  = 50;   // 止损金额(账户货币)

input group "=== 其他 ==="
input int      InpMagic    = 202504; // EA 魔术号

input group "=== 图表显示 ==="
input bool     InpShowIndicators = true;  // 在图表上显示快线、慢线、RSI
input bool     InpShowCrossovers = true;  // 在图表上标记快慢线交叉点
input color    InpFastMAColor    = clrDodgerBlue;  // 快线颜色
input color    InpSlowMAColor   = clrCrimson;     // 慢线颜色
input int      InpMAWidth       = 2;   // 均线宽度
input int      InpMaxCrossMarks  = 100; // 最多保留的交叉标记数量

#define PREFIX_FAST   "XAU2_Fast_"
#define PREFIX_SLOW   "XAU2_Slow_"
#define PREFIX_CROSS  "XAU2_Cross_"

//--- 全局
CTrade         g_trade;
CPositionInfo  g_posInfo;
int            g_handleFastMA;
int            g_handleSlowMA;
int            g_handleRSI;

//+------------------------------------------------------------------+
//| 账户与环境信息日志                                               |
//+------------------------------------------------------------------+
void LogAccountInfo()
{
   long   login       = (long)AccountInfoInteger(ACCOUNT_LOGIN);
   string accName     = AccountInfoString(ACCOUNT_NAME);
   string accCurrency = AccountInfoString(ACCOUNT_CURRENCY);
   int    leverage    = (int)AccountInfoInteger(ACCOUNT_LEVERAGE);
   double balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
   bool   accTradeOk  = (bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED);
   bool   termEaOk    = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED);

   string msg = StringFormat(
      "EA 启动 | 账户:%I64d 名称:%s 货币:%s 杠杆:%d | 余额:%.2f 权益:%.2f | 符号:%s 周期:%s | 终端允许EA:%s 账户允许交易:%s",
      login,
      accName,
      accCurrency,
      leverage,
      balance,
      equity,
      _Symbol,
      EnumToString(_Period),
      termEaOk ? "是" : "否",
      accTradeOk ? "是" : "否"
   );
   PL_Info(msg);
}

//+------------------------------------------------------------------+
int OnInit()
{
   PL_Init("EA_No2", true);

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(10);
   g_trade.SetTypeFilling(ORDER_FILLING_IOC);

   g_handleFastMA = iMA(_Symbol, PERIOD_CURRENT, InpFastMA, 0, MODE_EMA, PRICE_CLOSE);
   g_handleSlowMA = iMA(_Symbol, PERIOD_CURRENT, InpSlowMA, 0, MODE_EMA, PRICE_CLOSE);
   g_handleRSI    = iRSI(_Symbol, PERIOD_CURRENT, InpRSILength, PRICE_CLOSE);

   if(g_handleFastMA == INVALID_HANDLE || g_handleSlowMA == INVALID_HANDLE || g_handleRSI == INVALID_HANDLE)
   {
      PL_Error("指标句柄创建失败");
      return INIT_FAILED;
   }

   LogAccountInfo();

   if(InpShowIndicators)
      ChartIndicatorAdd(0, 1, g_handleRSI);

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      PL_Warn("【No.2 趋势动量】请启用 Algo 交易后再运行。");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   ObjectsDeleteAll(0, PREFIX_FAST);
   ObjectsDeleteAll(0, PREFIX_SLOW);
   ObjectsDeleteAll(0, PREFIX_CROSS);
   if(g_handleFastMA != INVALID_HANDLE) IndicatorRelease(g_handleFastMA);
   if(g_handleSlowMA != INVALID_HANDLE) IndicatorRelease(g_handleSlowMA);
   if(g_handleRSI    != INVALID_HANDLE) IndicatorRelease(g_handleRSI);
}

//+------------------------------------------------------------------+
//| 在主图绘制快线、慢线（线段方式）                                    |
//+------------------------------------------------------------------+
void DrawMALines()
{
   int drawBars = 150;
   double fast[], slow[];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   if(CopyBuffer(g_handleFastMA, 0, 0, drawBars + 1, fast) < drawBars + 1) return;
   if(CopyBuffer(g_handleSlowMA, 0, 0, drawBars + 1, slow) < drawBars + 1) return;

   for(int i = 0; i < drawBars; i++)
   {
      datetime t0 = iTime(_Symbol, PERIOD_CURRENT, i);
      datetime t1 = iTime(_Symbol, PERIOD_CURRENT, i + 1);
      if(t0 == 0 || t1 == 0) continue;

      string nameFast = PREFIX_FAST + IntegerToString(i);
      string nameSlow = PREFIX_SLOW + IntegerToString(i);

      if(ObjectFind(0, nameFast) < 0)
         ObjectCreate(0, nameFast, OBJ_TREND, 0, t0, fast[i], t1, fast[i+1]);
      else
      {
         ObjectSetInteger(0, nameFast, OBJPROP_TIME, 0, t0);
         ObjectSetDouble(0, nameFast, OBJPROP_PRICE, 0, fast[i]);
         ObjectSetInteger(0, nameFast, OBJPROP_TIME, 1, t1);
         ObjectSetDouble(0, nameFast, OBJPROP_PRICE, 1, fast[i+1]);
      }
      ObjectSetInteger(0, nameFast, OBJPROP_COLOR, InpFastMAColor);
      ObjectSetInteger(0, nameFast, OBJPROP_WIDTH, InpMAWidth);
      ObjectSetInteger(0, nameFast, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, nameFast, OBJPROP_SELECTABLE, false);

      if(ObjectFind(0, nameSlow) < 0)
         ObjectCreate(0, nameSlow, OBJ_TREND, 0, t0, slow[i], t1, slow[i+1]);
      else
      {
         ObjectSetInteger(0, nameSlow, OBJPROP_TIME, 0, t0);
         ObjectSetDouble(0, nameSlow, OBJPROP_PRICE, 0, slow[i]);
         ObjectSetInteger(0, nameSlow, OBJPROP_TIME, 1, t1);
         ObjectSetDouble(0, nameSlow, OBJPROP_PRICE, 1, slow[i+1]);
      }
      ObjectSetInteger(0, nameSlow, OBJPROP_COLOR, InpSlowMAColor);
      ObjectSetInteger(0, nameSlow, OBJPROP_WIDTH, InpMAWidth);
      ObjectSetInteger(0, nameSlow, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, nameSlow, OBJPROP_SELECTABLE, false);
   }
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| 在交叉点画箭头标记                                                  |
//+------------------------------------------------------------------+
void DrawCrossoverMark(bool isUpCross)
{
   double fast[], slow[];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   if(CopyBuffer(g_handleFastMA, 0, 1, 2, fast) < 2) return;
   if(CopyBuffer(g_handleSlowMA, 0, 1, 2, slow) < 2) return;

   datetime barTime = iTime(_Symbol, PERIOD_CURRENT, 1);
   double price = (fast[1] + slow[1]) * 0.5;
   string name = PREFIX_CROSS + TimeToString(barTime, TIME_DATE|TIME_MINUTES);

   if(ObjectFind(0, name) >= 0) return;

   if(ObjectCreate(0, name, OBJ_ARROW, 0, barTime, price))
   {
      ObjectSetInteger(0, name, OBJPROP_ARROWCODE, isUpCross ? 233 : 234);
      ObjectSetInteger(0, name, OBJPROP_COLOR, isUpCross ? clrLime : clrOrangeRed);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, isUpCross ? ANCHOR_TOP : ANCHOR_BOTTOM);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   }
   CleanupOldCrossMarks();
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
void CleanupOldCrossMarks()
{
   int total = ObjectsTotal(0, 0, OBJ_ARROW);
   if(total <= InpMaxCrossMarks) return;

   int count = 0;
   for(int i = 0; i < total; i++)
   {
      if(StringFind(ObjectName(0, i, 0, OBJ_ARROW), PREFIX_CROSS) == 0)
         count++;
   }
   if(count <= InpMaxCrossMarks) return;

   int toDelete = count - InpMaxCrossMarks;
   while(toDelete > 0)
   {
      string oldestName = "";
      datetime oldestTime = D'2099.01.01';
      for(int i = 0; i < ObjectsTotal(0, 0, OBJ_ARROW); i++)
      {
         string objName = ObjectName(0, i, 0, OBJ_ARROW);
         if(StringFind(objName, PREFIX_CROSS) != 0) continue;
         datetime t = (datetime)ObjectGetInteger(0, objName, OBJPROP_TIME);
         if(t < oldestTime) { oldestTime = t; oldestName = objName; }
      }
      if(oldestName == "") break;
      ObjectDelete(0, oldestName);
      toDelete--;
   }
}

//+------------------------------------------------------------------+
bool IsFastCrossOverSlow()
{
   double fast[], slow[];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   if(CopyBuffer(g_handleFastMA, 0, 1, 3, fast) < 3) return false;
   if(CopyBuffer(g_handleSlowMA, 0, 1, 3, slow) < 3) return false;
   return (fast[1] > slow[1]) && (fast[2] <= slow[2]);
}

//+------------------------------------------------------------------+
bool IsFastCrossUnderSlow()
{
   double fast[], slow[];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   if(CopyBuffer(g_handleFastMA, 0, 1, 3, fast) < 3) return false;
   if(CopyBuffer(g_handleSlowMA, 0, 1, 3, slow) < 3) return false;
   return (fast[1] < slow[1]) && (fast[2] >= slow[2]);
}

//+------------------------------------------------------------------+
double GetRSI()
{
   double rsi[];
   ArraySetAsSeries(rsi, true);
   if(CopyBuffer(g_handleRSI, 0, 1, 1, rsi) < 1) return 50.0;
   return rsi[0];
}

//+------------------------------------------------------------------+
//| 根据止盈/止损金额(账户货币)计算价格距离，用于 0.1 手                     |
//+------------------------------------------------------------------+
double MoneyToPriceDistance(double money)
{
   double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickVal <= 0 || tickSize <= 0) return 0;
   double valuePerTick = tickVal * InpLots;
   if(valuePerTick <= 0) return 0;
   double ticks = money / valuePerTick;
   return ticks * tickSize;
}

//+------------------------------------------------------------------+
bool HasMyPosition(bool isLong)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_posInfo.SelectByIndex(i)) continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic) continue;
      if(isLong && g_posInfo.PositionType() == POSITION_TYPE_BUY) return true;
      if(!isLong && g_posInfo.PositionType() == POSITION_TYPE_SELL) return true;
   }
   return false;
}

//+------------------------------------------------------------------+
void OpenLong()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double distTP = MoneyToPriceDistance(InpTPMoney);
   double distSL = MoneyToPriceDistance(InpSLMoney);
   if(distTP <= 0 || distSL <= 0) return;

   double sl = ask - distSL;
   double tp = ask + distTP;
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   sl = NormalizeDouble(sl, digits);
   tp = NormalizeDouble(tp, digits);

   double lots = NormalizeDouble(InpLots, 2);
   if(lots <= 0) return;

   if(g_trade.Buy(lots, _Symbol, ask, sl, tp, "XAUUSD No.2 Long"))
      PL_Info(StringFormat("No.2 开多成功 | 手数:%.2f 价格:%.2f SL:%.2f TP:%.2f", lots, ask, sl, tp));
   else if(g_trade.ResultRetcode() == 10027)
      PL_Warn("No.2 多单失败: 请启用 Algo 交易");
   else
      PL_Error(StringFormat("No.2 多单失败 | retcode:%d", g_trade.ResultRetcode()));
}

//+------------------------------------------------------------------+
void OpenShort()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return;

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double distTP = MoneyToPriceDistance(InpTPMoney);
   double distSL = MoneyToPriceDistance(InpSLMoney);
   if(distTP <= 0 || distSL <= 0) return;

   double sl = bid + distSL;
   double tp = bid - distTP;
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   sl = NormalizeDouble(sl, digits);
   tp = NormalizeDouble(tp, digits);

   double lots = NormalizeDouble(InpLots, 2);
   if(lots <= 0) return;

   if(g_trade.Sell(lots, _Symbol, bid, sl, tp, "XAUUSD No.2 Short"))
      PL_Info(StringFormat("No.2 开空成功 | 手数:%.2f 价格:%.2f SL:%.2f TP:%.2f", lots, bid, sl, tp));
   else if(g_trade.ResultRetcode() == 10027)
      PL_Warn("No.2 空单失败: 请启用 Algo 交易");
   else
      PL_Error(StringFormat("No.2 空单失败 | retcode:%d", g_trade.ResultRetcode()));
}

//+------------------------------------------------------------------+
void OnTick()
{
   static datetime g_lastBar = 0;
   datetime curBar = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(g_lastBar == curBar) return;
   g_lastBar = curBar;

   int minBars = InpSlowMA + InpRSILength + 5;
   if(Bars(_Symbol, PERIOD_CURRENT) < minBars) return;

   if(InpShowIndicators)
      DrawMALines();

   bool crossUp   = IsFastCrossOverSlow();
   bool crossDown = IsFastCrossUnderSlow();
   if(InpShowCrossovers)
   {
      if(crossUp)   DrawCrossoverMark(true);
      if(crossDown) DrawCrossoverMark(false);
   }

   double rsi = GetRSI();

   if(crossUp && rsi < InpRSILong && !HasMyPosition(true))
      OpenLong();

   if(crossDown && rsi > InpRSIShort && !HasMyPosition(false))
      OpenShort();
}

//+------------------------------------------------------------------+
//| 交易事务回调：记录本 EA 的平仓成交                                |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction& trans,
                        const MqlTradeRequest&      request,
                        const MqlTradeResult&       result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   if(trans.symbol != _Symbol)
      return;

   if(!HistoryDealSelect(trans.deal))
      return;

   ulong magic = (ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(magic != (ulong)InpMagic)
      return;

   int entry = (int)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT)
      return;

   long   ticket     = (long)HistoryDealGetInteger(trans.deal, DEAL_TICKET);
   int    deal_type  = (int)HistoryDealGetInteger(trans.deal, DEAL_TYPE);
   double volume     = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   double price      = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double profit     = HistoryDealGetDouble(trans.deal, DEAL_PROFIT);
   double commission = HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   double swap       = HistoryDealGetDouble(trans.deal, DEAL_SWAP);
   double net        = profit + commission + swap;

   string dir = "UNKNOWN";
   if(deal_type == DEAL_TYPE_BUY)
      dir = "BUY";
   else if(deal_type == DEAL_TYPE_SELL)
      dir = "SELL";

   string msg = StringFormat(
      "平仓成交 | 订单号:%I64d 符号:%s 方向:%s 手数:%.2f 价格:%.2f 盈亏:%.2f 佣金:%.2f 掉期:%.2f 净值变动:%.2f",
      ticket,
      _Symbol,
      dir,
      volume,
      price,
      profit,
      commission,
      swap,
      net
   );
   PL_Info(msg);
}

//+------------------------------------------------------------------+
