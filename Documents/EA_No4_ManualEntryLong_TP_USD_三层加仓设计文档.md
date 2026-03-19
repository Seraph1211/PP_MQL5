## EA No.4 手动多单分层加仓 EA 设计文档

### 1. 设计背景与目标

在现有 `EA_ManualEntryLong_TP_USD.mq5`（以下简称 **No.3 EA**）基础上，新增一个优化版本 **No.4 EA**，实现：

- **只做多**，方向与 No.3 保持一致。
- **最多允许 3 笔多单同时持有**，每一笔多单（称为“层 / 槽位”，Slot1/2/3）都可以**独立设置**：
  - 开仓触发价（Ask 触发）
  - 开仓手数
  - 止盈金额（账户货币，如 USD）
- 核心用途：当上一层单子被套（浮亏）时，按预设价格再开下一层多单，实现**分层加仓摊成本**：
  - 第 1 笔单被套 → 在更低价位开第 2 笔；
  - 第 2 笔单被套 → 再在更低价位开第 3 笔。

No.4 EA 不再只支持“一次性单一计划”，而是支持**最多三层、各自独立配置的加仓计划**，但仍保持逻辑简单、透明，方便手动干预与风险控制。

---

### 2. 参数与配置设计

#### 2.1 全局输入参数

建议新增一个独立的 EA 文件，例如：`EA_ManualEntryLong_TP_USD_No4.mq5`，输入参数结构如下：

- **基础参数**
  - `InpMagic`（int）：EA 魔术号，用于标记由本 EA 开的持仓（与 No.3 一致，但编号可区分）。

- **分层开仓配置（最多 3 层）**

每一层都有一组参数，形式相同，其中：

- **第一层（Slot1）为必配层**：必须启用且参数有效，否则 EA 不开任何仓位。
- **第二、第三层（Slot2/Slot3）为可选层**：可以启用也可以关闭；关闭时 EA 只按已启用的层执行策略。

1. **Slot 1（第一层单）**
   - `InpSlot1_Enable`（bool）：是否启用第一层计划（默认 true）。
   - `InpSlot1_EntryPrice`（double）：第一层开仓触发价（Ask 价格小于等于该价时触发）。
   - `InpSlot1_Lots`（double）：第一层开仓手数。
   - `InpSlot1_TP_Money`（double）：第一层止盈金额（以账户货币计）。

2. **Slot 2（第二层单）**
   - `InpSlot2_Enable`（bool）：是否启用第二层计划（默认 true）。
   - `InpSlot2_EntryPrice`（double）：第二层开仓触发价（应小于 Slot1 的价格，建议但不强制）。
   - `InpSlot2_Lots`（double）：第二层开仓手数。
   - `InpSlot2_TP_Money`（double）：第二层止盈金额。

3. **Slot 3（第三层单）**
   - `InpSlot3_Enable`（bool）：是否启用第三层计划（默认 false 或 true，视偏好）。
   - `InpSlot3_EntryPrice`（double）：第三层开仓触发价。
   - `InpSlot3_Lots`（double）：第三层开仓手数。
   - `InpSlot3_TP_Money`（double）：第三层止盈金额。

- **运行控制参数**
  - `InpOpenCooldownSec`（int，默认 5）：开仓冷却时间，防止在极端波动时连续重复触发同一层开仓。
  - `InpHeartbeatSec`（int，默认 600）：心跳日志间隔，用于输出当前价格与持仓状态，确认 EA 正在运行。
  - `InpGlobalTP_Money`（double，默认 0，表示关闭）：**全局总止盈金额**，当所有层持仓合计净利润 ≥ 该值时，平掉所有层持仓。

> 说明：与 No.3 EA 不同，No.4 EA 建议**改为使用输入参数**而不是图表弹窗编辑框，以免 3×3=9 个字段在弹窗里过于拥挤。未来如有需要，可以再做一个 GUI 版本。

#### 2.2 内部数据结构

为了简化逻辑，内部按“3 个槽位”建模：

- `struct SlotConfig`
  - `double entryPrice;`
  - `double lots;`
  - `double tpMoney;`
  - `bool   enabled;`

