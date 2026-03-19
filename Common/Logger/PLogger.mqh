// PLogger.mqh
// 按天落盘日志工具（方案：按 EA / 按品种+EA 分文件）
// 实现严格对应《按天落盘日志工具技术文档》

#property strict

//========================================
// 配置常量（可在包含前通过 #define 覆盖）
//========================================

#ifndef PL_LOG_DIR
   // 日志目录名（相对于终端数据目录下的 Files，或公共数据目录下的 Files 根目录）
   #define PL_LOG_DIR "EA_Logs"
#endif

#ifndef PL_USE_COMMON_FILES
   // 是否使用 Common Files（true：公共数据文件夹下的 Files；false：终端 Data Folder 下的 MQL5/Files）
   #define PL_USE_COMMON_FILES false
#endif

// 日志级别
#define PL_LEVEL_DEBUG  0
#define PL_LEVEL_INFO   1
#define PL_LEVEL_WARN   2
#define PL_LEVEL_ERROR  3

// 文件粒度
#define PL_FILE_BY_EA           0   // 按 EA 分文件
#define PL_FILE_BY_SYMBOL_EA    1   // 按 品种+EA 分文件

#ifndef PL_FILE_GRANULARITY
   // 默认按 EA 分文件；如需“按品种 + EA”，在包含前定义为 PL_FILE_BY_SYMBOL_EA
   #define PL_FILE_GRANULARITY PL_FILE_BY_EA
#endif

// 最低输出级别（文件 / 专家日志）
#ifndef PL_MIN_LEVEL_FILE
   #define PL_MIN_LEVEL_FILE PL_LEVEL_DEBUG
#endif

#ifndef PL_MIN_LEVEL_EXPERT
   #define PL_MIN_LEVEL_EXPERT PL_LEVEL_DEBUG
#endif

// EA 标识 / 品种 名称最大长度（避免路径过长）
#ifndef PL_MAX_ID_LENGTH
   #define PL_MAX_ID_LENGTH 64
#endif

// 自动清理保留天数
#ifndef PL_RETAIN_DAYS
   #define PL_RETAIN_DAYS 30
#endif

//========================================
// 内部状态
//========================================

// 日志是否已初始化
static bool      g_pl_initialized        = false;
// 已清洗后的 EA 标识（用于文件名和前缀）
static string    g_pl_source_id_clean    = "";
// 是否同时输出到专家日志
static bool      g_pl_also_print         = true;
// 当前打开文件所属日期（YYYY-MM-DD）
static string    g_pl_current_date       = "";
// 当前打开文件句柄
static int       g_pl_current_handle     = -1;
// 最近一次执行清理的日期（YYYY-MM-DD），避免同日多次清理
static string    g_pl_last_cleanup_date  = "";

//========================================
// 内部工具函数
//========================================

// 将标识字符串中的非法路径字符替换为 '_' 并截断长度
string PL_SanitizeId(const string raw)
  {
   string s = raw;
   int len = StringLen(s);
   for(int i = 0; i < len; i++)
     {
      int ch = (int)StringGetCharacter(s, i);
      if(ch == '\\' || ch == '/' || ch == ':' || ch == '*' ||
         ch == '?'  || ch == 34   || ch == '<' || ch == '>' || ch == '|')
         StringSetCharacter(s, i, '_');
     }
   if(StringLen(s) > PL_MAX_ID_LENGTH)
      s = StringSubstr(s, 0, PL_MAX_ID_LENGTH);
   return s;
  }

// 获取当前服务器日期（优先 TimeTradeServer），返回日期字符串 "YYYY-MM-DD"
string PL_CurrentDateString()
  {
   datetime t = TimeTradeServer();
   if(t <= 0)
      t = TimeCurrent();

   string date_str = TimeToString(t, TIME_DATE); // 已是 YYYY.MM.DD 形式
   // 转为 YYYY-MM-DD
   string y = StringSubstr(date_str, 0, 4);
   string m = StringSubstr(date_str, 5, 2);
   string d = StringSubstr(date_str, 8, 2);
   return y + "-" + m + "-" + d;
  }

// 将 "YYYY-MM-DD" 转为当日 00:00 的 datetime
datetime PL_DateStringToDateTime(const string date_str)
  {
   if(StringLen(date_str) != 10)
      return 0;
   string ts = date_str + " 00:00";
   return StringToTime(ts);
  }

// 构造日志文件名（不含目录），根据粒度选择是否包含品种
string PL_BuildFileName(const string date_str)
  {
   string id = g_pl_source_id_clean;
   if(PL_FILE_GRANULARITY == PL_FILE_BY_SYMBOL_EA)
     {
      string sym = PL_SanitizeId(Symbol());
      return sym + "_" + id + "_" + date_str + ".log";
     }
   // 按 EA 分文件
   return id + "_" + date_str + ".log";
  }

// 返回目录前缀，如 "EA_Logs\\"，用于与文件名拼接
string PL_DirPrefix()
  {
   return PL_LOG_DIR + "\\";
  }

// 确保日志目录存在
void PL_EnsureDirectory()
  {
   int common_flag = PL_USE_COMMON_FILES ? FILE_COMMON : 0;
   FolderCreate(PL_LOG_DIR, common_flag);
  }

