//+------------------------------------------------------------------+
//|                                    EA_ManualEntryLong_TP_USD.mq5  |
//|           启动时弹窗设置开仓价/手数/止盈金额，按 USD 止盈，仅做多   |
//|                                    Copyright Seraph               |
//+------------------------------------------------------------------+
#property copyright "Seraph"
#property link      ""
#property version   "1.10"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include "..\Common\Logger\PLogger.mqh"

//--- 输入参数（仅保留魔术号；开仓价、手数、止盈在启动弹窗中设置）
input group "=== 其他 ==="
input int      InpMagic         = 202506;   // EA 魔术号（用于区分本 EA 的持仓）

//--- 弹窗对象名前缀（便于统一删除）
#define PREFIX_DLG   "EA3_Dlg_"

//--- 用户通过弹窗设置的参数（点击「确定」后写入，未确定前 EA 不交易）
double   g_entryPrice     = 0.0;    // 开仓触发价
double   g_lotSize        = 0.0;    // 开仓手数
double   g_takeProfitUSD  = 0.0;    // 止盈金额（账户货币）
bool     g_paramsSet      = false;  // 是否已通过弹窗确认参数（未确认则 OnTick 不执行交易逻辑）

//--- 全局对象
CTrade         g_trade;
CPositionInfo  g_posInfo;

// 防重复开仓：下单后短时间内不再触发开仓（等待持仓出现在列表中）
#define OPEN_COOLDOWN_SEC 5
// 心跳日志间隔（秒），每分钟输出一次便于确认 EA 在运行
#define HEARTBEAT_SEC 60 * 10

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
//| 创建启动参数设置弹窗（开仓触发价、手数、止盈金额）                  |
//+------------------------------------------------------------------+
void CreateSetupDialog()
{
   // 弹窗尺寸：加大标签宽度与编辑框，避免文字和数字被裁切
   int x0   = 24;
   int y0   = 36;
   int rowH = 36;
   int wLabel = 200;   // 足够显示「止盈金额(USD):」
   int wEdit  = 140;   // 编辑框加宽，数字完整显示
   int hEdit = 30;     // 编辑框略增高，避免上下裁切
   int pad   = 20;     // 内边距
   int totalW = wLabel + wEdit + pad * 2;
   int totalH = rowH * 3 + 70;

   // 背景
   ObjectCreate(0, PREFIX_DLG "Back", OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_XDISTANCE, x0 - pad);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_YDISTANCE, y0 - pad);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_XSIZE, totalW);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_YSIZE, totalH);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_BGCOLOR, clrWhite);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_SELECTABLE, false);

   // 标签 + 编辑框
   ObjectCreate(0, PREFIX_DLG "Lbl1", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "Lbl1", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "Lbl1", OBJPROP_YDISTANCE, y0);
   ObjectSetString(0, PREFIX_DLG "Lbl1", OBJPROP_TEXT, "开仓触发价:");
   ObjectSetInteger(0, PREFIX_DLG "Lbl1", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "EditEntry", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "EditEntry", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "EditEntry", OBJPROP_YDISTANCE, y0);
   ObjectSetInteger(0, PREFIX_DLG "EditEntry", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "EditEntry", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "EditEntry", OBJPROP_TEXT, "2650");

   ObjectCreate(0, PREFIX_DLG "Lbl2", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "Lbl2", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "Lbl2", OBJPROP_YDISTANCE, y0 + rowH);
   ObjectSetString(0, PREFIX_DLG "Lbl2", OBJPROP_TEXT, "开仓手数:");
   ObjectSetInteger(0, PREFIX_DLG "Lbl2", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "EditLots", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "EditLots", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "EditLots", OBJPROP_YDISTANCE, y0 + rowH);
   ObjectSetInteger(0, PREFIX_DLG "EditLots", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "EditLots", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "EditLots", OBJPROP_TEXT, "0.1");

   ObjectCreate(0, PREFIX_DLG "Lbl3", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "Lbl3", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "Lbl3", OBJPROP_YDISTANCE, y0 + rowH * 2);
   ObjectSetString(0, PREFIX_DLG "Lbl3", OBJPROP_TEXT, "止盈金额(USD):");
   ObjectSetInteger(0, PREFIX_DLG "Lbl3", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "EditTP", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "EditTP", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "EditTP", OBJPROP_YDISTANCE, y0 + rowH * 2);
   ObjectSetInteger(0, PREFIX_DLG "EditTP", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "EditTP", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "EditTP", OBJPROP_TEXT, "100");

   // 确定按钮（右对齐，与编辑框右缘对齐）
   ObjectCreate(0, PREFIX_DLG "BtnOK", OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_XDISTANCE, x0 + wLabel + wEdit - 70);
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_YDISTANCE, y0 + rowH * 3 + 16);
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_XSIZE, 70);
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_YSIZE, 28);
   ObjectSetString(0, PREFIX_DLG "BtnOK", OBJPROP_TEXT, "确定");
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_SELECTABLE, false);

   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| 删除弹窗所有对象                                                  |
