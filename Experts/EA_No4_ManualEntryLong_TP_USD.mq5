//+------------------------------------------------------------------+
//|                           EA_No4_ManualEntryLong_TP_USD.mq5      |
//|        三层手动多单分层加仓，按金额止盈，可选全局总止盈版本        |
//+------------------------------------------------------------------+
#property copyright "Seraph"
#property link      ""
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include "..\Common\Logger\PLogger.mqh"

//--- 槽位数量
#define SLOT_COUNT 3

//--- 槽位注释前缀（用于区分各层持仓）
#define EA4_SLOT_PREFIX "EA4_S"

//--- 弹窗对象名前缀（便于统一删除）
#define PREFIX_DLG   "EA4_Dlg_"

//--- 输入参数（仅保留魔术号和心跳间隔；其余通过弹窗设置）
input group "=== 基础参数 ==="
input int      InpMagic           = 202604;   // EA 魔术号（No.4 专用）
input int      InpHeartbeatSec    = 600;      // 心跳日志间隔（秒）

//--- 槽位配置
struct SlotConfig
  {
   double entryPrice;
   double lots;
   double tpMoney;
   bool   enabled;
  };

SlotConfig      g_slots[SLOT_COUNT];

//--- 通过弹窗设置的运行参数
double          g_slotEntry[SLOT_COUNT]    = {0.0, 0.0, 0.0};
double          g_slotLots[SLOT_COUNT]     = {0.0, 0.0, 0.0};
double          g_slotTPMoney[SLOT_COUNT]  = {0.0, 0.0, 0.0};
bool            g_slotEnabled[SLOT_COUNT]  = {true, true, true}; // 槽位1强制启用，2/3可在弹窗中关闭
double          g_globalTPMoney            = 0.0;                // 全局总止盈金额（<=0 关闭）
int             g_openCooldownSec          = 5;                  // 开仓冷却时间（秒）
bool            g_paramsSet                = false;              // 是否已通过弹窗确认参数

//--- 全局对象
CTrade          g_trade;
CPositionInfo   g_posInfo;

//--- 运行状态
bool            g_paramsValid      = false;
datetime        g_lastOpenTime     = 0;
datetime        g_lastHeartbeat    = 0;