- `SlotConfig g_slots[3];`  
  - 对应 Slot1/Slot2/Slot3（索引 0/1/2）。

- 槽位与实际持仓的关联方式：
  - 使用 **订单注释（Comment）** 标记槽位，例如：
    - Slot1：`"EA4_S1"`
    - Slot2：`"EA4_S2"`
    - Slot3：`"EA4_S3"`
  - 下单时将对应的注释传入 `g_trade.Buy()`。
  - 在扫描持仓/平仓逻辑中，通过：
    - `g_posInfo.Magic() == InpMagic`
    - `g_posInfo.Symbol() == _Symbol`
    - `g_posInfo.PositionType() == POSITION_TYPE_BUY`
    - `g_posInfo.Comment()` 前缀/全串匹配 `"EA4_S<i>"`  
    来识别每一层对应的持仓。

这可以保证最多每个槽位只会有一笔本 EA 的多单，且不会和其他 EA 的持仓混淆。

---

### 3. 核心交易逻辑设计

#### 3.1 总体流程概览（OnTick 主逻辑）

每个 Tick 执行顺序：

1. **前置检查**
   - 若 EA 参数未初始化或配置无效（例如 entryPrice / lots / tpMoney<=0），直接返回。
   - 若 `TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)` 为 false，则记录警告日志，不做交易。

2. **心跳日志**
   - 每 `InpHeartbeatSec` 秒输出一次当前 Ask/Bid，以及每层持仓的状态（是否有单、浮盈亏）。

3. **止盈/平仓逻辑（逐层遍历）**
   - 遍历三个槽位，对于每个槽位：
     - 若该槽位存在持仓：
       - 计算该仓位的净盈亏：`Profit + Swap + Commission`。
       - 若 `netProfit >= g_slots[i].tpMoney`，则触发**单独平仓**：
         - 调用 `PositionCloseByTicket`（或 `g_trade.PositionClose(ticket)`）。
         - 记录详细的止盈日志。

4. **开仓逻辑（按槽位次序执行）**
   - 先根据当前行情确定每一层“是否满足开仓触发条件”（详见 3.2）。
   - 按槽位顺序从 1 → 2 → 3 检查：
     - 每次 OnTick **最多只开一层的新仓**，防止在同一根 Tick 上同时开多层。
   - 对于尚未持仓且“触发条件满足”的最前一层：
     - 执行开仓函数 `OpenLongSlot(slotIndex)`：
       - 规范手数（`NormalizeLots`）
       - 下买单，附上对应的 comment，如 `"EA4_S2"`。
       - 记录一条详细日志，包含槽位编号、手数、价格、止盈金额。

5. **冷却控制**
   - 使用一个全局时间变量 `g_lastOpenTime`：
     - 若 `TimeCurrent() - g_lastOpenTime < InpOpenCooldownSec`，则本次 Tick 不再尝试任何新开仓。
     - 当成功开任何一层新单时，更新 `g_lastOpenTime = TimeCurrent()`。

#### 3.2 分层开仓条件设计

以 `ask` 为当前买价，`slot i` 表示第 i 层（1/2/3）。

**共同条件：**

1. EA 允许交易（Algo 打开、账户允许交易）。
2. 该槽位配置 `enabled == true`。
3. 槽位参数有效：`entryPrice > 0, lots > 0, tpMoney > 0`。
4. 该槽位当前**没有持仓**（通过 Magic + Comment 判断）。
5. 冷却时间已过。

**各层特定条件：**

1. **Slot 1 开仓条件（首层单）**
   - `ask <= InpSlot1_EntryPrice`
   - 满足共同条件即触发。

2. **Slot 2 开仓条件（第二层单）**
   - 已有 Slot1 持仓，且 Slot1 当前为浮亏状态：
     - `HasSlot1Position == true`
     - `Slot1NetProfit < 0`（或 Ask 明显低于 Slot1 平均价）
   - 当前第 2 层无持仓。
   - `ask <= InpSlot2_EntryPrice`

   > 解释：这样保证“只有当第一层被套”同时价格确实到达预设更低的价位时，才开第二层单。

