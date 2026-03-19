//+------------------------------------------------------------------+
//|                                               TradeExecutor.mqh  |
//|        EA No.4 v2 — 交易执行模块                                  |
//|        职责：开仓执行、单层止盈平仓、全局止盈平仓、主循环封装      |
//|        依赖：Defines.mqh, Globals.mqh, SlotManager.mqh, PLogger   |
//+------------------------------------------------------------------+
#property strict

//+------------------------------------------------------------------+
//| 执行指定槽位的多单开仓                                             |
//| 流程：检查交易权限 → 规范手数 → 执行买入 → 记录日志               |
//| 参数: slotIndex - 槽位索引（0/1/2）                                |
//|       ask       - 当前买价（作为期望成交价传入）                    |
//| 返回: true=开仓成功, false=开仓失败                                |
//+------------------------------------------------------------------+
bool OpenLongSlot(const int slotIndex, const double ask)
  {
   //--- 检查终端交易权限（Algo Trading 是否开启）
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
     {
      // 限制告警频率：每 60 秒最多输出一次，避免日志刷屏
      static datetime lastWarnTime = 0;
      if(TimeCurrent() - lastWarnTime > 60)
        {
         PL_Warn("【无法开仓】终端未允许 Algo 交易。"
                 "请检查：图表上方「Algo 交易」按钮，或 工具→选项→EA→允许 Algo 交易。");
         lastWarnTime = TimeCurrent();
        }
      return false;
     }

   //--- 规范手数
   double lots = NormalizeLots(g_slots[slotIndex].lots);
   if(lots <= 0.0)
     {
      PL_Error(StringFormat("【开仓失败】槽位:%d 规范后手数为 0（原始:%.4f）。"
                            "请检查品种 %s 的最小手数要求。",
                            slotIndex + 1, g_slots[slotIndex].lots, _Symbol));
      return false;
     }

   string comment  = SlotComment(slotIndex);
   string currency = AccountInfoString(ACCOUNT_CURRENCY);

   PL_Info(StringFormat("【尝试开仓】槽位:%d | 手数:%.2f | Ask:%.2f | 触发价:%.2f | 止盈目标:%.2f %s",
                        slotIndex + 1, lots, ask,
                        g_slots[slotIndex].entryPrice,
                        g_slots[slotIndex].tpMoney, currency));

   //--- 执行买入
   if(g_trade.Buy(lots, _Symbol, ask, 0.0, 0.0, comment))
     {
      // 更新冷却计时器
      g_lastOpenTime = TimeCurrent();

      PL_Info(StringFormat("【开仓成功】槽位:%d | 手数:%.2f | 价格:%.2f | 止盈:%.2f %s | "
                           "retcode:%d | Ticket:%I64u",
                           slotIndex + 1, lots, ask,
                           g_slots[slotIndex].tpMoney, currency,
                           g_trade.ResultRetcode(),
                           g_trade.ResultDeal()));
      return true;
     }

   //--- 开仓失败，记录详细错误信息
   PL_Error(StringFormat("【开仓失败】槽位:%d | retcode:%d | 描述:%s | "
                         "Ask:%.2f 手数:%.2f",
                         slotIndex + 1,
                         g_trade.ResultRetcode(),
                         g_trade.ResultRetcodeDescription(),
                         ask, lots));
   return false;
  }

