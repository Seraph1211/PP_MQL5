//+------------------------------------------------------------------+
//|                                                     PanelUI.mqh  |
//|        EA No.4 v2 — 悬浮面板 UI 模块                              |
//|        职责：创建/销毁/拖动/参数读写/实时状态显示                   |
//|        特性：                                                      |
//|          - 常驻图表：启动后面板不消失，始终可见                     |
//|          - 可拖动：通过标题栏拖动面板到任意位置                     |
//|          - 运行时参数修改：编辑参数后点击"应用"即时生效             |
//|          - 最小化/展开：点击标题栏按钮折叠面板                      |
//|          - 实时状态：持续显示价格、持仓、盈亏信息                   |
//|        依赖：Defines.mqh, Globals.mqh, SlotManager.mqh,            |
//|              Heartbeat.mqh, PLogger.mqh                            |
//+------------------------------------------------------------------+
#property strict

//========================================================
// 一、辅助函数：对象名称生成
//========================================================

//+------------------------------------------------------------------+
//| 生成槽位相关 UI 对象名称                                           |
//| 例: PanelSlotName(0, "EditEntry") -> "EA4v2_P_S1_EditEntry"       |
//| 参数: slotIdx - 槽位索引(0/1/2)  suffix - 后缀标识               |
//+------------------------------------------------------------------+
string PanelSlotName(int slotIdx, string suffix)
  {
   return PANEL_PREFIX + "S" + IntegerToString(slotIdx + 1) + "_" + suffix;
  }

//========================================================
// 二、辅助函数：图表对象创建
// 以下函数封装了常用对象的创建逻辑，减少重复代码
//========================================================

//+------------------------------------------------------------------+
//| 创建矩形标签（用于背景、分隔区域等）                               |
//| 参数: name - 对象名  bgClr - 背景色  borderClr - 边框色           |
//+------------------------------------------------------------------+
void PanelCreateRect(const string name, const color bgClr, const color borderClr)
  {
   ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bgClr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, borderClr);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
  }

//+------------------------------------------------------------------+
//| 创建文本标签                                                       |
//| 参数: name - 对象名  text - 显示文本  clr - 文字颜色               |
//|       fontSize - 字号                                              |
//+------------------------------------------------------------------+
void PanelCreateLabel(const string name, const string text,
                      const color clr, const int fontSize)
  {
   ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetString(0, name, OBJPROP_FONT, PANEL_FONT);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
  }

//+------------------------------------------------------------------+
//| 创建编辑框（用于参数输入）                                         |
//| 默认右对齐、可编辑、深色主题                                       |
//| 参数: name - 对象名  text - 初始文本                               |
//+------------------------------------------------------------------+
void PanelCreateEdit(const string name, const string text)
  {
   ObjectCreate(0, name, OBJ_EDIT, 0, 0, 0);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, PANEL_EDIT_BG);
   ObjectSetInteger(0, name, OBJPROP_COLOR, PANEL_EDIT_TEXT);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, PANEL_EDIT_BORDER);
   ObjectSetString(0, name, OBJPROP_FONT, PANEL_FONT);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, PANEL_FONT_SIZE);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_ALIGN, ALIGN_RIGHT);
   ObjectSetInteger(0, name, OBJPROP_READONLY, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
  }

//+------------------------------------------------------------------+
//| 创建按钮                                                           |
//| 参数: name - 对象名  text - 按钮文字  bgClr - 背景色              |
//|       w - 宽度  h - 高度                                           |
//+------------------------------------------------------------------+
void PanelCreateButton(const string name, const string text,
                       const color bgClr, const int w, const int h)
  {
   ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bgClr);
   ObjectSetInteger(0, name, OBJPROP_COLOR, PANEL_BTN_TEXT_COLOR);
   ObjectSetString(0, name, OBJPROP_FONT, PANEL_FONT);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, PANEL_FONT_SIZE);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
  }

//========================================================
// 三、辅助函数：对象属性操作
//========================================================

//+------------------------------------------------------------------+
//| 设置对象位置                                                       |
//+------------------------------------------------------------------+
void PanelSetPos(const string name, const int x, const int y)
  {
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
  }