3. **Slot 3 开仓条件（第三层单）**
   - 已有 Slot2 持仓，且 Slot2 当前为浮亏状态：
     - `HasSlot2Position == true`
     - `Slot2NetProfit < 0`
   - 当前第 3 层无持仓。
   - `ask <= InpSlot3_EntryPrice`

   > 解释：只有当第二层也被继续套牢、价格继续下探到第三层预设价位时，才开第三层。

> 可选增强：允许额外增加“与上一层入场价的相对跌幅条件”，但在首版实现中先采用“浮亏 + 绝对触发价”的组合即可，逻辑更直观。

---

### 4. 止盈与持仓管理逻辑

#### 4.1 单层独立止盈

每一层有独立的止盈金额配置 `tpMoney`，代表“**该槽位单独平仓时的目标绝对利润**”：

- 对 Slot i 的持仓，计算：

  ```mql5
  double net = Profit() + Swap() + Commission();
  if(net >= g_slots[i].tpMoney)
      // 触发止盈平仓
  ```

- 平仓后，其他层的持仓继续保留，且：
  - 该层槽位恢复为“无持仓”的状态；
  - 若之后价格再下跌并重新满足该层的开仓条件，则可以再次按该层配置开新单（即“重复使用槽位”）。

这种设计使得每一层可以看作是**一个独立的、可重复执行的加仓策略单元**。

#### 4.2 全局总止盈（平掉所有层）

除了单层独立止盈外，EA 还提供一个**全局总止盈目标**：

- 通过输入参数 `InpGlobalTP_Money`（>0 时启用）。
- 计算当前所有本 EA 持仓（所有层）的合计净利润：

  ```mql5
  double totalNet = 0.0;
  // 遍历所有 Magic=InpMagic 且 Symbol=_Symbol 的 BUY 持仓，累加 Profit+Swap+Commission
  ```

- 若 `totalNet >= InpGlobalTP_Money`：
  - 依次平掉所有由本 EA 开立的多单（所有槽位）；
  - 记录一条全局止盈日志，包含总利润与平仓的订单数量。

当全局止盈触发时，相当于“锁定当前整体收益并全部清仓”，之后若仍满足开仓条件，EA 可以重新从第一层开始开仓。

#### 4.3 多层同时存在时的交互

- 若同时存在多层持仓，例如 Slot1、Slot2 和 Slot3 都已开仓：
  - 每一层都会根据自己的 `tpMoney` 独立判断是否止盈和平仓；
  - 若配置了全局总止盈目标，则在任意时刻只要“总净利润 ≥ 全局目标”就会一次性平掉所有层。

这样可以实现典型的场景：

- 第 3 层在较低价位开仓，因反弹幅度较小，3 层单先达到自身盈利目标，被单独止盈；
- 价格继续震荡，上方的第 2 层甚至第 1 层在后续反弹中陆续达到各自 TP 而依次平仓。

#### 4.3 总体风控与人工干预

为了保持 EA 的“半自动化”特性：

- 依旧使用统一的魔术号 `InpMagic`，用户可以在终端中手动平掉某些单。
- EA 会在下一次 OnTick 时自动识别当前的持仓情况，**不会强行重新补回被用户手动平掉的槽位**，只有当价格再次满足开仓条件时才会开新单。

---

### 5. 日志与监控设计

沿用 `PLogger.mqh` 日志工具，并做针对 No.4 的增强：

1. **启动与参数日志**
   - `OnInit()` 中调用：
     - `PL_Init("EA_No4", true);`
     - `LogAccountInfo();`
   - 输出本 EA 的三层配置摘要，例如：
     - 每层的 `EntryPrice / Lots / TP_Money / Enable`。

2. **开仓日志**
   - 当某层开仓成功时，记录：

     ```text
     [EA_No4] YYYY-MM-DD HH:MM:SS [INFO] | 开仓成功 | 槽位:2 手数:0.20 入场价:2640.50 止盈金额:150.00 USD
     ```

   - 失败时记录错误详情（包含 `retcode` 与 `ResultRetcodeDescription()`）。

