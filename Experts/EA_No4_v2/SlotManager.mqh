//+------------------------------------------------------------------+
//|                                                 SlotManager.mqh  |
//|        EA No.4 v2 — 槽位管理模块                                  |
//|        职责：槽位初始化/校验、持仓查询、开仓条件判断、工具函数      |
//|        依赖：Defines.mqh, Globals.mqh, PLogger.mqh                |
//+------------------------------------------------------------------+
#property strict

//+------------------------------------------------------------------+
//| 生成槽位对应的订单注释字符串                                       |
//| 用于在下单时标记属于哪个槽位，以及后续通过注释匹配持仓              |
//| 参数: slotIndex - 槽位索引（0/1/2）                                |
//| 返回: "EA4v2_S1" / "EA4v2_S2" / "EA4v2_S3"                       |
//+------------------------------------------------------------------+
string SlotComment(const int slotIndex)
  {
   return EA4V2_SLOT_PREFIX + IntegerToString(slotIndex + 1);
  }

//+------------------------------------------------------------------+
//| 规范手数到品种允许范围与步长                                       |
//| 确保手数满足：minLot <= lots <= maxLot，且为 lotStep 的整数倍      |
//| 参数: lots - 期望手数                                              |
//| 返回: 规范后的手数                                                 |
//+------------------------------------------------------------------+
double NormalizeLots(double lots)
  {
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   // 防御：步长无效时使用默认值
   if(lotStep <= 0)
      lotStep = 0.01;

   // 向下取整到最近的步长倍数
   lots = MathFloor(lots / lotStep) * lotStep;

   // 夹紧到允许范围
   if(lots < minLot)
      lots = minLot;
   if(lots > maxLot)
      lots = maxLot;

   return NormalizeDouble(lots, 2);
  }

//+------------------------------------------------------------------+
//| 判断指定槽位是否有持仓                                             |
//| 通过 Magic + Symbol + PositionType + Comment 四重匹配              |
//| 参数: slotIndex   - 槽位索引（0/1/2）                             |
//|       firstTicket - [输出] 找到的首笔持仓 Ticket（0 表示未找到）   |
//| 返回: true=有匹配持仓, false=无持仓                                |
//+------------------------------------------------------------------+
bool HasSlotPosition(const int slotIndex, ulong &firstTicket)
  {
   firstTicket = 0;
   string comment = SlotComment(slotIndex);

   // 从后往前遍历所有持仓（后开的在前面，效率略高）
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(!g_posInfo.SelectByIndex(i))
         continue;

      // 四重匹配：品种 + Magic + 方向(多单) + 注释
      if(g_posInfo.Symbol() != _Symbol)
         continue;
      if(g_posInfo.Magic() != InpMagic)
         continue;
      if(g_posInfo.PositionType() != POSITION_TYPE_BUY)
         continue;
      if(StringCompare(g_posInfo.Comment(), comment) == 0)
        {
         firstTicket = g_posInfo.Ticket();
         return true;
        }
     }

   return false;
  }

//+------------------------------------------------------------------+
//| 获取指定槽位的当前净盈亏                                           |
//| 净盈亏 = Profit + Swap + Commission（含佣金和隔夜利息）            |
//| 参数: slotIndex - 槽位索引（0/1/2）                                |
//| 返回: 该槽位所有匹配持仓的合计净盈亏                               |
//+------------------------------------------------------------------+
double GetSlotNetProfit(const int slotIndex)
  {
   double total = 0.0;
   string comment = SlotComment(slotIndex);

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

      total += g_posInfo.Profit() + g_posInfo.Swap() + g_posInfo.Commission();
     }

   return total;
  }

//+------------------------------------------------------------------+
//| 获取本 EA 所有槽位的合计净盈亏                                     |
//| 遍历所有匹配 Magic + Symbol 的多单持仓                             |
//| 返回: 合计净盈亏（Profit + Swap + Commission）                     |
//+------------------------------------------------------------------+
double GetAllSlotsNetProfit()
  {
   double total = 0.0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(!g_posInfo.SelectByIndex(i))
         continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic)
         continue;
      if(g_posInfo.PositionType() != POSITION_TYPE_BUY)
         continue;

      total += g_posInfo.Profit() + g_posInfo.Swap() + g_posInfo.Commission();
     }

   return total;
  }