//+------------------------------------------------------------------+
//| 工具：账户与环境信息日志                                         |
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
      "EA_No4 启动 | 账户:%I64d 名称:%s 货币:%s 杠杆:%d | 余额:%.2f 权益:%.2f | 符号:%s 周期:%s | 终端允许EA:%s 账户允许交易:%s",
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
//| 创建启动参数设置弹窗                                             |
//| 槽位1（必配）：开仓价/手数/止盈金额                              |
//| 槽位2/3（可选）：启用标志 + 开仓价/手数/止盈金额                  |
//| 全局参数：全局止盈金额/开仓冷却时间                              |
//+------------------------------------------------------------------+
void CreateSetupDialog()
  {
   int x0    = 24;
   int y0    = 36;
   int rowH  = 24;
   int wLabel = 200;
   int wEdit  = 140;
   int hEdit  = 20;
   int pad    = 20;

   int rows  = 0;

   // 规划行号
   int rowSlot1Title   = rows++; // 槽位1标题
   int rowS1Entry      = rows++;
   int rowS1Lots       = rows++;
   int rowS1TP         = rows++;

   int rowSlot2Title   = rows++;
   int rowS2Enable     = rows++;
   int rowS2Entry      = rows++;
   int rowS2Lots       = rows++;
   int rowS2TP         = rows++;

   int rowSlot3Title   = rows++;
   int rowS3Enable     = rows++;
   int rowS3Entry      = rows++;
   int rowS3Lots       = rows++;
   int rowS3TP         = rows++;

   int rowGlobalTP     = rows++;
   int rowCooldown     = rows++;
   int rowButton       = rows++;

   int totalH = rowButton * rowH + 60;
   int totalW = wLabel + wEdit + pad * 2;

   // 背景
   ObjectCreate(0, PREFIX_DLG "Back", OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_XDISTANCE, x0 - pad);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_YDISTANCE, y0 - pad);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_XSIZE, totalW);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_YSIZE, totalH);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_BGCOLOR, clrWhite);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, PREFIX_DLG "Back", OBJPROP_SELECTABLE, false);

   // 槽位1标题
   ObjectCreate(0, PREFIX_DLG "S1_Title", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S1_Title", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S1_Title", OBJPROP_YDISTANCE, y0 + rowSlot1Title * rowH);
   ObjectSetString(0, PREFIX_DLG "S1_Title", OBJPROP_TEXT, "槽位1（必配）");
   ObjectSetInteger(0, PREFIX_DLG "S1_Title", OBJPROP_SELECTABLE, false);

   // 槽位1 开仓价
   ObjectCreate(0, PREFIX_DLG "S1_LblEntry", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S1_LblEntry", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S1_LblEntry", OBJPROP_YDISTANCE, y0 + rowS1Entry * rowH);
   ObjectSetString(0, PREFIX_DLG "S1_LblEntry", OBJPROP_TEXT, "槽位1 开仓触发价:");
   ObjectSetInteger(0, PREFIX_DLG "S1_LblEntry", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S1_EditEntry", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditEntry", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditEntry", OBJPROP_YDISTANCE, y0 + rowS1Entry * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditEntry", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditEntry", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S1_EditEntry", OBJPROP_TEXT, DoubleToString(g_slotEntry[0] > 0.0 ? g_slotEntry[0] : 2650.0, 2));

   // 槽位1 手数
   ObjectCreate(0, PREFIX_DLG "S1_LblLots", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S1_LblLots", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S1_LblLots", OBJPROP_YDISTANCE, y0 + rowS1Lots * rowH);
   ObjectSetString(0, PREFIX_DLG "S1_LblLots", OBJPROP_TEXT, "槽位1 手数:");
   ObjectSetInteger(0, PREFIX_DLG "S1_LblLots", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S1_EditLots", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditLots", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditLots", OBJPROP_YDISTANCE, y0 + rowS1Lots * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditLots", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditLots", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S1_EditLots", OBJPROP_TEXT, DoubleToString(g_slotLots[0] > 0.0 ? g_slotLots[0] : 0.10, 2));

   // 槽位1 止盈金额
   ObjectCreate(0, PREFIX_DLG "S1_LblTP", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S1_LblTP", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S1_LblTP", OBJPROP_YDISTANCE, y0 + rowS1TP * rowH);
   ObjectSetString(0, PREFIX_DLG "S1_LblTP", OBJPROP_TEXT, "槽位1 止盈金额(" + AccountInfoString(ACCOUNT_CURRENCY) + "):");
   ObjectSetInteger(0, PREFIX_DLG "S1_LblTP", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S1_EditTP", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditTP", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditTP", OBJPROP_YDISTANCE, y0 + rowS1TP * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditTP", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S1_EditTP", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S1_EditTP", OBJPROP_TEXT, DoubleToString(g_slotTPMoney[0] > 0.0 ? g_slotTPMoney[0] : 100.0, 2));

   // 槽位2标题
   ObjectCreate(0, PREFIX_DLG "S2_Title", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_Title", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S2_Title", OBJPROP_YDISTANCE, y0 + rowSlot2Title * rowH);
   ObjectSetString(0, PREFIX_DLG "S2_Title", OBJPROP_TEXT, "槽位2（可选）");
   ObjectSetInteger(0, PREFIX_DLG "S2_Title", OBJPROP_SELECTABLE, false);

   // 槽位2 启用标志（1=启用,0=关闭）
   ObjectCreate(0, PREFIX_DLG "S2_LblEnable", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_LblEnable", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S2_LblEnable", OBJPROP_YDISTANCE, y0 + rowS2Enable * rowH);
   ObjectSetString(0, PREFIX_DLG "S2_LblEnable", OBJPROP_TEXT, "槽位2 启用(1=是,0=否):");
   ObjectSetInteger(0, PREFIX_DLG "S2_LblEnable", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S2_EditEnable", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditEnable", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditEnable", OBJPROP_YDISTANCE, y0 + rowS2Enable * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditEnable", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditEnable", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S2_EditEnable", OBJPROP_TEXT, g_slotEnabled[1] ? "1" : "0");

   // 槽位2 开仓价
   ObjectCreate(0, PREFIX_DLG "S2_LblEntry", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_LblEntry", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S2_LblEntry", OBJPROP_YDISTANCE, y0 + rowS2Entry * rowH);
   ObjectSetString(0, PREFIX_DLG "S2_LblEntry", OBJPROP_TEXT, "槽位2 开仓触发价:");
   ObjectSetInteger(0, PREFIX_DLG "S2_LblEntry", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S2_EditEntry", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditEntry", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditEntry", OBJPROP_YDISTANCE, y0 + rowS2Entry * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditEntry", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditEntry", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S2_EditEntry", OBJPROP_TEXT, DoubleToString(g_slotEntry[1] > 0.0 ? g_slotEntry[1] : 2635.0, 2));

   // 槽位2 手数
   ObjectCreate(0, PREFIX_DLG "S2_LblLots", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_LblLots", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S2_LblLots", OBJPROP_YDISTANCE, y0 + rowS2Lots * rowH);
   ObjectSetString(0, PREFIX_DLG "S2_LblLots", OBJPROP_TEXT, "槽位2 手数:");
   ObjectSetInteger(0, PREFIX_DLG "S2_LblLots", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S2_EditLots", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditLots", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditLots", OBJPROP_YDISTANCE, y0 + rowS2Lots * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditLots", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditLots", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S2_EditLots", OBJPROP_TEXT, DoubleToString(g_slotLots[1] > 0.0 ? g_slotLots[1] : 0.15, 2));

   // 槽位2 止盈金额
   ObjectCreate(0, PREFIX_DLG "S2_LblTP", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_LblTP", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S2_LblTP", OBJPROP_YDISTANCE, y0 + rowS2TP * rowH);
   ObjectSetString(0, PREFIX_DLG "S2_LblTP", OBJPROP_TEXT, "槽位2 止盈金额(" + AccountInfoString(ACCOUNT_CURRENCY) + "):");
   ObjectSetInteger(0, PREFIX_DLG "S2_LblTP", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S2_EditTP", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditTP", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditTP", OBJPROP_YDISTANCE, y0 + rowS2TP * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditTP", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S2_EditTP", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S2_EditTP", OBJPROP_TEXT, DoubleToString(g_slotTPMoney[1] > 0.0 ? g_slotTPMoney[1] : 120.0, 2));

   // 槽位3标题
   ObjectCreate(0, PREFIX_DLG "S3_Title", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_Title", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S3_Title", OBJPROP_YDISTANCE, y0 + rowSlot3Title * rowH);
   ObjectSetString(0, PREFIX_DLG "S3_Title", OBJPROP_TEXT, "槽位3（可选）");
   ObjectSetInteger(0, PREFIX_DLG "S3_Title", OBJPROP_SELECTABLE, false);

   // 槽位3 启用
   ObjectCreate(0, PREFIX_DLG "S3_LblEnable", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_LblEnable", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S3_LblEnable", OBJPROP_YDISTANCE, y0 + rowS3Enable * rowH);
   ObjectSetString(0, PREFIX_DLG "S3_LblEnable", OBJPROP_TEXT, "槽位3 启用(1=是,0=否):");
   ObjectSetInteger(0, PREFIX_DLG "S3_LblEnable", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S3_EditEnable", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditEnable", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditEnable", OBJPROP_YDISTANCE, y0 + rowS3Enable * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditEnable", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditEnable", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S3_EditEnable", OBJPROP_TEXT, g_slotEnabled[2] ? "1" : "0");

   // 槽位3 开仓价
   ObjectCreate(0, PREFIX_DLG "S3_LblEntry", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_LblEntry", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S3_LblEntry", OBJPROP_YDISTANCE, y0 + rowS3Entry * rowH);
   ObjectSetString(0, PREFIX_DLG "S3_LblEntry", OBJPROP_TEXT, "槽位3 开仓触发价:");
   ObjectSetInteger(0, PREFIX_DLG "S3_LblEntry", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S3_EditEntry", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditEntry", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditEntry", OBJPROP_YDISTANCE, y0 + rowS3Entry * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditEntry", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditEntry", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S3_EditEntry", OBJPROP_TEXT, DoubleToString(g_slotEntry[2] > 0.0 ? g_slotEntry[2] : 2620.0, 2));

   // 槽位3 手数
   ObjectCreate(0, PREFIX_DLG "S3_LblLots", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_LblLots", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S3_LblLots", OBJPROP_YDISTANCE, y0 + rowS3Lots * rowH);
   ObjectSetString(0, PREFIX_DLG "S3_LblLots", OBJPROP_TEXT, "槽位3 手数:");
   ObjectSetInteger(0, PREFIX_DLG "S3_LblLots", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S3_EditLots", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditLots", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditLots", OBJPROP_YDISTANCE, y0 + rowS3Lots * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditLots", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditLots", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S3_EditLots", OBJPROP_TEXT, DoubleToString(g_slotLots[2] > 0.0 ? g_slotLots[2] : 0.20, 2));

   // 槽位3 止盈金额
   ObjectCreate(0, PREFIX_DLG "S3_LblTP", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_LblTP", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "S3_LblTP", OBJPROP_YDISTANCE, y0 + rowS3TP * rowH);
   ObjectSetString(0, PREFIX_DLG "S3_LblTP", OBJPROP_TEXT, "槽位3 止盈金额(" + AccountInfoString(ACCOUNT_CURRENCY) + "):");
   ObjectSetInteger(0, PREFIX_DLG "S3_LblTP", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "S3_EditTP", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditTP", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditTP", OBJPROP_YDISTANCE, y0 + rowS3TP * rowH);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditTP", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "S3_EditTP", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "S3_EditTP", OBJPROP_TEXT, DoubleToString(g_slotTPMoney[2] > 0.0 ? g_slotTPMoney[2] : 150.0, 2));

   // 全局止盈金额
   ObjectCreate(0, PREFIX_DLG "LblGlobalTP", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "LblGlobalTP", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "LblGlobalTP", OBJPROP_YDISTANCE, y0 + rowGlobalTP * rowH);
   ObjectSetString(0, PREFIX_DLG "LblGlobalTP", OBJPROP_TEXT, "全局止盈金额(" + AccountInfoString(ACCOUNT_CURRENCY) + ", <=0 关闭):");
   ObjectSetInteger(0, PREFIX_DLG "LblGlobalTP", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "EditGlobalTP", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "EditGlobalTP", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "EditGlobalTP", OBJPROP_YDISTANCE, y0 + rowGlobalTP * rowH);
   ObjectSetInteger(0, PREFIX_DLG "EditGlobalTP", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "EditGlobalTP", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "EditGlobalTP", OBJPROP_TEXT, DoubleToString(g_globalTPMoney, 2));

   // 开仓冷却时间
   ObjectCreate(0, PREFIX_DLG "LblCooldown", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "LblCooldown", OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, PREFIX_DLG "LblCooldown", OBJPROP_YDISTANCE, y0 + rowCooldown * rowH);
   ObjectSetString(0, PREFIX_DLG "LblCooldown", OBJPROP_TEXT, "开仓冷却时间(秒):");
   ObjectSetInteger(0, PREFIX_DLG "LblCooldown", OBJPROP_SELECTABLE, false);

   ObjectCreate(0, PREFIX_DLG "EditCooldown", OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "EditCooldown", OBJPROP_XDISTANCE, x0 + wLabel);
   ObjectSetInteger(0, PREFIX_DLG "EditCooldown", OBJPROP_YDISTANCE, y0 + rowCooldown * rowH);
   ObjectSetInteger(0, PREFIX_DLG "EditCooldown", OBJPROP_XSIZE, wEdit);
   ObjectSetInteger(0, PREFIX_DLG "EditCooldown", OBJPROP_YSIZE, hEdit);
   ObjectSetString(0, PREFIX_DLG "EditCooldown", OBJPROP_TEXT, IntegerToString(g_openCooldownSec > 0 ? g_openCooldownSec : 5));

   // 确定按钮
   ObjectCreate(0, PREFIX_DLG "BtnOK", OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_XDISTANCE, x0 + wLabel + wEdit - 70);
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_YDISTANCE, y0 + rowButton * rowH + 10);
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_XSIZE, 70);
   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_YSIZE, 24);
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
//| 工具：规范手数到品种允许范围与步长                               |
//+------------------------------------------------------------------+
double NormalizeLots(double lots)
  {
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(lotStep <= 0)
      lotStep = 0.01;

   lots = MathFloor(lots / lotStep) * lotStep;
   if(lots < minLot)
      lots = minLot;
   if(lots > maxLot)
      lots = maxLot;
   return NormalizeDouble(lots, 2);
  }

