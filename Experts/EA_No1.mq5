//+------------------------------------------------------------------+
//|                                              XAUUSD_Strategy_No1.mq5 |
//|                                    Ported from TradingView Pine   |
//|                                    Strategy: XAUUSD Strategy No.1 |
//+------------------------------------------------------------------+
#property copyright "Seraph"
#property link      ""
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include "..\Common\Logger\PLogger.mqh"

//--- 输入参数
input group "=== 均线参数 ==="
input int      InpFastMA         = 5;       // 快速 EMA 周期
input int      InpSlowMA         = 13;      // 慢速 EMA 周期

input group "=== RSI 参数 ==="
input int      InpRSILength      = 14;      // RSI 周期
input int      InpRSIOverbought  = 70;      // RSI 超买线（做多时需低于此值）
input int      InpRSIOversold    = 30;      // RSI 超卖线（做空时需高于此值）

input group "=== 止损止盈 ==="
input double   InpStopLossPct    = 1.0;     // 止损百分比
input double   InpTakeProfitPct  = 2.0;     // 止盈百分比

input group "=== 仓位与过滤 ==="
input double   InpEquityPercent  = 20.0;    // 仓位占权益百分比（与Pine default_qty_value=10 一致）
input bool     InpAllowShort     = true;   // 是否允许做空（true-允许； false-不允许）
input int      InpMagic          = 202503;  // EA 魔术号

input group "=== 图表显示 ==="
input bool     InpShowIndicators = true;    // 在图表上显示快线、慢线、RSI
input bool     InpShowCrossovers = true;    // 在图表上标记快慢线交叉点
input color    InpFastMAColor    = clrDodgerBlue;   // 快线颜色
input color    InpSlowMAColor    = clrCrimson;      // 慢线颜色
input int      InpMAWidth        = 2;       // 均线宽度
input int      InpMaxCrossMarks  = 100;     // 最多保留的交叉标记数量

//--- 图形对象名前缀
#define PREFIX_FAST   "XAU1_Fast_"
#define PREFIX_SLOW   "XAU1_Slow_"
#define PREFIX_CROSS  "XAU1_Cross_"

//--- 全局对象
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
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   PL_Init("EA_No1", true);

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
   {
      ChartIndicatorAdd(0, 1, g_handleRSI);
   }

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      PL_Warn("【XAUUSD Strategy No.1】自动交易当前被禁用。请点击图表上方「Algo 交易」按钮，或勾选 工具->选项->Expert Advisors->允许 Algo 交易，否则 EA 无法下单。");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                  |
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
//| 在主图绘制快线、慢线（线段方式，可自定义颜色）                      |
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
//| 在交叉点画箭头标记（上穿=多头箭头，下穿=空头箭头）                   |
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
//| 删除过量的交叉标记，只保留最近 InpMaxCrossMarks 个                  |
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
//| 检测快线上穿慢线 (Crossover)                                       |
//+------------------------------------------------------------------+
bool IsFastCrossOverSlow()
{
   double fast[], slow[];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   if(CopyBuffer(g_handleFastMA, 0, 1, 3, fast) < 3) return false;
   if(CopyBuffer(g_handleSlowMA, 0, 1, 3, slow) < 3) return false;
   // 上一根K线: 快 > 慢 且 再前一根: 快 <= 慢
   return (fast[1] > slow[1]) && (fast[2] <= slow[2]);
}

//+------------------------------------------------------------------+
//| 检测快线下穿慢线 (Crossunder)                                      |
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
//| 获取当前 RSI 值（基于已收盘的K线）                                  |
//+------------------------------------------------------------------+
double GetRSI()
{
   double rsi[];
   ArraySetAsSeries(rsi, true);
   if(CopyBuffer(g_handleRSI, 0, 1, 1, rsi) < 1) return 50.0;
   return rsi[0];
}