// 自动清理：保留最近 PL_RETAIN_DAYS 天日志
void PL_CleanupOldLogs()
  {
   string today = PL_CurrentDateString();
   // 同一天内只清理一次
   if(g_pl_last_cleanup_date == today)
      return;

   datetime today_dt = PL_DateStringToDateTime(today);
   if(today_dt == 0)
      return;

   datetime threshold = today_dt - (datetime)(PL_RETAIN_DAYS * 86400);

   int common_flag = PL_USE_COMMON_FILES ? FILE_COMMON : 0;

   string mask = PL_DirPrefix() + "*.log";
   string found = "";
   long  handle = FileFindFirst(mask, found, common_flag);
   if(handle == INVALID_HANDLE)
     {
      g_pl_last_cleanup_date = today;
      return;
     }

   while(true)
     {
      // 从文件名中解析日期：取最后一个 '_' 之后的 10 个字符，假定为 YYYY-MM-DD
      int len = StringLen(found);
      int last_underscore = -1;
      for(int i = 0; i < len; i++)
        {
         int ch = (int)StringGetCharacter(found, i);
         if(ch == '_')
            last_underscore = i;
        }

      if(last_underscore >= 0 && last_underscore + 11 <= len)
        {
         string date_part = StringSubstr(found, last_underscore + 1, 10);
         datetime file_dt = PL_DateStringToDateTime(date_part);
         if(file_dt > 0 && file_dt < threshold)
           {
            string full_name = PL_DirPrefix() + found;
            FileDelete(full_name, common_flag);
           }
        }

      if(!FileFindNext(handle, found))
         break;
     }

   FileFindClose(handle);
   g_pl_last_cleanup_date = today;
  }

// 关闭当前打开的日志文件
void PL_CloseCurrentFile()
  {
   if(g_pl_current_handle != INVALID_HANDLE)
     {
      FileClose(g_pl_current_handle);
      g_pl_current_handle = INVALID_HANDLE;
     }
  }

// 确保当日日志文件已打开；必要时切换日期与文件
bool PL_EnsureFileForToday()
  {
   string today = PL_CurrentDateString();
   if(today != g_pl_current_date)
     {
      // 日期变更，关闭旧文件
      PL_CloseCurrentFile();
      g_pl_current_date = today;
     }

   if(g_pl_current_handle != INVALID_HANDLE)
      return true;

   PL_EnsureDirectory();

   string filename_only = PL_BuildFileName(g_pl_current_date);
   string full_name     = PL_DirPrefix() + filename_only;

   int flags = FILE_WRITE | FILE_READ | FILE_TXT | FILE_SHARE_READ | FILE_SHARE_WRITE;
   if(PL_USE_COMMON_FILES)
      flags |= FILE_COMMON;

   g_pl_current_handle = FileOpen(full_name, flags);
   if(g_pl_current_handle == INVALID_HANDLE)
      return false;

   // 追加模式：将指针移到文件末尾
   FileSeek(g_pl_current_handle, 0, SEEK_END);
   return true;
  }

// 构造带级别的单行日志文本
string PL_FormatLine(const int level, const string message)
  {
   datetime t = TimeTradeServer();
   if(t <= 0)
      t = TimeCurrent();

   string date_part = TimeToString(t, TIME_DATE);
   string time_part = TimeToString(t, TIME_SECONDS);

   // 将 YYYY.MM.DD 转成 YYYY-MM-DD
   string y = StringSubstr(date_part, 0, 4);
   string m = StringSubstr(date_part, 5, 2);
   string d = StringSubstr(date_part, 8, 2);
   string date_str = y + "-" + m + "-" + d;

   string level_str = "INFO";
   if(level == PL_LEVEL_DEBUG)
      level_str = "DEBUG";
   else if(level == PL_LEVEL_WARN)
      level_str = "WARN";
   else if(level == PL_LEVEL_ERROR)
      level_str = "ERROR";

   // 简单“单行化”：替换换行符为空格
   string msg = message;
   StringReplace(msg, "\r\n", " ");
   StringReplace(msg, "\n",  " ");
   StringReplace(msg, "\r",  " ");

   // [EA] YYYY-MM-DD HH:MM:SS [LEVEL] | 消息
   string line = "[" + g_pl_source_id_clean + "] " +
                 date_str + " " + time_part +
                 " [" + level_str + "] | " + msg;
   return line;
  }

//========================================
// 对外接口
//========================================

// 初始化
void PL_Init(const string source_id, const bool also_print = true)
  {
   Print("[PL_Init] source_id=", source_id);
   g_pl_source_id_clean = PL_SanitizeId(source_id);
   g_pl_also_print      = also_print;
   g_pl_initialized     = true;

   // 初始化时进行一次目录创建和自动清理
   PL_EnsureDirectory();
   PL_CleanupOldLogs();
  }

// 带级别的底层日志函数
void PL_LogEx(const int level, const string message)
  {
   if(!g_pl_initialized)
     {
      // 未初始化时，为避免影响交易逻辑，仅在专家日志提示一次
      Print("PLogger not initialized. Call PL_Init() in OnInit(). Message: ", message);
      return;
     }

   // 专家日志输出（根据级别与配置）
   if(g_pl_also_print && level >= PL_MIN_LEVEL_EXPERT)
     {
      Print(message);
     }

   // 文件输出级别过滤
   if(level < PL_MIN_LEVEL_FILE)
      return;

   if(!PL_EnsureFileForToday())
      return; // 打不开文件则静默失败，不影响 EA 运行

   string line = PL_FormatLine(level, message);
   FileWriteString(g_pl_current_handle, line + "\r\n");
  }

// 兼容原始接口：默认级别视为 INFO
void PL_Log(const string message)
  {
   PL_LogEx(PL_LEVEL_INFO, message);
  }

// 级别封装
void PL_Info(const string message)
  {
   PL_LogEx(PL_LEVEL_INFO, message);
  }

void PL_Debug(const string message)
  {
   PL_LogEx(PL_LEVEL_DEBUG, message);
  }

void PL_Warn(const string message)
  {
   PL_LogEx(PL_LEVEL_WARN, message);
  }

void PL_Error(const string message)
  {
   PL_LogEx(PL_LEVEL_ERROR, message);
  }