//+------------------------------------------------------------------+
//| 设置对象尺寸                                                       |
//+------------------------------------------------------------------+
void PanelSetSize(const string name, const int w, const int h)
  {
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
  }

//+------------------------------------------------------------------+
//| 显示/隐藏对象                                                      |
//| show=true 在所有时间周期显示, show=false 在所有周期隐藏            |
//+------------------------------------------------------------------+
void PanelShowObj(const string name, const bool show)
  {
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES,
                    show ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
  }

//========================================================
// 四、面板核心功能
//========================================================

//+------------------------------------------------------------------+
//| 创建面板所有 UI 对象                                               |
//| 在 OnInit 中调用，构建完整的参数设置面板                           |
//| 面板结构：                                                         |
//|   [标题栏] EA No.4 v2 参数面板  [-]                               |
//|   [槽位1] 开仓价 / 手数 / 止盈                                    |
//|   [槽位2] 启用切换 + 开仓价 / 手数 / 止盈                         |
//|   [槽位3] 启用切换 + 开仓价 / 手数 / 止盈                         |
//|   [全局] 全局止盈 / 冷却时间                                      |
//|   [状态] 运行状态 / 各槽位 / 总盈亏                                |
//|   [应用参数] 按钮                                                  |
//+------------------------------------------------------------------+
void PanelCreate()
  {
   //--- 启用鼠标移动事件，用于检测拖动操作
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
   PL_Debug("面板创建: 已启用图表鼠标移动事件");

   //--- 1. 标题栏
   PanelCreateRect(PN_HEADER_BG, PANEL_HEADER_COLOR, PANEL_HEADER_COLOR);
   PanelCreateLabel(PN_HEADER_TEXT, "EA No.4 v2 参数面板",
                    PANEL_TITLE_COLOR, PANEL_TITLE_SIZE);
   // 最小化按钮：文字用短横线表示"可折叠"，高度 = 标题栏 - 6
   PanelCreateButton(PN_BTN_MINIMIZE, "-",
                     PANEL_BTN_MIN_COLOR, 28, PANEL_HEADER_HEIGHT - 6);

   //--- 2. 主体背景
   PanelCreateRect(PN_BODY_BG, PANEL_BG_COLOR, PANEL_BORDER_COLOR);

   //--- 3. 各槽位 UI 元素
   string currency = AccountInfoString(ACCOUNT_CURRENCY);

   for(int s = 0; s < SLOT_COUNT; s++)
     {
      int sn = s + 1;   // 显示用编号 1/2/3

      // 分区标题（直接使用中文字符，避免转义问题）
      string titleText;
      if(s == 0)
         titleText = StringFormat("● 槽位%d（必配）", sn);
      else
         titleText = StringFormat("● 槽位%d（可选）", sn);

      PanelCreateLabel(PanelSlotName(s, "Title"), titleText,
                       PANEL_TITLE_COLOR, PANEL_FONT_SIZE);

      // 槽位2/3 的启用切换按钮（槽位1 强制启用，无按钮）
      if(s > 0)
        {
         PanelCreateButton(PanelSlotName(s, "BtnEnable"),
                           "启用", PANEL_BTN_ENABLE_ON, 55, 30);
         // 初始状态为按下（启用）
         ObjectSetInteger(0, PanelSlotName(s, "BtnEnable"), OBJPROP_STATE, true);
        }

      // 开仓触发价
      PanelCreateLabel(PanelSlotName(s, "LblEntry"), "开仓触发价:",
                       PANEL_LABEL_COLOR, PANEL_FONT_SIZE);
      double defEntry = (s == 0) ? 5100.0 : (s == 1) ? 5000.0 : 4900.0;
      PanelCreateEdit(PanelSlotName(s, "EditEntry"), DoubleToString(defEntry, 2));

      // 手数
      PanelCreateLabel(PanelSlotName(s, "LblLots"), "手数:",
                       PANEL_LABEL_COLOR, PANEL_FONT_SIZE);
      double defLots = (s == 0) ? 0.10 : (s == 1) ? 0.15 : 0.20;
      PanelCreateEdit(PanelSlotName(s, "EditLots"), DoubleToString(defLots, 2));

      // 止盈金额
      string tpLabel = "止盈金额(" + currency + "):";
      PanelCreateLabel(PanelSlotName(s, "LblTP"), tpLabel,
                       PANEL_LABEL_COLOR, PANEL_FONT_SIZE);
      double defTP = (s == 0) ? 100.0 : (s == 1) ? 120.0 : 150.0;
      PanelCreateEdit(PanelSlotName(s, "EditTP"), DoubleToString(defTP, 2));
     }

   //--- 4. 全局参数（标签文字保持简洁，避免被编辑框遮盖）
   PanelCreateLabel(PN_LBL_GLOBAL_TP,
                    "全局止盈(" + currency + ",<=0关闭):",
                    PANEL_LABEL_COLOR, PANEL_FONT_SIZE);
   PanelCreateEdit(PN_EDIT_GLOBAL_TP, "0.00");

   PanelCreateLabel(PN_LBL_COOLDOWN, "冷却时间(秒):",
                    PANEL_LABEL_COLOR, PANEL_FONT_SIZE);
   PanelCreateEdit(PN_EDIT_COOLDOWN, "5");

   //--- 5. 状态显示行
   // 注意：MQL5 中 OBJ_LABEL 如果 text 为空字符串会显示默认 "Label"
   //       因此使用有实际内容的初始文字
   PanelCreateLabel(PN_STATUS_LINE1, "等待参数设置...",
                    PANEL_STATUS_WARN_COLOR, PANEL_STATUS_SIZE);
   PanelCreateLabel(PN_STATUS_LINE2, "点击「应用参数」启动交易",
                    PANEL_LABEL_COLOR, PANEL_STATUS_SIZE);
   PanelCreateLabel(PN_STATUS_LINE3, " ",
                    PANEL_LABEL_COLOR, PANEL_STATUS_SIZE);

   //--- 6. 应用参数按钮（140px 宽，34px 高，居中放置）
   PanelCreateButton(PN_BTN_APPLY, "应用参数",
                     PANEL_BTN_APPLY_COLOR, 140, 36);

   //--- 7. 计算并设置所有对象位置
   PanelReposition();

   PL_Info("悬浮面板已创建完成。请设置参数后点击「应用参数」启动交易。");
  }