//+------------------------------------------------------------------+
void RemoveSetupDialog()
{
   ObjectsDeleteAll(0, PREFIX_DLG);
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| 处理弹窗「确定」：读取并校验参数，通过则保存并关闭弹窗              |
//+------------------------------------------------------------------+
bool TryAcceptDialogParams()
{
   string sEntry = ObjectGetString(0, PREFIX_DLG "EditEntry", OBJPROP_TEXT);
   string sLots = ObjectGetString(0, PREFIX_DLG "EditLots", OBJPROP_TEXT);
   string sTP   = ObjectGetString(0, PREFIX_DLG "EditTP", OBJPROP_TEXT);

   double entry = StringToDouble(sEntry);
   double lots  = StringToDouble(sLots);
   double tp    = StringToDouble(sTP);

   if(entry <= 0.0) { PL_Warn("【设置无效】开仓触发价必须大于 0，请填写有效数字"); return false; }
   if(lots <= 0.0)  { PL_Warn("【设置无效】开仓手数必须大于 0，请填写有效数字"); return false; }
   if(tp <= 0.0)    { PL_Warn("【设置无效】止盈金额必须大于 0，请填写有效数字"); return false; }

   g_entryPrice    = entry;
   g_lotSize       = lots;
   g_takeProfitUSD = tp;
   g_paramsSet     = true;
   RemoveSetupDialog();
   PL_Info(StringFormat("EA 参数已确认 | 开仓触发价:%.2f 手数:%.2f 止盈:%.2f %s",
                        g_entryPrice,
                        g_lotSize,
                        g_takeProfitUSD,
                        AccountInfoString(ACCOUNT_CURRENCY)));
   return true;
}

//+------------------------------------------------------------------+
//| Expert initialization function                                    |
//+------------------------------------------------------------------+
int OnInit()
{
   PL_Init("EA_No3", true);

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(10);
   g_trade.SetTypeFilling(ORDER_FILLING_IOC);

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      PL_Warn("【提示】请启用 Algo 交易：图表上方「Algo 交易」或 工具->选项->Expert Advisors->允许 Algo 交易，否则 EA 无法下单。");

   LogAccountInfo();

   // 启动时弹出参数设置框；用户点击「确定」前不交易
   CreateSetupDialog();
   PL_Info("请在图表左上角弹窗中填写「开仓触发价」「开仓手数」「止盈金额」后点击「确定」，EA 将开始运行。");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   RemoveSetupDialog();
}

//+------------------------------------------------------------------+
//| 图表事件：处理弹窗中「确定」按钮点击                               |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long& lparam, const double& dparam, const string& sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(sparam != PREFIX_DLG "BtnOK") return;

   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_STATE, false);
   ChartRedraw(0);

   TryAcceptDialogParams();
}

//+------------------------------------------------------------------+
//| 将手数规范到品种允许的最小/最大/步长                              |
//+------------------------------------------------------------------+
double NormalizeLots(double lots)
{
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(lotStep <= 0) lotStep = 0.01;

   lots = MathFloor(lots / lotStep) * lotStep;
   if(lots < minLot) lots = minLot;
   if(lots > maxLot) lots = maxLot;
   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| 判断是否已有本 EA 开的多单（仅做多，只检查 BUY）                   |
//+------------------------------------------------------------------+
bool HasMyLongPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_posInfo.SelectByIndex(i)) continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic) continue;
      if(g_posInfo.PositionType() == POSITION_TYPE_BUY) return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| 统计本 EA 当前多单的总盈亏（账户货币：Profit + Swap + Commission）|
//+------------------------------------------------------------------+
double GetMyLongProfitUSD()
{
   double total = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_posInfo.SelectByIndex(i)) continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic) continue;
      if(g_posInfo.PositionType() != POSITION_TYPE_BUY) continue;

      total += g_posInfo.Profit() + g_posInfo.Swap() + g_posInfo.Commission();
   }
   return total;
}