//+------------------------------------------------------------------+
//| 工具：槽位对应的订单注释                                         |
//+------------------------------------------------------------------+
string SlotComment(const int slotIndex)
  {
   // slotIndex: 0,1,2 -> "EA4_S1","EA4_S2","EA4_S3"
   return EA4_SLOT_PREFIX + IntegerToString(slotIndex + 1);
  }

//+------------------------------------------------------------------+
//| 工具：判断指定槽位是否有持仓，并可选返回一笔 Ticket（首笔）       |
//+------------------------------------------------------------------+
bool HasSlotPosition(const int slotIndex, ulong &firstTicket)
  {
   firstTicket = 0;
   string comment = SlotComment(slotIndex);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(!g_posInfo.SelectByIndex(i))
         continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic)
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
//| 工具：获取指定槽位当前净盈亏（Profit+Swap+Commission）            |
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
//| 工具：获取本 EA 所有多单的合计净盈亏                              |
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
//| 工具：平掉本 EA 所有多单（全局总止盈使用）                        |
//+------------------------------------------------------------------+
void CloseAllSlotsPositions(const string reason)
  {
   int   closedCount = 0;
   int   failCount   = 0;
   double totalNet   = GetAllSlotsNetProfit();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(!g_posInfo.SelectByIndex(i))
         continue;
      if(g_posInfo.Symbol() != _Symbol || g_posInfo.Magic() != InpMagic)
         continue;
      if(g_posInfo.PositionType() != POSITION_TYPE_BUY)
         continue;

      ulong ticket = g_posInfo.Ticket();
      if(g_trade.PositionClose(ticket))
        {
         closedCount++;
        }
      else
        {
         failCount++;
        }
     }

   PL_Info(StringFormat("全局平仓完成 | 原因:%s | 总净利润:%.2f %s | 成功笔数:%d 失败笔数:%d",
                        reason,
                        totalNet,
                        AccountInfoString(ACCOUNT_CURRENCY),
                        closedCount,
                        failCount));
  }

