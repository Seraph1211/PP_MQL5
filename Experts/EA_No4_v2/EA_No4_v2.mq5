//+------------------------------------------------------------------+
//|                                                  EA_No4_v2.mq5   |
//|        EA No.4 v2 — 三层手动多单分层加仓（悬浮面板版）             |
//|                                                                    |
//|  核心特性:                                                         |
//|    - 可拖动悬浮面板：参数设置面板常驻图表，支持拖动和最小化         |
//|    - 运行时参数热调整：无需重启即可修改参数并立即生效               |
//|    - 模块化架构：按职责拆分为多个 .mqh 文件，便于维护               |
//|    - 三层加仓：最多同时持有 3 笔多单，独立配置入场价/手数/止盈     |
//|    - 双重止盈：单层独立止盈 + 全局总止盈                           |
//|    - 完整日志：PLogger 按天落盘，覆盖开仓/止盈/心跳/参数变更       |
//|                                                                    |
//|  使用方法:                                                         |
//|    1. 将 EA 拖放到图表上                                           |
//|    2. 在悬浮面板中设置各槽位的触发价/手数/止盈金额                 |
//|    3. 点击「应用参数」按钮启动交易                                 |
//|    4. 运行中可随时修改参数并重新点击「应用参数」                   |
//|                                                                    |
//|  文件结构:                                                         |
//|    EA_No4_v2.mq5      — 主入口（本文件）                           |
//|    Defines.mqh         — 常量、宏、颜色与尺寸配置                  |
//|    Globals.mqh         — 结构体、全局变量定义                      |
//|    SlotManager.mqh     — 槽位管理（初始化/条件判断/持仓查询）      |
//|    TradeExecutor.mqh   — 交易执行（开仓/平仓/止盈处理）            |
//|    Heartbeat.mqh       — 心跳日志、账户信息、参数变更记录          |
//|    PanelUI.mqh         — 悬浮面板 UI（创建/拖动/读写/状态显示）    |
//+------------------------------------------------------------------+
#property copyright "Seraph"
#property link      ""
#property version   "2.00"
#property strict
#property description "EA No.4 v2 - 三层手动多单分层加仓（悬浮面板版）"
#property description "可拖动参数面板 | 运行时参数热调整 | 模块化架构"
#property description "独立止盈 + 全局总止盈 | 完整日志监控"

//========================================================
// 标准库引入
//========================================================
#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

//========================================================
// 日志工具（PLogger：按天落盘日志）
//========================================================
#include "..\..\Common\Logger\PLogger.mqh"

//========================================================
// 输入参数
// 放在模块 include 之前，确保所有模块可引用这些变量
// 注意：大部分交易参数通过悬浮面板设置，此处仅保留
//       不常修改的基础配置
//========================================================
input group "=== 基础参数 ==="
input int      InpMagic           = 202604;   // EA 魔术号（No.4 v2 专用，区分不同 EA 实例）
input int      InpHeartbeatSec    = 600;      // 心跳日志间隔(秒)（0=关闭心跳）

//========================================================
// v2 模块引入（按依赖顺序，勿调换！）
// 1. Defines   — 常量定义（无依赖）
// 2. Globals   — 全局变量（依赖 Defines + Trade 库）
// 3. SlotManager — 槽位逻辑（依赖 Globals + PLogger）
// 4. TradeExecutor — 交易执行（依赖 SlotManager）
// 5. Heartbeat — 日志（依赖 SlotManager）
// 6. PanelUI   — 面板 UI（依赖以上所有）
//========================================================
#include "Defines.mqh"
#include "Globals.mqh"
#include "SlotManager.mqh"
#include "TradeExecutor.mqh"
#include "Heartbeat.mqh"
#include "PanelUI.mqh"

//+------------------------------------------------------------------+
//| Expert initialization function                                     |
//| EA 加载到图表时调用                                                |
//| 职责：初始化日志、配置交易对象、创建悬浮面板                       |
//+------------------------------------------------------------------+
int OnInit()
  {
   //--- 初始化日志系统（"EA_No4v2" 作为日志文件前缀）
   PL_Init("EA_No4v2", true);
   PL_Info("==========================================================");
   PL_Info("  EA No.4 v2 启动 — 三层手动多单分层加仓（悬浮面板版）");
   PL_Info("==========================================================");

   //--- 配置交易对象
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(10);        // 允许 10 点滑点
   g_trade.SetTypeFilling(ORDER_FILLING_IOC);
   PL_Info(StringFormat("交易对象已配置 | Magic:%d | 滑点:10 | 填充模式:IOC", InpMagic));

   //--- 检查交易权限
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      PL_Warn("【注意】终端未启用 Algo 交易！"
              "请点击图表上方「Algo 交易」按钮，或在 工具→选项→EA 中启用。");

   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))
      PL_Warn("【注意】当前账户不允许交易！请检查账户状态。");

   //--- 输出账户环境信息
   LogAccountInfo();

   //--- 重置参数状态标志
   g_paramsApplied = false;
   g_paramsValid   = false;

   //--- 创建悬浮参数面板（面板将常驻图表，不会消失）
   PanelCreate();

   PL_Info("EA 初始化完成。请在悬浮面板中设置参数后点击「应用参数」启动交易。");

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                   |
//| EA 被移除或图表关闭时调用                                          |
//| 职责：销毁面板、记录卸载原因                                       |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   //--- 销毁悬浮面板（删除所有面板 UI 对象）
   PanelDestroy();

   //--- 将卸载原因转为可读文本
   string reasonStr;
   switch(reason)
     {
      case REASON_PROGRAM:     reasonStr = "程序调用 ExpertRemove()";   break;
      case REASON_REMOVE:      reasonStr = "EA 被从图表移除";           break;
      case REASON_RECOMPILE:   reasonStr = "EA 程序已重新编译";         break;
      case REASON_CHARTCHANGE: reasonStr = "品种或时间周期已变更";       break;
      case REASON_CHARTCLOSE:  reasonStr = "图表已关闭";                break;
      case REASON_PARAMETERS:  reasonStr = "输入参数已变更";            break;
      case REASON_ACCOUNT:     reasonStr = "账户已变更";                break;
      case REASON_TEMPLATE:    reasonStr = "应用了新模板";              break;
      default:                 reasonStr = StringFormat("其他原因(code:%d)", reason); break;
     }

   PL_Info("==========================================================");
   PL_Info(StringFormat("  EA No.4 v2 卸载 | 原因: %s", reasonStr));
   PL_Info("==========================================================");
  }