//+------------------------------------------------------------------+
//| 销毁面板所有 UI 对象                                               |
//| 在 OnDeinit 中调用，清理所有以 PANEL_PREFIX 为前缀的图表对象       |
//+------------------------------------------------------------------+
void PanelDestroy()
  {
   ObjectsDeleteAll(0, PANEL_PREFIX);
   ChartRedraw(0);
   PL_Debug("面板已销毁: 所有 UI 对象已删除");
  }

//+------------------------------------------------------------------+
//| 重新计算并设置所有面板对象的位置和尺寸                             |
//| 根据当前 g_panelX, g_panelY 和 g_panelMinimized 状态计算          |
//| 调用时机：                                                         |
//|   - 面板创建后（PanelCreate 末尾）                                 |
//|   - 拖动过程中（每次鼠标移动）                                     |
//|   - 最小化/展开切换后                                              |
//+------------------------------------------------------------------+
void PanelReposition()
  {
   int x  = g_panelX;
   int y  = g_panelY;
   int lx = x + PANEL_PADDING;                           // 标签起始 X
   int ex = x + PANEL_PADDING + PANEL_LABEL_WIDTH;        // 编辑框起始 X

   //=== 标题栏定位 ===
   PanelSetPos(PN_HEADER_BG, x, y);
   PanelSetSize(PN_HEADER_BG, PANEL_WIDTH, PANEL_HEADER_HEIGHT);

   PanelSetPos(PN_HEADER_TEXT, x + 8, y + 9);

   PanelSetPos(PN_BTN_MINIMIZE, x + PANEL_WIDTH - 34, y + 3);

   y += PANEL_HEADER_HEIGHT;
   int bodyStartY = y;

   //=== 最小化状态：隐藏主体所有元素 ===
   if(g_panelMinimized)
     {
      PanelSetPos(PN_BODY_BG, x, bodyStartY);
      PanelSetSize(PN_BODY_BG, PANEL_WIDTH, 0);
      PanelShowObj(PN_BODY_BG, false);

      // 隐藏所有槽位相关对象
      for(int s = 0; s < SLOT_COUNT; s++)
        {
         PanelShowObj(PanelSlotName(s, "Title"),     false);
         if(s > 0)
            PanelShowObj(PanelSlotName(s, "BtnEnable"), false);
         PanelShowObj(PanelSlotName(s, "LblEntry"),  false);
         PanelShowObj(PanelSlotName(s, "EditEntry"), false);
         PanelShowObj(PanelSlotName(s, "LblLots"),   false);
         PanelShowObj(PanelSlotName(s, "EditLots"),  false);
         PanelShowObj(PanelSlotName(s, "LblTP"),     false);
         PanelShowObj(PanelSlotName(s, "EditTP"),    false);
        }

      // 隐藏全局参数
      PanelShowObj(PN_LBL_GLOBAL_TP,  false);
      PanelShowObj(PN_EDIT_GLOBAL_TP, false);
      PanelShowObj(PN_LBL_COOLDOWN,   false);
      PanelShowObj(PN_EDIT_COOLDOWN,  false);

      // 隐藏状态行和按钮
      PanelShowObj(PN_STATUS_LINE1, false);
      PanelShowObj(PN_STATUS_LINE2, false);
      PanelShowObj(PN_STATUS_LINE3, false);
      PanelShowObj(PN_BTN_APPLY,    false);

      ChartRedraw(0);
      return;
     }

   //=== 展开状态：显示并定位所有主体元素 ===
   PanelShowObj(PN_BODY_BG, true);

   y += PANEL_SECTION_GAP;

   //--- 遍历每个槽位，设置其所有子元素的位置
   for(int s = 0; s < SLOT_COUNT; s++)
     {
      // 分区标题行（标签垂直居中于 36px 行高）
      PanelShowObj(PanelSlotName(s, "Title"), true);
      PanelSetPos(PanelSlotName(s, "Title"), lx, y + 10);

      // 启用切换按钮（仅槽位2/3，24px 按钮居中于 36px 行高）
      if(s > 0)
        {
         PanelShowObj(PanelSlotName(s, "BtnEnable"), true);
         PanelSetPos(PanelSlotName(s, "BtnEnable"),
                     ex + PANEL_EDIT_WIDTH - 55, y + 6);
        }
      y += PANEL_ROW_HEIGHT;

      // 开仓触发价行（28px 编辑框居中于 36px 行高，偏移4px）
      PanelShowObj(PanelSlotName(s, "LblEntry"), true);
      PanelSetPos(PanelSlotName(s, "LblEntry"), lx + 10, y + 10);
      PanelShowObj(PanelSlotName(s, "EditEntry"), true);
      PanelSetPos(PanelSlotName(s, "EditEntry"), ex, y + 4);
      PanelSetSize(PanelSlotName(s, "EditEntry"), PANEL_EDIT_WIDTH, PANEL_EDIT_HEIGHT);
      y += PANEL_ROW_HEIGHT;

      // 手数行
      PanelShowObj(PanelSlotName(s, "LblLots"), true);
      PanelSetPos(PanelSlotName(s, "LblLots"), lx + 10, y + 10);
      PanelShowObj(PanelSlotName(s, "EditLots"), true);
      PanelSetPos(PanelSlotName(s, "EditLots"), ex, y + 4);
      PanelSetSize(PanelSlotName(s, "EditLots"), PANEL_EDIT_WIDTH, PANEL_EDIT_HEIGHT);
      y += PANEL_ROW_HEIGHT;

      // 止盈金额行
      PanelShowObj(PanelSlotName(s, "LblTP"), true);
      PanelSetPos(PanelSlotName(s, "LblTP"), lx + 10, y + 10);
      PanelShowObj(PanelSlotName(s, "EditTP"), true);
      PanelSetPos(PanelSlotName(s, "EditTP"), ex, y + 4);
      PanelSetSize(PanelSlotName(s, "EditTP"), PANEL_EDIT_WIDTH, PANEL_EDIT_HEIGHT);
      y += PANEL_ROW_HEIGHT;

      // 槽位间间隔
      y += PANEL_SECTION_GAP / 2;
     }

   y += PANEL_SECTION_GAP / 2;

   //--- 全局止盈行（标签 y+10 与编辑框 y+4 在 36px 行高内居中）
   PanelShowObj(PN_LBL_GLOBAL_TP, true);
   PanelSetPos(PN_LBL_GLOBAL_TP, lx, y + 10);
   PanelShowObj(PN_EDIT_GLOBAL_TP, true);
   PanelSetPos(PN_EDIT_GLOBAL_TP, ex, y + 4);
   PanelSetSize(PN_EDIT_GLOBAL_TP, PANEL_EDIT_WIDTH, PANEL_EDIT_HEIGHT);
   y += PANEL_ROW_HEIGHT;

   //--- 冷却时间行
   PanelShowObj(PN_LBL_COOLDOWN, true);
   PanelSetPos(PN_LBL_COOLDOWN, lx, y + 10);
   PanelShowObj(PN_EDIT_COOLDOWN, true);
   PanelSetPos(PN_EDIT_COOLDOWN, ex, y + 4);
   PanelSetSize(PN_EDIT_COOLDOWN, PANEL_EDIT_WIDTH, PANEL_EDIT_HEIGHT);
   y += PANEL_ROW_HEIGHT;

   y += PANEL_SECTION_GAP;

   //--- 状态显示区（3行，每行 22px 间距，字号8）
   PanelShowObj(PN_STATUS_LINE1, true);
   PanelSetPos(PN_STATUS_LINE1, lx, y);
   y += 22;

   PanelShowObj(PN_STATUS_LINE2, true);
   PanelSetPos(PN_STATUS_LINE2, lx, y);
   y += 22;

   PanelShowObj(PN_STATUS_LINE3, true);
   PanelSetPos(PN_STATUS_LINE3, lx, y);
   y += 22;

   y += PANEL_SECTION_GAP;

   //--- 应用参数按钮（水平居中于面板，34px 高）
   PanelShowObj(PN_BTN_APPLY, true);
   int btnX = x + (PANEL_WIDTH - 140) / 2;
   PanelSetPos(PN_BTN_APPLY, btnX, y);
   y += 38;

   y += PANEL_PADDING / 2;

   //--- 设置主体背景尺寸（覆盖从标题栏下方到底部的全部区域）
   g_panelBodyHeight = y - bodyStartY;
   PanelSetPos(PN_BODY_BG, x, bodyStartY);
   PanelSetSize(PN_BODY_BG, PANEL_WIDTH, g_panelBodyHeight);

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| 判断鼠标坐标是否在标题栏区域内                                     |
//| 标题栏是面板的拖动把手区域（不含最小化按钮的右侧区域）             |
//| 参数: mx,my - 鼠标屏幕坐标                                        |
//| 返回: true=在标题栏区域内                                          |
//+------------------------------------------------------------------+
bool PanelIsInHeaderArea(const int mx, const int my)
  {
   return (mx >= g_panelX &&
           mx <= g_panelX + PANEL_WIDTH - 35 &&
           my >= g_panelY &&
           my <= g_panelY + PANEL_HEADER_HEIGHT);
  }

//+------------------------------------------------------------------+
//| 更新面板状态显示区                                                 |
//| 实时刷新：运行状态、价格、各槽位持仓概况、总浮盈亏                 |
//| 调用时机：OnTick 中节流调用（每 PANEL_STATUS_UPDATE_MS 毫秒）      |
//+------------------------------------------------------------------+
void PanelUpdateStatus()
  {
   // 最小化时无需更新不可见的状态行
   if(g_panelMinimized)
      return;

   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   //--- 状态行1：运行状态 + 实时价格
   string statusWord = g_paramsApplied ? "运行中" : "等待参数";
   string line1 = StringFormat("%s | Ask:%.2f  Bid:%.2f", statusWord, ask, bid);
   ObjectSetString(0, PN_STATUS_LINE1, OBJPROP_TEXT, line1);
   ObjectSetInteger(0, PN_STATUS_LINE1, OBJPROP_COLOR,
                    g_paramsApplied ? PANEL_STATUS_COLOR : PANEL_STATUS_WARN_COLOR);

   //--- 状态行2：各槽位简要状态
   string line2 = "";
   for(int i = 0; i < SLOT_COUNT; i++)
     {
      ulong ticket = 0;
      bool  hasPos = HasSlotPosition(i, ticket);
      string st;

      if(!g_slots[i].enabled)
         st = "关";
      else if(hasPos)
        {
         double net = GetSlotNetProfit(i);
         st = StringFormat("%.1f", net);
        }
      else
         st = "待";

      if(i > 0)
         line2 += "  ";
      line2 += StringFormat("S%d:%s", i + 1, st);
     }
   ObjectSetString(0, PN_STATUS_LINE2, OBJPROP_TEXT, line2);

   //--- 状态行3：总浮盈亏 + 全局止盈目标
   double totalNet = GetAllSlotsNetProfit();
   string tpInfo = (g_globalTPMoney > 0.0) ?
                   StringFormat(" | 全局TP:%.0f", g_globalTPMoney) : "";
   string line3 = StringFormat("总浮盈亏: %.2f %s%s", totalNet, currency, tpInfo);
   ObjectSetString(0, PN_STATUS_LINE3, OBJPROP_TEXT, line3);
   ObjectSetInteger(0, PN_STATUS_LINE3, OBJPROP_COLOR,
                    totalNet >= 0.0 ? PANEL_STATUS_COLOR : PANEL_PROFIT_NEG_COLOR);

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| 从面板编辑框读取参数并应用                                         |
//| 完整流程：                                                         |
//|   1. 保存当前参数（用于回滚和变更日志）                            |
//|   2. 读取所有编辑框和按钮状态                                      |
//|   3. 调用 InitSlots() 进行校验                                     |
//|   4. 校验失败 -> 回滚到原参数                                      |
//|   5. 校验成功 -> 应用新参数，记录变更日志                           |
//| 返回: true=应用成功, false=校验失败（已回滚）                      |
//+------------------------------------------------------------------+
bool PanelReadAndApplyParams()
  {
   PL_Info("【应用参数】开始读取面板参数...");

   //--- 1. 保存变更前的完整配置（用于回滚和变更日志）
   SlotConfig prevSlots[SLOT_COUNT];
   for(int i = 0; i < SLOT_COUNT; i++)
      prevSlots[i] = g_slots[i];
   double prevGlobalTP  = g_globalTPMoney;
   int    prevCooldown  = g_openCooldownSec;
   bool   prevValid     = g_paramsValid;

   //--- 2. 从面板读取所有槽位参数
   for(int s = 0; s < SLOT_COUNT; s++)
     {
      // 读取启用状态（槽位1 强制启用）
      if(s == 0)
        {
         g_slots[s].enabled = true;
        }
      else
        {
         bool btnState = (bool)ObjectGetInteger(0,
                            PanelSlotName(s, "BtnEnable"), OBJPROP_STATE);
         g_slots[s].enabled = btnState;
        }

      // 读取开仓触发价
      string sEntry = ObjectGetString(0,
                         PanelSlotName(s, "EditEntry"), OBJPROP_TEXT);
      g_slots[s].entryPrice = StringToDouble(sEntry);

      // 读取手数
      string sLots = ObjectGetString(0,
                        PanelSlotName(s, "EditLots"), OBJPROP_TEXT);
      g_slots[s].lots = StringToDouble(sLots);

      // 读取止盈金额
      string sTP = ObjectGetString(0,
                      PanelSlotName(s, "EditTP"), OBJPROP_TEXT);
      g_slots[s].tpMoney = StringToDouble(sTP);

      PL_Debug(StringFormat("  面板读取 | 槽位:%d 启用:%s Entry:%.2f Lots:%.2f TP:%.2f",
                            s + 1,
                            g_slots[s].enabled ? "是" : "否",
                            g_slots[s].entryPrice,
                            g_slots[s].lots,
                            g_slots[s].tpMoney));
     }

   //--- 读取全局止盈金额
   string sGlobalTP = ObjectGetString(0, PN_EDIT_GLOBAL_TP, OBJPROP_TEXT);
   g_globalTPMoney = StringToDouble(sGlobalTP);

   //--- 读取冷却时间
   string sCooldown = ObjectGetString(0, PN_EDIT_COOLDOWN, OBJPROP_TEXT);
   int cooldown = (int)StringToInteger(sCooldown);
   if(cooldown <= 0)
     {
      PL_Warn("【参数校验】冷却时间无效（<= 0），使用默认值 5 秒");
      g_openCooldownSec = 5;
      ObjectSetString(0, PN_EDIT_COOLDOWN, OBJPROP_TEXT, "5");
     }
   else
     {
      g_openCooldownSec = cooldown;
     }

   //--- 3. 执行槽位初始化与校验
   InitSlots();

   //--- 4. 同步启用按钮的视觉状态（InitSlots 可能自动禁用了某些槽位）
   for(int s = 1; s < SLOT_COUNT; s++)
     {
      string btnName = PanelSlotName(s, "BtnEnable");
      ObjectSetInteger(0, btnName, OBJPROP_STATE, g_slots[s].enabled);
      if(g_slots[s].enabled)
        {
         ObjectSetString(0, btnName, OBJPROP_TEXT, "启用");
         ObjectSetInteger(0, btnName, OBJPROP_BGCOLOR, PANEL_BTN_ENABLE_ON);
        }
      else
        {
         ObjectSetString(0, btnName, OBJPROP_TEXT, "关闭");
         ObjectSetInteger(0, btnName, OBJPROP_BGCOLOR, PANEL_BTN_ENABLE_OFF);
        }
     }

   //--- 5. 校验结果处理
   if(!g_paramsValid)
     {
      PL_Error("【应用参数失败】参数校验未通过，已回滚到之前的参数。请检查槽位1的配置。");

      // 回滚到之前的参数
      for(int i = 0; i < SLOT_COUNT; i++)
         g_slots[i] = prevSlots[i];
      g_globalTPMoney   = prevGlobalTP;
      g_openCooldownSec = prevCooldown;
      g_paramsValid     = prevValid;

      // 在状态栏显示错误信息
      ObjectSetString(0, PN_STATUS_LINE1, OBJPROP_TEXT,
                      "参数无效! 请检查槽位1");
      ObjectSetInteger(0, PN_STATUS_LINE1, OBJPROP_COLOR, PANEL_STATUS_ERR_COLOR);
      ChartRedraw(0);
      return false;
     }

   //--- 6. 成功：记录参数变更日志（仅在非首次应用时对比）
   if(g_paramsApplied)
      LogParamChange(prevSlots, prevGlobalTP, prevCooldown);

   g_paramsApplied = true;

   PL_Info("【应用参数成功】参数已生效，EA 开始/继续运行交易逻辑。");

   // 立即更新面板状态显示
   PanelUpdateStatus();

   return true;
  }

//+------------------------------------------------------------------+
//| 切换面板最小化/展开状态                                            |
//+------------------------------------------------------------------+
void PanelToggleMinimize()
  {
   g_panelMinimized = !g_panelMinimized;

   // 更新最小化按钮的文字（- = 可最小化, + = 可展开）
   ObjectSetString(0, PN_BTN_MINIMIZE, OBJPROP_TEXT,
                   g_panelMinimized ? "+" : "-");

   // 重新布局
   PanelReposition();

   PL_Debug(StringFormat("面板: %s", g_panelMinimized ? "已最小化" : "已展开"));
  }

//+------------------------------------------------------------------+
//| 处理启用切换按钮的点击                                             |
//| MQL5 的 OBJ_BUTTON 在点击后自动切换 OBJPROP_STATE                 |
//| 此函数读取新状态并更新按钮的文字和颜色                             |
//| 参数: slotIdx - 槽位索引（1 或 2，对应槽位2/3）                   |
//+------------------------------------------------------------------+
void PanelHandleEnableToggle(const int slotIdx)
  {
   string btnName = PanelSlotName(slotIdx, "BtnEnable");
   bool pressed = (bool)ObjectGetInteger(0, btnName, OBJPROP_STATE);

   if(pressed)
     {
      // 切换到启用状态
      ObjectSetString(0, btnName, OBJPROP_TEXT, "启用");
      ObjectSetInteger(0, btnName, OBJPROP_BGCOLOR, PANEL_BTN_ENABLE_ON);
     }
   else
     {
      // 切换到关闭状态
      ObjectSetString(0, btnName, OBJPROP_TEXT, "关闭");
      ObjectSetInteger(0, btnName, OBJPROP_BGCOLOR, PANEL_BTN_ENABLE_OFF);
     }

   ChartRedraw(0);
   PL_Debug(StringFormat("面板: 槽位%d 启用切换 -> %s（需点击「应用参数」生效）",
            slotIdx + 1, pressed ? "启用" : "关闭"));
  }

//========================================================
// 五、事件处理入口
//========================================================

//+------------------------------------------------------------------+
//| 面板事件总入口                                                     |
//| 由主文件的 OnChartEvent 调用，统一分发面板相关事件                  |
//| 处理三类事件：                                                     |
//|   1. CHARTEVENT_MOUSE_MOVE  — 面板拖动                            |
//|   2. CHARTEVENT_OBJECT_CLICK — 按钮点击                           |
//|   3. 其他事件 — 忽略                                              |
//+------------------------------------------------------------------+
void PanelHandleChartEvent(const int id, const long &lparam,
                           const double &dparam, const string &sparam)
  {
   //=== 事件类型1：鼠标移动（拖动处理）===
   if(id == CHARTEVENT_MOUSE_MOVE)
     {
      int  mx    = (int)lparam;                      // 鼠标 X
      int  my    = (int)dparam;                      // 鼠标 Y
      int  flags = (int)StringToInteger(sparam);     // 鼠标按键状态位图
      bool leftDown = (flags & 1) != 0;              // bit0 = 左键按下

      //--- 开始拖动：左键按下 + 在标题栏区域 + 当前未在拖动
      if(leftDown && !g_dragging && PanelIsInHeaderArea(mx, my))
        {
         g_dragging    = true;
         g_dragOffsetX = mx - g_panelX;
         g_dragOffsetY = my - g_panelY;

         // 禁用图表默认的鼠标滚动，防止拖动面板时图表跟着移动
         ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
        }

      //--- 拖动中：更新面板位置
      if(g_dragging && leftDown)
        {
         g_panelX = mx - g_dragOffsetX;
         g_panelY = my - g_dragOffsetY;

         // 限制面板不超出图表左上边界
         if(g_panelX < 0) g_panelX = 0;
         if(g_panelY < 0) g_panelY = 0;

         PanelReposition();
        }

      //--- 释放左键：结束拖动
      if(!leftDown && g_dragging)
        {
         g_dragging = false;

         // 恢复图表鼠标滚动
         ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
        }

      return;
     }

   //=== 事件类型2：对象点击（按钮处理）===
   if(id == CHARTEVENT_OBJECT_CLICK)
     {
      //--- 最小化/展开按钮
      if(sparam == PN_BTN_MINIMIZE)
        {
         // 重置按钮状态（使其表现为瞬时按钮而非切换按钮）
         ObjectSetInteger(0, PN_BTN_MINIMIZE, OBJPROP_STATE, false);
         PanelToggleMinimize();
         return;
        }

      //--- 应用参数按钮
      if(sparam == PN_BTN_APPLY)
        {
         // 重置按钮状态
         ObjectSetInteger(0, PN_BTN_APPLY, OBJPROP_STATE, false);
         PanelReadAndApplyParams();
         return;
        }

      //--- 槽位2 启用切换
      if(sparam == PanelSlotName(1, "BtnEnable"))
        {
         PanelHandleEnableToggle(1);
         return;
        }

      //--- 槽位3 启用切换
      if(sparam == PanelSlotName(2, "BtnEnable"))
        {
         PanelHandleEnableToggle(2);
         return;
        }
     }
  }

//+------------------------------------------------------------------+