//+------------------------------------------------------------------+
//| 工具：若指定槽位达到自身止盈则平仓                               |
//+------------------------------------------------------------------+
bool CloseSlotIfTakeProfit(const int slotIndex)
  {
   if(!g_slots[slotIndex].enabled)
      return false;

   double net = GetSlotNetProfit(slotIndex);
   if(net < g_slots[slotIndex].tpMoney || g_slots[slotIndex].tpMoney <= 0.0)
      return false;

   string comment = SlotComment(slotIndex);
   int   closedCount = 0;
   int   failCount   = 0;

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

      ulong ticket = g_posInfo.Ticket();
      double vol   = g_posInfo.Volume();
      double price = g_posInfo.PriceCurrent();

      if(g_trade.PositionClose(ticket))
        {
         closedCount++;
         PL_Info(StringFormat("槽位:%d 止盈平仓成功 | Ticket:%I64u 手数:%.2f 平仓价:%.2f 槽位净利润:%.2f %s",
                              slotIndex + 1,
                              ticket,
                              vol,
                              price,
                              net,
                              AccountInfoString(ACCOUNT_CURRENCY)));
        }
      else
        {
         failCount++;
         PL_Error(StringFormat("槽位:%d 止盈平仓失败 | Ticket:%I64u retcode:%d 描述:%s",
                               slotIndex + 1,
                               ticket,
                               g_trade.ResultRetcode(),
                               g_trade.ResultRetcodeDescription()));
        }
     }

   return (closedCount > 0);
  }