3. **止盈/平仓日志**
   - 单层止盈平仓时：

     ```text
     [EA_No4] ... [INFO] | 槽位:3 止盈平仓 | Ticket:123456 手数:0.30 平仓价:2620.80 净利润:180.25 USD
     ```

4. **心跳日志**
   - 周期性输出当前 Ask/Bid 以及每层状态：
     - 是否有持仓
     - 浮盈亏
     - 下一层触发价等信息。

5. **调试日志（可选）**
   - 在开发/排查阶段，可使用 `PL_Debug` 输出更详细的内部状态，例如每层的触发条件判断结果。
   - 默认情况下，`PL_MIN_LEVEL_FILE` 可以设置为 `PL_LEVEL_INFO`，避免调试日志淹没正式日志。

---

### 6. 实现细节建议

#### 6.1 槽位识别与工具函数

推荐实现以下工具函数：

- `bool HasSlotPosition(int slotIndex)`  
  - 遍历所有持仓（`PositionsTotal()`），通过 Magic + Symbol + Comment 匹配。

- `double GetSlotNetProfit(int slotIndex)`  
  - 在上述匹配到的仓位上累加 `Profit + Swap + Commission`。

- `bool OpenLongSlot(int slotIndex)`  
  - 根据 `g_slots[slotIndex]` 参数进行下单；
  - 使用固定注释 `"EA4_S1" / "EA4_S2" / "EA4_S3"`；
  - 调用 `NormalizeLots` 对手数进行规范。

- `bool CloseSlotIfTakeProfit(int slotIndex)`  
  - 若有持仓且 `netProfit >= tpMoney` 则执行平仓，并返回 true。

#### 6.2 多层顺序开仓约束

在 OnTick 中，处理逻辑类似：

```pseudo
if (canOpenSlot1)
    OpenLongSlot(1);
else if (canOpenSlot2)
    OpenLongSlot(2);
else if (canOpenSlot3)
    OpenLongSlot(3);
```

保证在同一 Tick 内**最多只开一层**，避免在价格瞬间跳空时多层同时被触发。

#### 6.3 防止多终端/重复 EA 叠加

如果用户在同一品种图表上加载了多个 No.4 EA 实例或不同周期图表上运行同一 EA，需要注意：

- 所有实例如使用同一个 `InpMagic`，会共享持仓；
- 若希望“每个图表一个独立策略”，应为每个实例设置不同的 Magic。

在文档中明确提醒用户在实盘前合理设置 Magic。

---

### 7. 风险提示与扩展方向

#### 7.1 风险提示

- 本 EA 采用**分层加仓**思路，本质上属于“加码摊成本”策略：
  - 趋势单向极端走势时（例如金价单边暴跌），多层加仓会显著放大风险。
  - 建议用户在使用前充分评估保证金占用与最大回撤。
- 每层止盈金额 `tpMoney` 建议结合手数与点值进行合理设置：
  - 例如每层期望收益覆盖该层单独的风险敞口或者总体风险的一部分。

#### 7.2 可选扩展方向

后续可以考虑在 No.4 基础上进一步扩展：

- 增加**最大浮亏限制**：若所有层合计浮亏超过某一阈值，触发紧急止损。
- 增加**时间过滤 / 交易时段**：例如只在伦敦/美盘时间允许新开仓。
- 支持**做空模式**或“多空双向模式”，通过输入参数切换。

---

### 8. 总结

No.4 EA 在 No.3 “单层手动触发多单 + 金额止盈”的基础上，引入了清晰可控的三层加仓结构：

- 每层独立配置开仓价、手数和金额止盈；
- 严格限制最多 3 笔持仓，并通过“上层浮亏 + 更低触发价”的规则控制加仓节奏；
- 使用 PLogger 记录完整的账户、开仓、止盈与心跳日志，方便实盘回溯与策略优化。

下一步可以据此文档实现 `EA_ManualEntryLong_TP_USD_No4.mq5`，并在策略测试器中验证三层加仓逻辑与日志输出是否符合预期。