//+------------------------------------------------------------------+
//| 根据权益百分比计算手数（与 Pine percent_of_equity 一致）            |
//| 仓位价值 = 权益 × EquityPercent%，即 volume * contract_size * price |
//+------------------------------------------------------------------+
double CalcLotsByEquityPercent(double entryPrice, double slPrice, double tpPrice)
{
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double posValue = equity * (InpEquityPercent / 100.0);
   double contractSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
   double minLot   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(contractSize <= 0 || entryPrice <= 0) return minLot;

   double lots = posValue / (contractSize * entryPrice);
   lots = MathFloor(lots / lotStep) * lotStep;
   if(lots < minLot) lots = minLot;
   if(lots > maxLot) lots = maxLot;
   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| 是否已有本 EA 开的仓位                                             |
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
//| 开多单并设置百分比止损止盈                                         |
//+------------------------------------------------------------------+
void OpenLong()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      static bool s_warnedLong = false;
      if(!s_warnedLong)
      {
         PL_Warn("【无法开多单】请先启用 Algo 交易：点击图表上方「Algo 交易」或 工具->选项->Expert Advisors->允许 Algo 交易");
         s_warnedLong = true;
      }
      return;
   }

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double sl  = ask * (1.0 - InpStopLossPct   / 100.0);
   double tp  = ask * (1.0 + InpTakeProfitPct / 100.0);

   sl = NormalizeDouble(sl, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
   tp = NormalizeDouble(tp, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));

   double lots = CalcLotsByEquityPercent(ask, sl, tp);
   if(lots <= 0) return;

   if(g_trade.Buy(lots, _Symbol, ask, sl, tp, "XAUUSD Strategy No.1 Long"))
      PL_Info(StringFormat("开多成功 | 手数:%.2f 价格:%.2f SL:%.2f TP:%.2f", lots, ask, sl, tp));
   else
   {
      if(g_trade.ResultRetcode() == 10027)
         PL_Warn("多单失败: 自动交易被禁用。请点击图表上方「Algo 交易」按钮或 工具->选项->Expert Advisors->允许 Algo 交易");
      else
         PL_Error(StringFormat("多单失败 | retcode:%d 描述:%s", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
   }
}

//+------------------------------------------------------------------+
//| 开空单并设置百分比止损止盈                                         |
//+------------------------------------------------------------------+
void OpenShort()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      static bool s_warnedShort = false;
      if(!s_warnedShort)
      {
         PL_Warn("【无法开空单】请先启用 Algo 交易：点击图表上方「Algo 交易」或 工具->选项->Expert Advisors->允许 Algo 交易");
         s_warnedShort = true;
      }
      return;
   }

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sl  = bid * (1.0 + InpStopLossPct   / 100.0);
   double tp  = bid * (1.0 - InpTakeProfitPct / 100.0);

   sl = NormalizeDouble(sl, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
   tp = NormalizeDouble(tp, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));

   double lots = CalcLotsByEquityPercent(bid, sl, tp);
   if(lots <= 0) return;

   if(g_trade.Sell(lots, _Symbol, bid, sl, tp, "XAUUSD Strategy No.1 Short"))
      PL_Info(StringFormat("开空成功 | 手数:%.2f 价格:%.2f SL:%.2f TP:%.2f", lots, bid, sl, tp));
   else
   {
      if(g_trade.ResultRetcode() == 10027)
         PL_Warn("空单失败: 自动交易被禁用。请点击图表上方「Algo 交易」按钮或 工具->选项->Expert Advisors->允许 Algo 交易");
      else
         PL_Error(StringFormat("空单失败 | retcode:%d 描述:%s", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
   }
}

//+------------------------------------------------------------------+
//| Expert tick function                                              |
//+------------------------------------------------------------------+
void OnTick() 
{
   // 确保在新K线形成后只判断一次，避免重复开仓
   static datetime g_lastBar = 0;
   datetime curBar = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(g_lastBar == curBar) return;
   g_lastBar = curBar;

   // 指标预热：需要足够K线再交易（慢线周期 + RSI 周期）
   int minBars = InpSlowMA + InpRSILength + 5;
   if(Bars(_Symbol, PERIOD_CURRENT) < minBars) return;

   if(InpShowIndicators)
      DrawMALines();

   bool crossUp   = IsFastCrossOverSlow();
   bool crossDown = InpAllowShort && IsFastCrossUnderSlow();
   if(InpShowCrossovers)
   {
      if(crossUp)   DrawCrossoverMark(true);
      if(crossDown) DrawCrossoverMark(false);
   }

   double rsi = GetRSI();

   // 做多条件: 快线上穿慢线 且 RSI < 70（与 Pine 一致）
   if(crossUp && rsi < InpRSIOverbought)
   {
      if(!HasMyPosition(true))
         OpenLong();
   }

   // 做空条件: 快线下穿慢线 且 RSI > 30
   if(crossDown && rsi > InpRSIOversold)
   {
      if(!HasMyPosition(false))
         OpenShort();
   }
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