//+------------------------------------------------------------------+
//| 工具：判断指定槽位是否满足开仓条件                               |
//+------------------------------------------------------------------+
bool CanOpenSlot(const int slotIndex, const double ask)
  {
   if(!g_slots[slotIndex].enabled)
      return false;

   // 参数检查
   if(g_slots[slotIndex].entryPrice <= 0.0 ||
      g_slots[slotIndex].lots       <= 0.0 ||
      g_slots[slotIndex].tpMoney    <= 0.0)
     {
      return false;
     }

   // 冷却时间检查
   if(g_openCooldownSec > 0 && TimeCurrent() - g_lastOpenTime < g_openCooldownSec)
      return false;

   // 槽位当前不能已有持仓
   ulong dummy = 0;
   if(HasSlotPosition(slotIndex, dummy))
      return false;

   // 层级依赖检查
   if(slotIndex == 0)
     {
      // 第一层无依赖
     }
   else if(slotIndex == 1)
     {
      // 第二层：第一层需有持仓且为浮亏
      ulong s1Ticket = 0;
      if(!HasSlotPosition(0, s1Ticket))
         return false;
      double s1Net = GetSlotNetProfit(0);
      if(s1Net >= 0.0)
         return false;
     }
   else if(slotIndex == 2)
     {
      // 第三层：第二层需有持仓且为浮亏
      ulong s2Ticket = 0;
      if(!HasSlotPosition(1, s2Ticket))
         return false;
      double s2Net = GetSlotNetProfit(1);
      if(s2Net >= 0.0)
         return false;
     }

   // 价格触发条件
   if(ask <= g_slots[slotIndex].entryPrice)
      return true;

   return false;
  }

