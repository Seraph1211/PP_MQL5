//+------------------------------------------------------------------+
//|                                                     Defines.mqh  |
//|        EA No.4 v2 — 常量定义、宏、颜色与尺寸配置                   |
//|        用途：集中管理所有常量，便于统一调整和维护                    |
//|        本文件不依赖任何其他模块，应最先被包含                       |
//+------------------------------------------------------------------+
#property strict

//========================================================
// 一、槽位系统常量
//========================================================

// 最大槽位数量（三层加仓：槽位1/2/3）
#define SLOT_COUNT          3

// 槽位订单注释前缀
// v2 使用 "EA4v2_S" 以区别 v1 的 "EA4_S"，避免持仓冲突
#define EA4V2_SLOT_PREFIX   "EA4v2_S"

//========================================================
// 二、面板对象名前缀
// 所有面板 UI 对象均以此为前缀，便于统一创建/删除/查找
//========================================================
#define PANEL_PREFIX        "EA4v2_P_"

//========================================================
// 三、面板视觉主题配置
// 采用深色主题，减少对图表的视觉干扰
//========================================================

//--- 背景与框架
#define PANEL_BG_COLOR           C'32,34,42'      // 主体背景：深蓝灰
#define PANEL_HEADER_COLOR       C'45,110,185'    // 标题栏：沉稳蓝
#define PANEL_BORDER_COLOR       C'60,65,80'      // 边框线颜色

//--- 文字颜色
#define PANEL_TITLE_COLOR        clrWhite          // 标题文字：白色
#define PANEL_LABEL_COLOR        C'180,185,200'   // 标签文字：浅灰
#define PANEL_STATUS_COLOR       C'100,220,120'   // 正常状态文字：绿色
#define PANEL_STATUS_WARN_COLOR  C'220,180,50'    // 警告状态文字：橙黄
#define PANEL_STATUS_ERR_COLOR   C'220,60,60'     // 错误状态文字：红色
#define PANEL_PROFIT_NEG_COLOR   C'220,80,80'     // 负盈亏文字：红色

//--- 编辑框
#define PANEL_EDIT_BG            C'50,52,65'      // 编辑框背景
#define PANEL_EDIT_TEXT          clrWhite           // 编辑框文字
#define PANEL_EDIT_BORDER        C'70,75,90'      // 编辑框边框

//--- 按钮
#define PANEL_BTN_APPLY_COLOR    C'40,160,80'     // 应用按钮：绿色
#define PANEL_BTN_MIN_COLOR      C'130,130,145'   // 最小化按钮：灰色
#define PANEL_BTN_ENABLE_ON      C'40,160,80'     // 启用状态：绿色
#define PANEL_BTN_ENABLE_OFF     C'100,100,110'   // 关闭状态：灰色
#define PANEL_BTN_TEXT_COLOR     clrWhite           // 按钮文字：白色

//========================================================
// 四、面板尺寸配置（单位：像素）
// 注意：中文字符比英文宽约 1.5-2 倍，需预留充足空间
//========================================================
#define PANEL_WIDTH              470    // 面板总宽度（加宽以适配中文标签）
#define PANEL_HEADER_HEIGHT      42     // 标题栏高度（需容纳中文字号10）
#define PANEL_ROW_HEIGHT         36     // 每行高度（编辑框28px + 8px行间距）
#define PANEL_LABEL_WIDTH        245    // 标签显示宽度（中文标签需更多空间）
#define PANEL_EDIT_WIDTH         160    // 编辑框宽度
#define PANEL_EDIT_HEIGHT        28     // 编辑框高度（需容纳中文字号9）
#define PANEL_PADDING            14     // 内边距
#define PANEL_SECTION_GAP        12     // 分区间距

//========================================================
// 五、面板默认初始位置
//========================================================
#define PANEL_DEFAULT_X          20     // 面板初始 X 坐标
#define PANEL_DEFAULT_Y          30     // 面板初始 Y 坐标

//========================================================
// 六、面板状态刷新间隔
//========================================================
#define PANEL_STATUS_UPDATE_MS   1000   // 面板状态刷新间隔（毫秒）

//========================================================
// 七、面板固定对象名称（非动态生成的）
// 动态对象名（如槽位编辑框）通过 PanelSlotName() 函数生成
//========================================================

//--- 标题栏
#define PN_HEADER_BG        PANEL_PREFIX "HeaderBG"       // 标题栏背景矩形
#define PN_HEADER_TEXT      PANEL_PREFIX "HeaderText"      // 标题文字
#define PN_BTN_MINIMIZE     PANEL_PREFIX "BtnMin"          // 最小化/展开按钮

//--- 主体背景
#define PN_BODY_BG          PANEL_PREFIX "BodyBG"          // 主体区域背景矩形

//--- 全局参数编辑框
#define PN_LBL_GLOBAL_TP    PANEL_PREFIX "LblGlobalTP"     // 全局止盈标签
#define PN_EDIT_GLOBAL_TP   PANEL_PREFIX "EditGlobalTP"    // 全局止盈编辑框
#define PN_LBL_COOLDOWN     PANEL_PREFIX "LblCooldown"     // 冷却时间标签
#define PN_EDIT_COOLDOWN    PANEL_PREFIX "EditCooldown"    // 冷却时间编辑框

//--- 状态显示行
#define PN_STATUS_LINE1     PANEL_PREFIX "StatusLine1"     // 状态行1：运行状态+价格
#define PN_STATUS_LINE2     PANEL_PREFIX "StatusLine2"     // 状态行2：各槽位简况
#define PN_STATUS_LINE3     PANEL_PREFIX "StatusLine3"     // 状态行3：总浮盈亏

//--- 应用按钮
#define PN_BTN_APPLY        PANEL_PREFIX "BtnApply"        // 应用参数按钮

//========================================================
// 八、面板字体配置
//========================================================
#define PANEL_FONT          "Arial"
#define PANEL_FONT_BOLD     "Arial Bold"
#define PANEL_FONT_SIZE     9      // 普通文字字号
#define PANEL_TITLE_SIZE    10     // 标题字号
#define PANEL_STATUS_SIZE   8      // 状态行字号

//+------------------------------------------------------------------+