//+------------------------------------------------------------------+
//| Expert tick function                                               |
//| 每个价格变动时调用                                                 |
//| 主逻辑执行顺序：                                                   |
//|   0. 面板状态刷新（始终执行，确保实时价格显示）                    |
//|   1. 前置检查（参数是否已应用，未应用则跳过交易逻辑）              |
//|   2. 心跳日志                                                      |
//|   3. 全局总止盈检查（最高优先级）                                  |
//|   4. 单层独立止盈检查                                              |
//|   5. 尝试新开仓（按槽位顺序，每 tick 最多一层）                    |
//+------------------------------------------------------------------+
void OnTick()
  {
   //--- 0. 面板状态刷新（始终执行，即使参数未应用也需显示实时价格）
   //    节流：每 PANEL_STATUS_UPDATE_MS 毫秒刷新一次
   uint now = GetTickCount();
   if(now - g_lastPanelUpdate >= PANEL_STATUS_UPDATE_MS)
     {
      g_lastPanelUpdate = now;
      PanelUpdateStatus();
     }

   //--- 1. 前置检查：参数尚未应用或无效，不执行任何交易逻辑
   if(!g_paramsValid || !g_paramsApplied)
      return;

   //--- 2. 心跳日志（按间隔周期输出）
   if(InpHeartbeatSec > 0 &&
      TimeCurrent() - g_lastHeartbeat >= (datetime)InpHeartbeatSec)
     {
      g_lastHeartbeat = TimeCurrent();
      LogHeartbeat();
     }

   //--- 3. 全局总止盈检查（优先级最高）
   //    当所有槽位合计净利润 >= 全局目标时，一次性平掉所有持仓
   if(g_globalTPMoney > 0.0)
     {
      double totalNet = GetAllSlotsNetProfit();
      if(totalNet >= g_globalTPMoney)
        {
         PL_Info(StringFormat("【全局止盈触发】总净利润 %.2f >= 目标 %.2f %s",
                              totalNet, g_globalTPMoney,
                              AccountInfoString(ACCOUNT_CURRENCY)));
         CloseAllSlotsPositions("达到全局总止盈目标");
         return;
        }
     }

   //--- 4. 单层独立止盈检查（遍历每个槽位）
   ProcessTakeProfit();

   //--- 5. 尝试新开仓（按槽位顺序 1→2→3，每 tick 最多开一层）
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(ask > 0.0)
      ProcessNewEntries(ask);
  }

//+------------------------------------------------------------------+
//| 图表事件回调                                                       |
//| 所有图表交互事件（鼠标、点击等）统一分发给面板模块处理              |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam,
                  const double &dparam, const string &sparam)
  {
   PanelHandleChartEvent(id, lparam, dparam, sparam);
  }

//+------------------------------------------------------------------+
//| 交易事务回调                                                       |
//| 当有成交发生时，记录详细的审计日志                                  |
//| 仅记录本 EA（匹配 Magic）的平仓成交（DEAL_ENTRY_OUT/INOUT）       |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction& trans,
                        const MqlTradeRequest&      request,
                        const MqlTradeResult&       result)
  {
   //--- 仅处理成交添加事件
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   //--- 仅处理当前品种
   if(trans.symbol != _Symbol)
      return;

   //--- 选择成交记录
   if(!HistoryDealSelect(trans.deal))
      return;

   //--- 仅处理本 EA 的成交（Magic 匹配）
   ulong magic = (ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(magic != (ulong)InpMagic)
      return;

   //--- 仅记录平仓成交（入场成交在 OpenLongSlot 中已记录）
   int entry = (int)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT)
      return;

   //--- 提取成交详情
   long   ticket     = (long)HistoryDealGetInteger(trans.deal, DEAL_TICKET);
   int    deal_type  = (int)HistoryDealGetInteger(trans.deal, DEAL_TYPE);
   double volume     = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   double price      = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double profit     = HistoryDealGetDouble(trans.deal, DEAL_PROFIT);
   double commission = HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   double swap       = HistoryDealGetDouble(trans.deal, DEAL_SWAP);
   double net        = profit + commission + swap;
   string comment    = HistoryDealGetString(trans.deal, DEAL_COMMENT);

   string dir = (deal_type == DEAL_TYPE_BUY)  ? "BUY"  :
                (deal_type == DEAL_TYPE_SELL) ? "SELL" : "UNKNOWN";

   PL_Info(StringFormat(
      "【成交审计】Ticket:%I64d | 方向:%s | 手数:%.2f | 价格:%.2f | "
      "净盈亏:%.2f | 佣金:%.2f | 掉期:%.2f | 注释:%s",
      ticket, dir, volume, price, net, commission, swap, comment));
  }

//+------------------------------------------------------------------+