//+------------------------------------------------------------------+
//| 工具：开指定槽位的多单                                           |
//+------------------------------------------------------------------+
bool OpenLongSlot(const int slotIndex, const double ask)
  {
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
     {
      static bool warned = false;
      if(!warned)
        {
         PL_Warn("【无法开多】请先启用 Algo 交易");
         warned = true;
        }
      return false;
     }

   double lots = NormalizeLots(g_slots[slotIndex].lots);
   if(lots <= 0.0)
      return false;

   string comment = SlotComment(slotIndex);

   if(g_trade.Buy(lots, _Symbol, ask, 0.0, 0.0, comment))
     {
      PL_Info(StringFormat("开仓成功 | 槽位:%d 手数:%.2f 价格:%.2f 止盈金额:%.2f %s",
                           slotIndex + 1,
                           lots,
                           ask,
                           g_slots[slotIndex].tpMoney,
                           AccountInfoString(ACCOUNT_CURRENCY)));
      g_lastOpenTime = TimeCurrent();
      return true;
     }

   PL_Error(StringFormat("开仓失败 | 槽位:%d retcode:%d 描述:%s",
                         slotIndex + 1,
                         g_trade.ResultRetcode(),
                         g_trade.ResultRetcodeDescription()));
   return false;
  }

//+------------------------------------------------------------------+
//| 初始化槽位配置（从输入参数加载，并做基础校验）                   |
//+------------------------------------------------------------------+
void InitSlots()
  {
   // 槽位 1（必配）
   g_slots[0].entryPrice = g_slotEntry[0];
   g_slots[0].lots       = g_slotLots[0];
   g_slots[0].tpMoney    = g_slotTPMoney[0];
   g_slots[0].enabled    = true; // 必配层强制启用

   // 槽位 2
   g_slots[1].entryPrice = g_slotEntry[1];
   g_slots[1].lots       = g_slotLots[1];
   g_slots[1].tpMoney    = g_slotTPMoney[1];
   g_slots[1].enabled    = g_slotEnabled[1];

   // 槽位 3
   g_slots[2].entryPrice = g_slotEntry[2];
   g_slots[2].lots       = g_slotLots[2];
   g_slots[2].tpMoney    = g_slotTPMoney[2];
   g_slots[2].enabled    = g_slotEnabled[2];

   // 参数校验
   g_paramsValid = true;

   // 第一层必须有效
   if(g_slots[0].entryPrice <= 0.0 ||
      g_slots[0].lots       <= 0.0 ||
      g_slots[0].tpMoney    <= 0.0)
     {
      PL_Error("槽位1参数无效：EntryPrice/Lots/TP_Money 必须 > 0。EA 将不执行任何交易逻辑。");
      g_paramsValid = false;
     }

   // 第二层若启用则必须有效，否则强制禁用并告警
   if(g_slots[1].enabled &&
      (g_slots[1].entryPrice <= 0.0 ||
       g_slots[1].lots       <= 0.0 ||
       g_slots[1].tpMoney    <= 0.0))
     {
      PL_Warn("槽位2已启用但参数无效：将自动关闭槽位2。");
      g_slots[1].enabled = false;
     }

   // 第三层若启用则必须有效，否则强制禁用并告警
   if(g_slots[2].enabled &&
      (g_slots[2].entryPrice <= 0.0 ||
       g_slots[2].lots       <= 0.0 ||
       g_slots[2].tpMoney    <= 0.0))
     {
      PL_Warn("槽位3已启用但参数无效：将自动关闭槽位3。");
      g_slots[2].enabled = false;
     }

   // 打印配置摘要
   for(int i = 0; i < SLOT_COUNT; i++)
     {
      string enabledStr = g_slots[i].enabled ? "启用" : "关闭";
      PL_Info(StringFormat("槽位配置 | 槽位:%d 状态:%s Entry:%.2f Lots:%.2f TP:%.2f %s",
                           i + 1,
                           enabledStr,
                           g_slots[i].entryPrice,
                           g_slots[i].lots,
                           g_slots[i].tpMoney,
                           AccountInfoString(ACCOUNT_CURRENCY)));
     }

   if(g_globalTPMoney > 0.0)
     {
      PL_Info(StringFormat("全局总止盈启用 | 目标利润:%.2f %s",
                           g_globalTPMoney,
                           AccountInfoString(ACCOUNT_CURRENCY)));
     }
   else
     {
      PL_Info("全局总止盈未启用（<= 0）。");
     }
  }

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   PL_Init("EA_No4", true);

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(10);
   g_trade.SetTypeFilling(ORDER_FILLING_IOC);

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      PL_Warn("【提示】请启用 Algo 交易：图表上方「Algo 交易」或 工具->选项->Expert Advisors->允许 Algo 交易，否则 EA 无法下单。");

   LogAccountInfo();
   g_paramsSet   = false;
   g_paramsValid = false;

   // 启动时弹出参数设置框；用户点击「确定」前不交易
   CreateSetupDialog();
   PL_Info("请在弹窗中设置三层开仓价/手数/止盈金额、全局止盈金额和开仓冷却时间，然后点击「确定」，EA_No4 将开始运行。");
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   RemoveSetupDialog();
  }