//+------------------------------------------------------------------+
//| 判断指定槽位是否满足开仓条件                                       |
//| 检查链路（全部通过才返回 true）：                                   |
//|   1. 槽位已启用                                                    |
//|   2. 参数有效（entryPrice/lots/tpMoney > 0）                       |
//|   3. 冷却时间已过                                                  |
//|   4. 该槽位当前无持仓                                              |
//|   5. 层级依赖满足（上层需有持仓且浮亏）                             |
//|   6. 价格触发（Ask <= entryPrice）                                 |
//| 参数: slotIndex - 槽位索引（0/1/2）                                |
//|       ask       - 当前买价                                         |
//| 返回: true=满足所有开仓条件                                        |
//+------------------------------------------------------------------+
bool CanOpenSlot(const int slotIndex, const double ask)
  {
   //--- 检查1：槽位必须启用
   if(!g_slots[slotIndex].enabled)
      return false;

   //--- 检查2：参数必须全部有效
   if(g_slots[slotIndex].entryPrice <= 0.0 ||
      g_slots[slotIndex].lots       <= 0.0 ||
      g_slots[slotIndex].tpMoney    <= 0.0)
      return false;

   //--- 检查3：冷却时间（距上次开仓不足冷却秒数则跳过）
   if(g_openCooldownSec > 0 &&
      TimeCurrent() - g_lastOpenTime < (datetime)g_openCooldownSec)
      return false;

   //--- 检查4：该槽位不能已有持仓
   ulong dummy = 0;
   if(HasSlotPosition(slotIndex, dummy))
      return false;

   //--- 检查5：层级依赖
   // 槽位1（slotIndex==0）：无依赖，直接看价格
   // 槽位2（slotIndex==1）：需要槽位1有持仓且浮亏
   // 槽位3（slotIndex==2）：需要槽位2有持仓且浮亏
   if(slotIndex == 1)
     {
      ulong s1Ticket = 0;
      if(!HasSlotPosition(0, s1Ticket))
         return false;   // 槽位1无持仓 → 不允许开槽位2
      double s1Net = GetSlotNetProfit(0);
      if(s1Net >= 0.0)
         return false;   // 槽位1未浮亏 → 不需要加仓
     }
   else if(slotIndex == 2)
     {
      ulong s2Ticket = 0;
      if(!HasSlotPosition(1, s2Ticket))
         return false;   // 槽位2无持仓 → 不允许开槽位3
      double s2Net = GetSlotNetProfit(1);
      if(s2Net >= 0.0)
         return false;   // 槽位2未浮亏 → 不需要加仓
     }

   //--- 检查6：价格触发（Ask <= 预设触发价）
   if(ask <= g_slots[slotIndex].entryPrice)
      return true;

   return false;
  }

//+------------------------------------------------------------------+
//| 初始化/重载槽位配置并进行参数校验                                  |
//| 此函数可被多次调用（首次启动 + 运行时参数变更）                    |
//| 校验逻辑：                                                        |
//|   - 槽位1 为必配层，参数无效则整体无效                             |
//|   - 槽位2/3 为可选层，启用但参数无效时自动禁用                     |
//| 结果写入 g_paramsValid 全局标志                                    |
//+------------------------------------------------------------------+
void InitSlots()
  {
   g_paramsValid = true;

   //--- 槽位1（必配）：强制启用，参数必须全部有效
   g_slots[0].enabled = true;
   if(g_slots[0].entryPrice <= 0.0 ||
      g_slots[0].lots       <= 0.0 ||
      g_slots[0].tpMoney    <= 0.0)
     {
      PL_Error("【参数校验失败】槽位1 参数无效（EntryPrice/Lots/TP_Money 必须 > 0）。"
               "EA 将不执行任何交易逻辑，请修正后重新应用。");
      g_paramsValid = false;
     }

   //--- 槽位2（可选）：启用时参数须有效，否则自动禁用并告警
   if(g_slots[1].enabled &&
      (g_slots[1].entryPrice <= 0.0 ||
       g_slots[1].lots       <= 0.0 ||
       g_slots[1].tpMoney    <= 0.0))
     {
      PL_Warn("【参数校验】槽位2 已启用但参数无效（需 > 0），将自动关闭槽位2。");
      g_slots[1].enabled = false;
     }

   //--- 槽位3（可选）：同上
   if(g_slots[2].enabled &&
      (g_slots[2].entryPrice <= 0.0 ||
       g_slots[2].lots       <= 0.0 ||
       g_slots[2].tpMoney    <= 0.0))
     {
      PL_Warn("【参数校验】槽位3 已启用但参数无效（需 > 0），将自动关闭槽位3。");
      g_slots[2].enabled = false;
     }

   //--- 输出完整配置摘要到日志
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   PL_Info("---------- 槽位配置摘要 ----------");
   for(int i = 0; i < SLOT_COUNT; i++)
     {
      PL_Info(StringFormat("  槽位%d | 状态:%s | 触发价:%.2f | 手数:%.2f | 止盈:%.2f %s",
                           i + 1,
                           g_slots[i].enabled ? "启用" : "关闭",
                           g_slots[i].entryPrice,
                           g_slots[i].lots,
                           g_slots[i].tpMoney,
                           currency));
     }

   //--- 输出全局止盈配置
   if(g_globalTPMoney > 0.0)
      PL_Info(StringFormat("  全局止盈: 启用 | 目标:%.2f %s", g_globalTPMoney, currency));
   else
      PL_Info("  全局止盈: 未启用（<= 0）");

   PL_Info(StringFormat("  冷却时间: %d 秒", g_openCooldownSec));
   PL_Info("-----------------------------------");
  }

//+------------------------------------------------------------------+
