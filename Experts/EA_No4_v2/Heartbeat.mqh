//+------------------------------------------------------------------+
//|                                                   Heartbeat.mqh  |
//|        EA No.4 v2 — 心跳日志与账户信息模块                        |
//|        职责：周期性输出运行状态、账户环境信息、参数变更记录          |
//|        依赖：Defines.mqh, Globals.mqh, SlotManager.mqh, PLogger   |
//+------------------------------------------------------------------+
#property strict

//+------------------------------------------------------------------+
//| 输出账户与运行环境信息                                             |
//| 在 EA 启动时调用一次，记录完整的账户和终端环境快照                  |
//+------------------------------------------------------------------+
void LogAccountInfo()
  {
   long   login       = (long)AccountInfoInteger(ACCOUNT_LOGIN);
   string accName     = AccountInfoString(ACCOUNT_NAME);
   string accCurrency = AccountInfoString(ACCOUNT_CURRENCY);
   int    leverage    = (int)AccountInfoInteger(ACCOUNT_LEVERAGE);
   double balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
   double freeMargin  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   bool   accTradeOk  = (bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED);
   bool   termEaOk    = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED);

   PL_Info(StringFormat(
      "【账户信息】登录号:%I64d | 名称:%s | 货币:%s | 杠杆:1:%d",
      login, accName, accCurrency, leverage));
   PL_Info(StringFormat(
      "【资金信息】余额:%.2f | 权益:%.2f | 可用保证金:%.2f %s",
      balance, equity, freeMargin, accCurrency));
   PL_Info(StringFormat(
      "【交易环境】品种:%s | 周期:%s | EA允许:%s | 账户允许交易:%s",
      _Symbol, EnumToString(_Period),
      termEaOk  ? "是" : "否",
      accTradeOk ? "是" : "否"));
  }

//+------------------------------------------------------------------+
//| 心跳日志：周期性输出运行状态                                       |
//| 内容包括：当前价格、各槽位持仓状态、总浮盈亏                       |
//| 调用时机：OnTick 中按 InpHeartbeatSec 间隔触发                     |
//+------------------------------------------------------------------+
void LogHeartbeat()
  {
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   string currency = AccountInfoString(ACCOUNT_CURRENCY);

   //--- 构建各槽位状态描述
   string slotDetails = "";
   for(int i = 0; i < SLOT_COUNT; i++)
     {
      ulong  ticket = 0;
      bool   hasPos = HasSlotPosition(i, ticket);
      double net    = hasPos ? GetSlotNetProfit(i) : 0.0;

      string stateStr;
      if(!g_slots[i].enabled)
         stateStr = "关闭";
      else if(hasPos)
         stateStr = StringFormat("持仓中(Ticket:%I64u 盈亏:%.2f)", ticket, net);
      else
         stateStr = StringFormat("等待中(触发价:%.2f)", g_slots[i].entryPrice);

      slotDetails += StringFormat("\n    S%d[%s]: %s", i + 1,
                                  g_slots[i].enabled ? "启用" : "关闭",
                                  stateStr);
     }

   double totalNet = GetAllSlotsNetProfit();
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);

   PL_Info(StringFormat("【心跳】%s | Ask:%.2f | Bid:%.2f | 总浮盈亏:%.2f %s | "
                        "余额:%.2f | 权益:%.2f%s",
                        _Symbol, ask, bid, totalNet, currency,
                        balance, equity, slotDetails));
  }

//+------------------------------------------------------------------+
//| 记录运行时参数变更日志                                             |
//| 逐一对比变更前后的每个参数，仅记录有变化的项                       |
//| 参数:                                                              |
//|   beforeSlots[]  - 变更前的槽位配置数组                            |
//|   beforeGlobalTP - 变更前的全局止盈金额                            |
//|   beforeCooldown - 变更前的冷却时间                                |
//| 调用时机：PanelReadAndApplyParams() 中参数成功应用后               |
//+------------------------------------------------------------------+
void LogParamChange(const SlotConfig &beforeSlots[],
                    const double beforeGlobalTP,
                    const int beforeCooldown)
  {
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   bool anyChange = false;

   PL_Info("╔══════════════ 参数变更记录 ══════════════╗");

   //--- 逐槽位对比
   for(int i = 0; i < SLOT_COUNT; i++)
     {
      string changes = "";
      bool slotChanged = false;

      // 对比启用状态
      if(beforeSlots[i].enabled != g_slots[i].enabled)
        {
         changes += StringFormat(" 启用:%s→%s",
                                 beforeSlots[i].enabled ? "是" : "否",
                                 g_slots[i].enabled     ? "是" : "否");
         slotChanged = true;
        }

      // 对比开仓触发价
      if(MathAbs(beforeSlots[i].entryPrice - g_slots[i].entryPrice) > 0.001)
        {
         changes += StringFormat(" 触发价:%.2f→%.2f",
                                 beforeSlots[i].entryPrice,
                                 g_slots[i].entryPrice);
         slotChanged = true;
        }

      // 对比手数
      if(MathAbs(beforeSlots[i].lots - g_slots[i].lots) > 0.001)
        {
         changes += StringFormat(" 手数:%.2f→%.2f",
                                 beforeSlots[i].lots,
                                 g_slots[i].lots);
         slotChanged = true;
        }

      // 对比止盈金额
      if(MathAbs(beforeSlots[i].tpMoney - g_slots[i].tpMoney) > 0.001)
        {
         changes += StringFormat(" 止盈:%.2f→%.2f",
                                 beforeSlots[i].tpMoney,
                                 g_slots[i].tpMoney);
         slotChanged = true;
        }

      if(slotChanged)
        {
         PL_Info(StringFormat("║ 槽位%d 变更:%s", i + 1, changes));
         anyChange = true;
        }
     }

   //--- 对比全局止盈
   if(MathAbs(beforeGlobalTP - g_globalTPMoney) > 0.001)
     {
      PL_Info(StringFormat("║ 全局止盈: %.2f → %.2f %s",
                           beforeGlobalTP, g_globalTPMoney, currency));
      anyChange = true;
     }

   //--- 对比冷却时间
   if(beforeCooldown != g_openCooldownSec)
     {
      PL_Info(StringFormat("║ 冷却时间: %d → %d 秒",
                           beforeCooldown, g_openCooldownSec));
      anyChange = true;
     }

   if(!anyChange)
      PL_Info("║ 无参数变更（所有参数与上次相同）");

   PL_Info("╚════════════════════════════════════════════╝");
  }

//+------------------------------------------------------------------+