//+------------------------------------------------------------------+
//| 心跳日志                                                          |
//+------------------------------------------------------------------+
void LogHeartbeat()
  {
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double totalNet = GetAllSlotsNetProfit();

   string msg = StringFormat("【心跳】EA_No4 运行中 | %s 买价:%.2f 卖价:%.2f | 总净利润:%.2f %s",
                             _Symbol,
                             ask,
                             bid,
                             totalNet,
                             AccountInfoString(ACCOUNT_CURRENCY));
   PL_Info(msg);
  }

//+------------------------------------------------------------------+
//| 处理弹窗「确定」：读取并校验参数                                  |
//+------------------------------------------------------------------+
bool TryAcceptDialogParams()
  {
   // 槽位1（必配）
   string s1Entry = ObjectGetString(0, PREFIX_DLG "S1_EditEntry", OBJPROP_TEXT);
   string s1Lots  = ObjectGetString(0, PREFIX_DLG "S1_EditLots",  OBJPROP_TEXT);
   string s1TP    = ObjectGetString(0, PREFIX_DLG "S1_EditTP",    OBJPROP_TEXT);

   double e1 = StringToDouble(s1Entry);
   double l1 = StringToDouble(s1Lots);
   double t1 = StringToDouble(s1TP);

   if(e1 <= 0.0)
     {
      PL_Warn("【设置无效】槽位1 开仓触发价必须大于 0，请填写有效数字");
      return false;
     }
   if(l1 <= 0.0)
     {
      PL_Warn("【设置无效】槽位1 手数必须大于 0，请填写有效数字");
      return false;
     }
   if(t1 <= 0.0)
     {
      PL_Warn("【设置无效】槽位1 止盈金额必须大于 0，请填写有效数字");
      return false;
     }

   g_slotEntry[0]   = e1;
   g_slotLots[0]    = l1;
   g_slotTPMoney[0] = t1;
   g_slotEnabled[0] = true;

   // 槽位2
   string s2Enable = ObjectGetString(0, PREFIX_DLG "S2_EditEnable", OBJPROP_TEXT);
   string s2Entry  = ObjectGetString(0, PREFIX_DLG "S2_EditEntry",  OBJPROP_TEXT);
   string s2Lots   = ObjectGetString(0, PREFIX_DLG "S2_EditLots",   OBJPROP_TEXT);
   string s2TP     = ObjectGetString(0, PREFIX_DLG "S2_EditTP",     OBJPROP_TEXT);

   int   en2 = (int)StringToInteger(s2Enable);
   double e2 = StringToDouble(s2Entry);
   double l2 = StringToDouble(s2Lots);
   double t2 = StringToDouble(s2TP);

   g_slotEnabled[1] = (en2 != 0);
   g_slotEntry[1]   = e2;
   g_slotLots[1]    = l2;
   g_slotTPMoney[1] = t2;

   if(g_slotEnabled[1] &&
      (e2 <= 0.0 || l2 <= 0.0 || t2 <= 0.0))
     {
      PL_Warn("槽位2 已启用但参数无效（开仓价/手数/止盈均需 > 0），将自动关闭槽位2。");
      g_slotEnabled[1] = false;
     }

   // 槽位3
   string s3Enable = ObjectGetString(0, PREFIX_DLG "S3_EditEnable", OBJPROP_TEXT);
   string s3Entry  = ObjectGetString(0, PREFIX_DLG "S3_EditEntry",  OBJPROP_TEXT);
   string s3Lots   = ObjectGetString(0, PREFIX_DLG "S3_EditLots",   OBJPROP_TEXT);
   string s3TP     = ObjectGetString(0, PREFIX_DLG "S3_EditTP",     OBJPROP_TEXT);

   int   en3 = (int)StringToInteger(s3Enable);
   double e3 = StringToDouble(s3Entry);
   double l3 = StringToDouble(s3Lots);
   double t3 = StringToDouble(s3TP);

   g_slotEnabled[2] = (en3 != 0);
   g_slotEntry[2]   = e3;
   g_slotLots[2]    = l3;
   g_slotTPMoney[2] = t3;

   if(g_slotEnabled[2] &&
      (e3 <= 0.0 || l3 <= 0.0 || t3 <= 0.0))
     {
      PL_Warn("槽位3 已启用但参数无效（开仓价/手数/止盈均需 > 0），将自动关闭槽位3。");
      g_slotEnabled[2] = false;
     }

   // 全局止盈
   string sGlobalTP = ObjectGetString(0, PREFIX_DLG "EditGlobalTP", OBJPROP_TEXT);
   g_globalTPMoney  = StringToDouble(sGlobalTP);

   // 冷却时间
   string sCooldown = ObjectGetString(0, PREFIX_DLG "EditCooldown", OBJPROP_TEXT);
   int cool = (int)StringToInteger(sCooldown);
   if(cool <= 0)
     {
      PL_Warn("开仓冷却时间设置无效（<=0），将使用默认值 5 秒。");
      g_openCooldownSec = 5;
     }
   else
     {
      g_openCooldownSec = cool;
     }

   // 初始化槽位配置并关闭弹窗
   InitSlots();
   g_paramsSet = true;

   if(!g_paramsValid)
     {
      // InitSlots 已输出具体错误
      return false;
     }

   RemoveSetupDialog();
   PL_Info("EA_No4 参数已确认，开始运行。");
   return true;
  }

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(!g_paramsValid || !g_paramsSet)
      return;

   // 心跳
   if(InpHeartbeatSec > 0 && TimeCurrent() - g_lastHeartbeat >= InpHeartbeatSec)
     {
      g_lastHeartbeat = TimeCurrent();
      LogHeartbeat();
     }

   // 全局总止盈检查
   if(g_globalTPMoney > 0.0)
     {
      double totalNet = GetAllSlotsNetProfit();
      if(totalNet >= g_globalTPMoney)
        {
         CloseAllSlotsPositions("达到全局总止盈目标");
         return;
        }
     }

   // 单层独立止盈
   for(int i = 0; i < SLOT_COUNT; i++)
      CloseSlotIfTakeProfit(i);

   // 尝试新开仓（按槽位顺序，最多开一层）
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(ask <= 0.0)
      return;

   for(int i = 0; i < SLOT_COUNT; i++)
     {
      if(CanOpenSlot(i, ask))
        {
         OpenLongSlot(i, ask);
         break;
        }
     }
  }