//+------------------------------------------------------------------+
//| 若指定槽位达到自身止盈目标则执行平仓                               |
//| 计算该槽位持仓的净盈亏（Profit+Swap+Commission），                 |
//| 若 >= 止盈金额则平仓                                              |
//| 参数: slotIndex - 槽位索引（0/1/2）                                |
//| 返回: true=已触发止盈并成功平仓至少一笔, false=未触发或失败        |
//+------------------------------------------------------------------+
bool CloseSlotIfTakeProfit(const int slotIndex)
  {
   //--- 禁用的槽位不检查止盈
   if(!g_slots[slotIndex].enabled)
      return false;

   //--- 止盈金额无效则跳过
   if(g_slots[slotIndex].tpMoney <= 0.0)
      return false;

   //--- 计算当前净盈亏
   double net = GetSlotNetProfit(slotIndex);

   //--- 未达止盈目标则跳过
   if(net < g_slots[slotIndex].tpMoney)
      return false;

   //--- 净盈亏已达标，遍历并平掉该槽位所有持仓
   string comment  = SlotComment(slotIndex);
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   int    closedCount = 0;
   int    failCount   = 0;

   PL_Info(StringFormat("【止盈触发】槽位:%d | 净利润:%.2f >= 目标:%.2f %s | 开始平仓...",
                        slotIndex + 1, net, g_slots[slotIndex].tpMoney, currency));

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(!g_posInfo.SelectByIndex(i))
         continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic)
         continue;
      if(g_posInfo.PositionType() != POSITION_TYPE_BUY)
         continue;
      if(StringCompare(g_posInfo.Comment(), comment) != 0)
         continue;

      ulong  ticket = g_posInfo.Ticket();
      double vol    = g_posInfo.Volume();
      double price  = g_posInfo.PriceCurrent();

      if(g_trade.PositionClose(ticket))
        {
         closedCount++;
         PL_Info(StringFormat("【止盈平仓成功】槽位:%d | Ticket:%I64u | 手数:%.2f | "
                              "平仓价:%.2f | 净利润:%.2f %s",
                              slotIndex + 1, ticket, vol, price, net, currency));
        }
      else
        {
         failCount++;
         PL_Error(StringFormat("【止盈平仓失败】槽位:%d | Ticket:%I64u | "
                               "retcode:%d | 描述:%s",
                               slotIndex + 1, ticket,
                               g_trade.ResultRetcode(),
                               g_trade.ResultRetcodeDescription()));
        }
     }

   if(closedCount > 0)
      PL_Info(StringFormat("【止盈完成】槽位:%d | 成功平仓:%d笔 失败:%d笔",
                           slotIndex + 1, closedCount, failCount));

   return (closedCount > 0);
  }

//+------------------------------------------------------------------+
//| 平掉本 EA 所有多单（全局总止盈触发时使用）                         |
//| 遍历所有匹配 Magic + Symbol 的 BUY 持仓并逐一平仓                 |
//| 参数: reason - 平仓原因描述（写入日志）                            |
//+------------------------------------------------------------------+
void CloseAllSlotsPositions(const string reason)
  {
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   double totalNet = GetAllSlotsNetProfit();
   int    closedCount = 0;
   int    failCount   = 0;

   PL_Info(StringFormat("【全局平仓开始】原因:%s | 当前总净利润:%.2f %s",
                        reason, totalNet, currency));

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(!g_posInfo.SelectByIndex(i))
         continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic)
         continue;
      if(g_posInfo.PositionType() != POSITION_TYPE_BUY)
         continue;

      ulong  ticket  = g_posInfo.Ticket();
      double vol     = g_posInfo.Volume();
      string cmt     = g_posInfo.Comment();

      if(g_trade.PositionClose(ticket))
        {
         closedCount++;
         PL_Info(StringFormat("  平仓成功 | Ticket:%I64u 手数:%.2f 注释:%s",
                              ticket, vol, cmt));
        }
      else
        {
         failCount++;
         PL_Error(StringFormat("  平仓失败 | Ticket:%I64u retcode:%d 描述:%s",
                               ticket, g_trade.ResultRetcode(),
                               g_trade.ResultRetcodeDescription()));
        }
     }

   PL_Info(StringFormat("【全局平仓完成】原因:%s | 总净利润:%.2f %s | 成功:%d笔 失败:%d笔",
                        reason, totalNet, currency, closedCount, failCount));
  }

//+------------------------------------------------------------------+
//| 止盈处理主循环                                                     |
//| 遍历所有槽位，逐一检查是否达到独立止盈条件                         |
//| 调用时机：OnTick 主逻辑中，在全局止盈检查之后                      |
//+------------------------------------------------------------------+
void ProcessTakeProfit()
  {
   for(int i = 0; i < SLOT_COUNT; i++)
     {
      CloseSlotIfTakeProfit(i);
     }
  }

//+------------------------------------------------------------------+
//| 开仓处理主循环                                                     |
//| 按槽位顺序（1→2→3）检查开仓条件，每个 Tick 最多开一层              |
//| 这样设计是为了防止价格跳空时多层同时被触发                         |
//| 参数: ask - 当前买价                                               |
//| 调用时机：OnTick 主逻辑中，在止盈检查之后                          |
//+------------------------------------------------------------------+
void ProcessNewEntries(const double ask)
  {
   for(int i = 0; i < SLOT_COUNT; i++)
     {
      if(CanOpenSlot(i, ask))
        {
         OpenLongSlot(i, ask);
         break;   // 关键：每 Tick 最多开一层，立即退出循环
        }
     }
  }

//+------------------------------------------------------------------+