//+------------------------------------------------------------------+
//| 平掉本 EA 所有多单                                                |
//+------------------------------------------------------------------+
void CloseAllMyLongPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_posInfo.SelectByIndex(i)) continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic) continue;
      if(g_posInfo.PositionType() != POSITION_TYPE_BUY) continue;

      ulong ticket = g_posInfo.Ticket();
      if(g_trade.PositionClose(ticket))
         PL_Info(StringFormat("已止盈平多单 | 订单号:%I64u 符号:%s 手数:%.2f 当前盈亏:%.2f",
                              ticket,
                              g_posInfo.Symbol(),
                              g_posInfo.Volume(),
                              g_posInfo.Profit() + g_posInfo.Swap() + g_posInfo.Commission()));
      else
         PL_Error(StringFormat("平仓失败 | 订单号:%I64u retcode:%d 描述:%s",
                               ticket,
                               g_trade.ResultRetcode(),
                               g_trade.ResultRetcodeDescription()));
   }
}

//+------------------------------------------------------------------+
//| 尝试开多单：市价买入，不设 SL/TP（止盈由 EA 按金额判断后平仓）     |
//+------------------------------------------------------------------+
void OpenLong()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      static bool s_warned = false;
      if(!s_warned)
        {
         PL_Warn("【无法开多】请先启用 Algo 交易");
         s_warned = true;
        }
      return;
   }

   double ask  = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double lots = NormalizeLots(g_lotSize);
   if(lots <= 0) return;

   if(g_trade.Buy(lots, _Symbol, ask, 0.0, 0.0, "EA_ManualEntryLong_TP"))
      PL_Info(StringFormat("多单已开 | 手数:%.2f 价格:%.2f 止盈目标:%.2f %s",
                           lots,
                           ask,
                           g_takeProfitUSD,
                           AccountInfoString(ACCOUNT_CURRENCY)));
   else
      PL_Error(StringFormat("开多失败 | retcode:%d 描述:%s",
                            g_trade.ResultRetcode(),
                            g_trade.ResultRetcodeDescription()));
}

//+------------------------------------------------------------------+
//| Expert tick function                                              |
//| 逻辑：未设置参数不交易；有持仓则只管理止盈、不再开仓；无持仓且价格 |
//| 低于触发价则开多；止盈平仓后 EA 继续运行，可再次在满足条件时开仓。 |
//+------------------------------------------------------------------+
void OnTick()
{
   // 用户未在弹窗点击「确定」前，不执行任何交易逻辑
   if(!g_paramsSet) return;

   // 心跳：每10分钟输出一次当前价格，便于确认 EA 在运行
   {
      static datetime s_lastHeartbeat = 0;
      if(TimeCurrent() - s_lastHeartbeat >= HEARTBEAT_SEC)
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         s_lastHeartbeat = TimeCurrent();
         if(HasMyLongPosition())
         {
            double profit = GetMyLongProfitUSD();
            PL_Info(StringFormat("【心跳】EA 运行中 | %s 买价:%.2f 卖价:%.2f | 当前持多单, 浮盈:%.2f %s",
                                 _Symbol,
                                 ask,
                                 bid,
                                 profit,
                                 AccountInfoString(ACCOUNT_CURRENCY)));
         }
         else
            {
            PL_Info(StringFormat("【心跳】EA 运行中 | %s 买价:%.2f 卖价:%.2f | 无持仓, 开仓触发价:%.2f",
                                 _Symbol,
                                 ask,
                                 bid,
                                 g_entryPrice));
            }
      }
   }

   // 当前已有本 EA 的多单：只做止盈判断，达到金额则平仓；有持仓期间不再开新仓
   if(HasMyLongPosition())
   {
      double profit = GetMyLongProfitUSD();
      if(profit >= g_takeProfitUSD)
         CloseAllMyLongPositions();
      return;
   }

   // 无多单时：若当前买价（Ask）低于等于用户设置的开仓触发价，则开多
   // 开仓后短时间不再重复开（避免订单未成交时连续下单）
   static datetime s_lastOpenTime = 0;
   if(TimeCurrent() - s_lastOpenTime < OPEN_COOLDOWN_SEC)
      return;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(ask <= g_entryPrice)
   {
      OpenLong();
      s_lastOpenTime = TimeCurrent();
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