//+------------------------------------------------------------------+
//| 交易事务回调：记录本 EA 的平仓成交（可用于审计）                   |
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
   string comment    = HistoryDealGetString(trans.deal, DEAL_COMMENT);

   string dir = "UNKNOWN";
   if(deal_type == DEAL_TYPE_BUY)
      dir = "BUY";
   else if(deal_type == DEAL_TYPE_SELL)
      dir = "SELL";

   string msg = StringFormat(
      "成交记录 | Ticket:%I64d 符号:%s 方向:%s 手数:%.2f 价格:%.2f 净盈亏:%.2f 佣金:%.2f 掉期:%.2f 注释:%s",
      ticket,
      _Symbol,
      dir,
      volume,
      price,
      net,
      commission,
      swap,
      comment
   );
   PL_Info(msg);
  }

//+------------------------------------------------------------------+
//| 图表事件：处理弹窗中「确定」按钮点击                               |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long& lparam, const double& dparam, const string& sparam)
  {
   if(id != CHARTEVENT_OBJECT_CLICK)
      return;
   if(sparam != PREFIX_DLG "BtnOK")
      return;

   ObjectSetInteger(0, PREFIX_DLG "BtnOK", OBJPROP_STATE, false);
   ChartRedraw(0);

   TryAcceptDialogParams();
  }

//+------------------------------------------------------------------+
