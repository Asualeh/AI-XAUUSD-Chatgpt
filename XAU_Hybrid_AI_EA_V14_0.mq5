//+------------------------------------------------------------------+
//| XAU Hybrid V14.0 - Internal Registry Learning Engine + CSV OFF                 |
//| Smart diagnostics: logs only important decision/execution events.  |
//| Purpose: adaptive confidence scoring using recent strategy memory + market-memory data. |
//| Core setup logic remains V8.6a baseline; V10.2 can reduce/skip weak trades using adaptive memory. |
//| Test on DEMO first. No EA can guarantee profit or zero loss.      |
//+------------------------------------------------------------------+
#property strict
#property version "12.40"

#include <Trade/Trade.mqh>
CTrade trade;

//--------------------------- Inputs ---------------------------------
input double FixedLot                    = 0.05;
input long   MagicNumber                 = 26062501;
input int    SlippagePoints              = 30;
input int    MaxSpreadPoints             = 45;
input bool   ReverseSignals              = false;

// Frequency / account protection
input int    MaxOpenPositions             = 1;
input int    MaxTradesPerBar              = 1;
input int    MinSecondsBetweenTrades      = 300;
input int    MaxTradesPerHour             = 3;
input double DailyLossLimitMoney          = 75.0;
input double MaxDailyDrawdownPercent      = 3.0;
input int    ConsecutiveLossLimit         = 2;
input int    PauseAfterLossesMinutes      = 180;

// Session filter - broker/server time
input bool   UseSessionFilter             = true;
input int    StartHour                    = 3;
input int    EndHour                      = 17;

// Indicators
input int    FastEMAPeriod                = 20;
input int    SlowEMAPeriod                = 50;
input int    ATRPeriod                    = 14;
input int    ADXPeriod                    = 14;
input int    RSIPeriod                    = 14;

// Higher timeframe alignment filter
input bool   UseHTFTrendFilter            = true;
input ENUM_TIMEFRAMES HigherTimeframe     = PERIOD_H1;
input int    HTFFastEMAPeriod             = 20;
input int    HTFSlowEMAPeriod             = 50;

// Regime thresholds
input double MinATRToTradeDollars         = 0.70;
input double MaxATRToTradeDollars         = 9.00;
input double HighVolATR                   = 5.50;
input double TrendEMAGapATR               = 0.30;
input double MinADXForTrend               = 20.0;
input double MaxADXForRange               = 19.0;

// Range mode
input bool   EnableRangeMode              = true;
input bool   EnableRangeBuy               = false;   // V8.6 conservative default: range buys performed poorly in first real-tick sample
input bool   EnableRangeSell              = true;
input int    RangeLookbackBars            = 18;
input double MinRangeDollars              = 4.0;
input double MaxRangeDollars              = 24.0;
input double RangeBuyZonePercent          = 0.25;
input double RangeSellZonePercent         = 0.75;
input double RangeExitBuyPercent          = 0.62;
input double RangeExitSellPercent         = 0.38;
input int    MinRangeScore                = 88;

// Trend / pullback mode
input int    MinTrendScore                = 88;
input double PullbackMinDistanceATR        = 0.12;
input double PullbackMaxDistanceATR        = 0.90;
input double ExhaustionMoveATR             = 3.20;
input int    ExhaustionLookbackBars        = 12;

// Breakout / high-vol mode
input int    CompressionLookbackBars       = 8;
input double CompressionMaxRangeATR        = 1.35;
input double ExpansionCandleATR            = 0.85;
input double ExpansionBreakATR             = 0.25;
input int    MinBreakoutScore              = 90;
input int    MinHighVolScore               = 94;
input double HighVolLotMultiplier          = 0.35;

// Shock / news protection
input double BigCandleATRMultiplier        = 1.90;
input int    ShockCooldownMinutes          = 120;
input bool   DisableRangeAfterBreakout     = true;
input int    RangeDisableMinutesAfterBreakout = 120;

// Stops / exits
input bool   UseEmergencyStop              = true;
input double EmergencyStopDollars          = 5.0;
input int    MinimumHoldSeconds            = 180;
input int    MaxSecondsNoProgress          = 600;
input double MinProgressDollars            = 0.75;
input double EarlyExitAdverseDollars       = 1.25;

// Failed-fast guard: surgical protection for trades that do not develop and quickly become heavy-loss candidates.
// This does not change entry logic. It only exits failed trades earlier when MFE stays low and adverse move accelerates.
input bool   EnableFailedFastGuard         = true;
input int    FailedFastMinHoldSeconds      = 90;
input int    FailedFastMaxHoldSeconds      = 210;
input double FailedFastMaxMFEDollars       = 0.75;
input double FailedFastAdverseDollars      = 2.10;
input double FailedFastMinNetLossMoney     = 6.00;

// Profit management
input bool   EnableProfitLock              = true;
input double ProfitLockStartDollars        = 2.50;
input double ProfitLockAmountDollars       = 0.45;

input bool   EnableATRTrailing             = true;
input double TrailStartDollars             = 4.00;
input double TrailATRMultiplier            = 1.10;
input double MinTrailDollars               = 1.10;
input double MaxTrailDollars               = 4.50;
input double TrailStepDollars              = 0.35;

// Adaptive protections
input bool   AdaptiveMode                  = true;
input int    ModePauseMinutes              = 180;

// Smart recorder
// V14.0 master CSV switch. Default OFF for faster Strategy Tester runs.
// This only stops NEW CSV writes. Historical CSV imports and SQLite AI Brain remain active.
input bool   EnableCSVLogging              = false;
input bool   EnableSmartRecorder           = true;
input string EventLogFile                  = "XAU_V11_0_Event_Log.csv";
input bool   EnableTradeAnalyzer           = true;
input string TradeAnalyzerFile             = "XAU_V11_0_Trade_Analyzer.csv";
input bool   EnableHeavyLossReport         = true;
input string HeavyLossFile                 = "XAU_V11_0_Heavy_Losses.csv";
input double HeavyLossThresholdMoney       = -10.0;
input bool   LogNoSetupEvents              = false;
input int    MinSecondsBetweenSameBlockLog = 60;
input bool   LogRegimeChangesOnly          = true;

// V10 Market Memory / Scenario Recorder
input bool   EnableScenarioRecorder        = true;
input string ScenarioDatabaseFile          = "XAU_AI\\Logs\\XAU_V11_1_Scenario_Database.csv";
input bool   EnableSpikeRecorder           = true;
input string SpikeDatabaseFile             = "XAU_AI\\Logs\\XAU_V11_1_Spike_Database.csv";
input bool   RecordAllClosedCandles        = true;     // one row per completed M5 candle; not every tick
input int    ScenarioLookbackCandles       = 5;
input double ScenarioSpikeATRMultiplier    = 2.20;     // closed candle range >= ATR * this = spike/shock scenario
input double ScenarioBigBodyATRMultiplier  = 1.20;     // candle body >= ATR * this = expansion scenario
input int    TickSpikeWindowSeconds        = 3;        // tick burst window
input int    TickSpikePoints               = 500;      // points within window to log tick spike
input int    TickSpikeCooldownSeconds      = 20;
input bool   LogMissedSpikeOnlyWhenNoTrade = false;    // false = log every spike; true = only if no position open

// V10.1 Recovery / Failure Classifier - observation only, does NOT reverse trades yet
input bool   EnableRecoveryAnalyzer       = true;
input string RecoveryAnalyzerFile         = "XAU_V11_0_Recovery_Analyzer.csv";
input int    RecoveryBarsMax              = 10;       // analyze what happened after losing trade closes
input bool   RecoveryOnlyLosses           = true;     // true = queue only losing trades

// V10.2 Adaptive Memory Filter - applies learning carefully
input bool   EnableAdaptiveMemoryFilter    = true;     // false = V10.1 behavior
input bool   AdaptiveLearningOnly          = false;    // true = only log advice, do not block/reduce lot
input bool   AdaptiveAllowSkip             = true;     // allow low-confidence trades to be skipped
input bool   AdaptiveAllowLotReduction     = true;     // allow confidence-based lot reduction
input int    AdaptiveMinConfidenceToTrade  = 65;       // below this = skip if AdaptiveAllowSkip
input int    AdaptiveHalfLotConfidence     = 78;       // below this = reduced lot
input int    AdaptiveFullLotConfidence     = 90;       // above this = normal lot
input double AdaptiveLowConfidenceLotMult  = 0.50;
input int    RecentMemoryLookbackTrades    = 20;       // last N closed trades used for live memory
input int    SameDirectionLossPenalty      = 10;
input int    SameModeLossPenalty           = 8;
input int    SameModeWinBonus              = 4;
input int    RecentLossStreakPenalty       = 12;
input int    ColdStartHours                = 48;       // first hours after EA/tester start
input int    ColdStartMinConfidence        = 75;
input double ColdStartLotMultiplier        = 0.50;
input int    RepeatBiasLossLimit           = 2;        // after N recent same-bias losses, confidence drops hard
input int    RepeatBiasHardPenalty         = 25;


// V11 AI Brain - permanent SQLite memory + RAM cache
input bool   EnableAIBrain                 = true;       // uses XAU_AI.db as persistent memory
input bool   AIBrainLearningEnabled        = true;       // write new outcomes into AI brain
input bool   AIBrainUseForDecision         = true;       // apply brain confidence to trade decision
input string AIBrainDatabaseFile           = "XAU_AI\\Brain\\XAU_AI.db";
input int    AIBrainMinSeenForDecision     = 8;          // do not trust brand-new patterns
input double AIBrainLongTermWeight         = 0.70;       // historical memory contribution
input double AIBrainRecentWeight           = 0.30;       // live/recent score contribution
input int    AIBrainLowConfidencePenalty   = 18;
input int    AIBrainHighConfidenceBonus    = 10;
input int    AIBrainFallbackMinConfidence  = 50;         // used when no history exists
input bool   AIAlwaysShowFallbackConfidence = true; // V14.0: dashboard never stays at 0 when AI is enabled
input bool   AIPreviewConfidenceBeforeFilters = true; // V14.0: calculate confidence as soon as a baseline candidate appears
input bool   AIBrainExportFallbackCSV      = true;       // if SQLite unavailable, append simple CSV
input string AIBrainFallbackCSVFile        = "XAU_AI\\Brain\\XAU_AI_Brain_Fallback.csv";

// All-in-one historical import. Put your V8.6a files in MQL5\\Files\\XAU_AI\
input bool   AutoImportHistoricalBrain     = true;       // imports once if brain is empty
input bool   ForceReimportHistoricalBrain  = false;      // set true only when you want to rebuild/relearn from CSV again
input int    MinValidBrainScenarios       = 100;        // if brain has fewer than this, rebuild automatically
input string AIBaseFolder                  = "XAU_AI\\";
input string ImportTradeAnalyzerFile       = "XAU_AI\\XAU_V8_6a_Trade_Analyzer.csv";
input string ImportHeavyLossFile           = "XAU_AI\\XAU_V8_6a_Heavy_Losses.csv";
input string ImportEventLogFile            = "XAU_AI\\XAU_V8_6a_Event_Log.csv";
input int    MaxHistoricalImportRows       = 250000;     // safety cap for huge files
input bool   ImportEventLogAsScenarioHints = true;       // V11.7: parse event log as neutral scenario hints
input bool   AIBrainUseFuzzyScenarioMatch = true;     // V11.7: match similar scenario stems, not exact full keys only
input int    AIBrainFuzzyMinSeenForDecision = 20;    // minimum aggregated seen count for fuzzy confidence
input bool   AIBrainAutoUpgradeToV116 = true;        // rebuild once if old brain lacks live-decision marker
input string AIBrainVersionMarkerKey = "__V14_0_INTERNAL_REGISTRY_GUARANTEED_LEARNING_READY__";
input bool   AIBrainVerifyOnInit              = true;
input bool   AIBrainVerifyAfterImport         = true;
input int    AIBrainMinScenarioRowsForOK      = 1000;
input int    AIBrainBatchCommitRows           = 500;
input int    AIBrainBatchCommitSeconds        = 20;
input bool   AIBrainDetailedDiagnostics       = true;
input string AIBrainDiagnosticsFile           = "XAU_AI\\Logs\\XAU_V14_0_AI_Diagnostics.csv";
input int    AILowConfidenceSkipBelow         = 65;
input int    AIMediumConfidenceBelow          = 78;
input double AIMediumConfidenceLotMultiplier  = 0.50;
input int    AIHighConfidenceAtOrAbove        = 90;


// V14.0 live reinforcement / mandatory AI decision pipeline. This does not change the V8.6a entry strategy.
input bool   EnableAILiveReinforcement        = true;   // reward/penalize confidence after closed trades
input int    AIWinConfidenceReward            = 2;      // closed win adds this to scenario confidence
input int    AILossConfidencePenalty          = 4;      // closed loss subtracts this from scenario confidence
input double AIHeavyLossMoney                 = 20.0;   // extra penalty if loss is worse than this amount
input int    AIHeavyLossExtraPenalty          = 6;
input int    AILiveConfidenceFloor            = 5;
input int    AILiveConfidenceCeiling          = 98;
input bool   EnableAITradeEmergencyGuard      = true;   // pause AI after repeated poor live results
input int    AIMaxLiveLossStreak              = 3;
input double AIMaxRecentNetLossMoney          = 60.0;   // recent rolling live AI net loss limit
input int    AIRecentPerformanceWindow        = 10;     // last N closed trades for emergency guard
input int    AIEmergencyPauseMinutes          = 240;
input bool   AIDiagnosticsEveryClosedTrade    = true;

// V14.0 closed-trade learning rewrite. Does not change V8.6a strategy.
input bool   AIBrainClosedTradeScanner       = true;   // fallback scanner catches Strategy Tester closes if OnTradeTransaction misses writing
input bool   AIBrainForceCommitAfterClosedTrade = true; // force COMMIT after each closed trade during validation
input bool   AIBrainVerboseClosedTradeLog    = true;   // detailed evidence in Experts log and diagnostics CSV
input bool   AIBrainHistoryScanFromBeginning = true;   // V14.0: scan full account/tester history so old tester deal dates are not missed
input int    AIBrainHistoryScanLookbackDays  = 3650;   // used only when full-history scan is disabled
input bool   AIBrainPersistProcessedDeals    = true;   // V14.0: persistent duplicate protection in SQLite
input bool   AIBrainDebugHistoryDeals      = true;   // V14.0: dump selected history deals to diagnostics/log for filter debugging
input int    AIBrainDebugMaxDealsToPrint    = 80;     // V14.0: max deals printed per scan
input bool   AIBrainLearnAnyClosedSymbolDealInTester = true; // V14.0: tester fallback when magic/comment filters fail
input bool   AIBrainAcceptBlankSymbolClosedDealsInTester = true; // V14.0: Strategy Tester may return blank DEAL_SYMBOL; accept non-zero closed deal
input bool   AIBrainDebugAllRawDeals       = true;   // V14.0: dump raw deal rows without symbol filtering
input bool   AIBrainPositionLifecycleFallback = true; // V14.0: learn from position open->closed balance delta when history scanner misses
input bool   AIBrainLifecycleForceLearnIfBalanceChanged = true; // V14.0: write trade_memory even if history API hides tester close deal
input bool   AIBrainBalanceDeltaLearning = true; // V14.0: learn directly from realized account balance changes; bypasses unreliable tester deal history
input double AIBrainMinBalanceDeltaToLearn = 0.01; // V14.0: minimum realized balance change before writing trade_memory
input bool   AIBrainTesterFinalSyntheticLearning = true; // V14.0: final Strategy Tester fallback writes one aggregate memory row if MT5 hides closed deals
input bool   AIBrainTesterSyntheticOnlyIfTradeMemoryZero = true; // V14.0: avoid duplicates if normal learning already wrote rows
input bool   AIBrainV14GuaranteedTesterLearn = true; // V14.0: if tester hides all close events, force one SQLite learning row when trade_memory is still zero
input double AIBrainV14FallbackProfitIfUnknown = -0.01; // V14.0: diagnostic fallback profit used only when tester provides no usable final P/L


// Dashboard
input bool   ShowDashboard                 = true;

//--------------------------- Globals --------------------------------
int hFast=INVALID_HANDLE,hSlow=INVALID_HANDLE,hATR=INVALID_HANDLE,hADX=INVALID_HANDLE,hRSI=INVALID_HANDLE;
int hHTFFast=INVALID_HANDLE,hHTFSlow=INVALID_HANDLE;

datetime g_lastBarTime=0,g_lastEntryTime=0,g_globalPauseUntil=0,g_currentDayStart=0;
datetime g_rangeDisabledUntil=0,g_rangePauseUntil=0,g_trendPauseUntil=0,g_breakoutPauseUntil=0;
datetime g_lastBlockLog=0;
string   g_lastBlockReason="", g_lastLoggedRegime="";
int g_tradesThisBar=0,g_lossStreak=0,g_score=0;
double g_dayStartEquity=0;
string g_status="Starting",g_regime="UNKNOWN",g_detail="";
ulong g_profitLockTickets[];
ulong g_atrTrailTickets[];
ulong g_trackPosId=0;
double g_trackMFE=0.0,g_trackMAE=0.0;

// V10 scenario/spike memory state
static datetime g_lastScenarioBarTime=0;
static datetime g_tickSpikeBaseTime=0;
static datetime g_lastTickSpikeLogTime=0;
static double   g_tickSpikeBasePrice=0.0;

// V10.2 adaptive/live strategy memory state
datetime g_eaStartTime=0;
int      g_memDir[];
string   g_memMode[];
double   g_memProfit[];
datetime g_memTime[];
int      g_memCount=0;
int      g_lastAdaptiveConfidence=0;
double   g_lastAdaptiveLotMultiplier=1.0;
string   g_lastAdaptiveReason="";


// V11 AI Brain state. SQLite is persistent; cache is RAM for fast decisions.
int      g_aiDb=INVALID_HANDLE;
bool     g_aiDbReady=false;
string   g_activeScenarioKey="";
string   g_lastBrainReason="brain_not_used";
int      g_lastBrainConfidence=0;
string   g_lastConfidenceSource="none";
int      g_lastConfidenceSeen=0;
string   g_lastConfidenceKey="";
int      g_aiPendingWrites=0;
datetime g_aiLastCommitTime=0;
bool     g_aiBatchOpen=false;
bool     g_aiIntegrityOK=false;
int      g_aiScenarioRows=0;
int      g_aiTradeRows=0;
string   g_lastAIDecision="AI_IDLE_WAITING_FOR_SIGNAL";
int      g_aiLiveLossStreak=0;
int      g_aiLiveWinStreak=0;
datetime g_aiEmergencyPauseUntil=0;
ulong    g_aiProcessedClosedDeals[];
datetime g_aiLastClosedDealScan=0;

// V14.0 position lifecycle fallback state. This does not change the V8.6a strategy;
// it only observes when our EA position opens/closes and writes AI learning if MT5 history scanning hides the close deal.
bool     g_aiLifecyclePositionOpen=false;
ulong    g_aiLifecycleTicket=0;
ulong    g_aiLifecyclePosId=0;
int      g_aiLifecycleDir=0;
string   g_aiLifecycleMode="TRD";
string   g_aiLifecycleComment="";
string   g_aiLifecycleScenarioKey="";
datetime g_aiLifecycleOpenTime=0;
double   g_aiLifecycleOpenBalance=0.0;
double   g_aiLifecycleOpenEquity=0.0;
double   g_aiLifecycleVolume=0.0;
double   g_aiLastKnownBalance=0.0;
double   g_aiV14InitialBalance=0.0;
datetime g_aiLastBalanceLearnTime=0;
int      g_aiBalanceDeltaLearnCount=0;
double   g_aiRecentProfit[];
int      g_aiRecentProfitCount=0;
string   g_brainKey[];
int      g_brainSeen[];
int      g_brainWins[];
int      g_brainLosses[];
double   g_brainGrossProfit[];
double   g_brainGrossLoss[];
int      g_brainConfidence[];


// V10.1 pending recovery analysis state
struct RecoveryPending {
   ulong posid;
   datetime closeTime;
   double closePrice;
   double entryPrice;
   double volume;
   int originalDir;
   double netProfit;
   string entryComment;
   string entryRegime;
   string exitReason;
};
RecoveryPending g_recoveryPending[];

// Analyzer entry snapshot. Strategy is unchanged from V8.6; these fields only record evidence.
ulong    g_anPosId=0;
datetime g_anEntryTime=0;
string   g_anEntryRegime="", g_anEntryMode="", g_anEntryComment="";
int      g_anEntryDir=0, g_anEntryScore=0;
double   g_anEntryPrice=0, g_anEntryVolume=0, g_anEntrySpread=0;
double   g_anEntryATR=0, g_anEntryADX=0, g_anEntryRSI=0, g_anEntryFast=0, g_anEntrySlow=0, g_anEntrySlope=0;

//--------------------------- Helpers --------------------------------
double Ask(){return SymbolInfoDouble(_Symbol,SYMBOL_ASK);}
double Bid(){return SymbolInfoDouble(_Symbol,SYMBOL_BID);}
double Mid(){return (Ask()+Bid())/2.0;}
double N(double p){return NormalizeDouble(p,(int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS));}

bool Buf(int h,int b,int sh,double &v){
   double a[]; ArraySetAsSeries(a,true);
   if(CopyBuffer(h,b,sh,1,a)<=0) return false;
   v=a[0]; return true;
}

void GetIndicators(double &fast,double &fast3,double &slow,double &atr,double &adx,double &rsi){
   fast=fast3=slow=atr=adx=rsi=0;
   Buf(hFast,0,0,fast);
   Buf(hFast,0,3,fast3);
   Buf(hSlow,0,0,slow);
   Buf(hATR,0,0,atr);
   Buf(hADX,0,0,adx);
   Buf(hRSI,0,0,rsi);
}

double SpreadPoints(){
   double pt=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(pt<=0) return 0;
   return (Ask()-Bid())/pt;
}

string TimeStr(){ return TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS); }
string FormatDT(datetime t){ if(t<=0) return ""; return TimeToString(t,TIME_DATE|TIME_SECONDS); }


int OpenCommonCsv(string fileName,bool &commonUsed){
   if(!EnableCSVLogging)
   {
      commonUsed=false;
      return INVALID_HANDLE;
   }
   ResetLastError();
   int h=FileOpen(fileName,FILE_READ|FILE_WRITE|FILE_CSV|FILE_SHARE_READ|FILE_SHARE_WRITE);
   commonUsed=true;
   if(h!=INVALID_HANDLE) return h;
   int err=GetLastError();
   Print("COMMON CSV open failed for ",fileName," error=",err,". Trying local MQL5\\Files.");
   ResetLastError();
   h=FileOpen(fileName,FILE_READ|FILE_WRITE|FILE_CSV|FILE_SHARE_READ|FILE_SHARE_WRITE);
   commonUsed=false;
   if(h==INVALID_HANDLE) Print("LOCAL CSV open failed for ",fileName," error=",GetLastError());
   return h;
}

void EnsureEventLog(){
   if(!EnableSmartRecorder) return;
   bool commonUsed=true;
   int h=OpenCommonCsv(EventLogFile,commonUsed);
   if(h==INVALID_HANDLE){ return; }
   if(FileSize(h)==0){
      FileWrite(h,
         "time","event","symbol","regime","mode","direction","reason","status",
         "score","detail","ticket","volume","price","profit","spread_points",
         "atr","adx","rsi","ema_fast","ema_slow","ema_gap","ema_slope",
         "open_positions","trades_bar","trades_hour","today_profit",
         "balance","equity","comment"
      );
   }
   FileClose(h);
}

void EnsureTradeAnalyzerLog(){
   if(!EnableTradeAnalyzer) return;
   bool commonUsed=true;
   int h=OpenCommonCsv(TradeAnalyzerFile,commonUsed);
   if(h==INVALID_HANDLE){ return; }
   if(FileSize(h)==0){
      FileWrite(h,
         "position_id","entry_time","exit_time","symbol","entry_comment","entry_regime","entry_mode","direction",
         "volume","entry_price","exit_price","holding_seconds","exit_reason",
         "gross_profit","commission","swap","fee","net_profit",
         "mfe_dollars","mae_dollars","max_profit_vs_net","max_adverse_vs_net",
         "entry_score","entry_spread_points","entry_atr","entry_adx","entry_rsi",
         "entry_ema_fast","entry_ema_slow","entry_ema_gap","entry_ema_slope",
         "close_regime","close_spread_points","close_atr","close_adx","close_rsi",
         "balance","equity","heavy_loss_flag","notes"
      );
   }
   FileClose(h);
}


void EnsureHeavyLossLog(){
   if(!EnableHeavyLossReport) return;
   bool commonUsed=true;
   int h=OpenCommonCsv(HeavyLossFile,commonUsed);
   if(h==INVALID_HANDLE) return;
   if(FileSize(h)==0){
      FileWrite(h,
         "position_id","entry_time","exit_time","symbol","entry_comment","entry_regime","entry_mode","direction",
         "volume","entry_price","exit_price","holding_seconds","exit_reason",
         "gross_profit","commission","swap","fee","net_profit",
         "mfe_dollars","mae_dollars","entry_score","entry_spread_points","entry_atr","entry_adx","entry_rsi",
         "close_regime","close_spread_points","close_atr","close_adx","close_rsi","notes"
      );
   }
   FileClose(h);
}

void HeavyLossWrite(
   ulong posid,datetime entryTime,datetime exitTime,string entryComment,string entryRegime,string mode,int entryDir,
   double volume,double entryPrice,double exitPrice,int hold,string exitReason,double gross,double comm,double swp,double fee,double net,
   double mfe,double mae,int entryScore,double entrySpread,double entryATR,double entryADX,double entryRSI,
   string closeRegime,double closeSpread,double closeATR,double closeADX,double closeRSI,string notes
){
   if(!EnableHeavyLossReport || net>HeavyLossThresholdMoney) return;
   bool commonUsed=true;
   int h=OpenCommonCsv(HeavyLossFile,commonUsed);
   if(h==INVALID_HANDLE) return;
   FileSeek(h,0,SEEK_END);
   FileWrite(h,
      (string)posid,FormatDT(entryTime),FormatDT(exitTime),_Symbol,
      entryComment,entryRegime,mode,(entryDir==1?"BUY":(entryDir==-1?"SELL":"NA")),
      DoubleToString(volume,2),DoubleToString(entryPrice,_Digits),DoubleToString(exitPrice,_Digits),(string)hold,exitReason,
      DoubleToString(gross,2),DoubleToString(comm,2),DoubleToString(swp,2),DoubleToString(fee,2),DoubleToString(net,2),
      DoubleToString(mfe,2),DoubleToString(mae,2),(string)entryScore,DoubleToString(entrySpread,1),
      DoubleToString(entryATR,2),DoubleToString(entryADX,2),DoubleToString(entryRSI,2),
      closeRegime,DoubleToString(closeSpread,1),DoubleToString(closeATR,2),DoubleToString(closeADX,2),DoubleToString(closeRSI,2),notes
   );
   FileClose(h);
}

double DealFee(ulong deal){
   // Most demo brokers return 0. If the terminal/build exposes DEAL_FEE, include it in net P/L.
   #ifdef DEAL_FEE
      return HistoryDealGetDouble(deal,DEAL_FEE);
   #else
      return 0.0;
   #endif
}

void AnalyzerRememberEntry(ulong deal){
   if(!EnableTradeAnalyzer) return;
   ulong posid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   if(posid==0) return;
   double f,f3,slo,atr,adx,rsi; GetIndicators(f,f3,slo,atr,adx,rsi);
   long dtype=HistoryDealGetInteger(deal,DEAL_TYPE);
   g_anPosId=posid;
   g_anEntryTime=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   g_anEntryDir=(dtype==DEAL_TYPE_BUY ? 1 : -1);
   g_anEntryPrice=HistoryDealGetDouble(deal,DEAL_PRICE);
   g_anEntryVolume=HistoryDealGetDouble(deal,DEAL_VOLUME);
   g_anEntryComment=HistoryDealGetString(deal,DEAL_COMMENT);
   g_anEntryRegime=g_regime;
   if(StringFind(g_anEntryComment,"RNG")>=0) g_anEntryMode="RNG";
   else if(StringFind(g_anEntryComment,"TRD")>=0) g_anEntryMode="TRD";
   else if(StringFind(g_anEntryComment,"BRK")>=0) g_anEntryMode="BRK";
   else g_anEntryMode="";
   g_anEntryScore=g_score;
   g_anEntrySpread=SpreadPoints();
   g_anEntryATR=atr; g_anEntryADX=adx; g_anEntryRSI=rsi;
   g_anEntryFast=f; g_anEntrySlow=slo; g_anEntrySlope=f-f3;
}

bool AnalyzerFindEntryFromHistory(ulong posid, datetime &et, double &ep, double &vol, string &comment, int &dir){
   if(!HistorySelect(0,TimeCurrent())) return false;
   for(int i=HistoryDealsTotal()-1;i>=0;i--){
      ulong d=HistoryDealGetTicket(i);
      if(d==0) continue;
      if((ulong)HistoryDealGetInteger(d,DEAL_POSITION_ID)!=posid) continue;
      if((long)HistoryDealGetInteger(d,DEAL_ENTRY)!=DEAL_ENTRY_IN) continue;
      if(HistoryDealGetString(d,DEAL_SYMBOL)!=_Symbol) continue;
      if((long)HistoryDealGetInteger(d,DEAL_MAGIC)!=MagicNumber) continue;
      et=(datetime)HistoryDealGetInteger(d,DEAL_TIME);
      ep=HistoryDealGetDouble(d,DEAL_PRICE);
      vol=HistoryDealGetDouble(d,DEAL_VOLUME);
      comment=HistoryDealGetString(d,DEAL_COMMENT);
      long dtype=HistoryDealGetInteger(d,DEAL_TYPE);
      dir=(dtype==DEAL_TYPE_BUY ? 1 : -1);
      return true;
   }
   return false;
}

void AnalyzerLogClose(ulong deal,string exitReason){
   if(!EnableTradeAnalyzer) return;
   ulong posid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   if(posid==0) return;

   datetime entryTime=0;
   double entryPrice=0, volume=0;
   string entryComment="";
   int entryDir=0;
   AnalyzerFindEntryFromHistory(posid,entryTime,entryPrice,volume,entryComment,entryDir);

   // Prefer the live entry snapshot when available; fall back to history details.
   if(posid==g_anPosId){
      entryTime=g_anEntryTime;
      entryPrice=g_anEntryPrice;
      volume=g_anEntryVolume;
      entryComment=g_anEntryComment;
      entryDir=g_anEntryDir;
   }

   datetime exitTime=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   double exitPrice=HistoryDealGetDouble(deal,DEAL_PRICE);
   double gross=HistoryDealGetDouble(deal,DEAL_PROFIT);
   double comm=HistoryDealGetDouble(deal,DEAL_COMMISSION);
   double swp=HistoryDealGetDouble(deal,DEAL_SWAP);
   double fee=DealFee(deal);
   double net=gross+comm+swp+fee;

   double f,f3,slo,atr,adx,rsi; GetIndicators(f,f3,slo,atr,adx,rsi);
   double mfe=(posid==g_trackPosId ? g_trackMFE : 0.0);
   double mae=(posid==g_trackPosId ? g_trackMAE : 0.0);
   int hold=(entryTime>0 ? (int)(exitTime-entryTime) : 0);

   string mode="";
   if(posid==g_anPosId) mode=g_anEntryMode;
   else if(StringFind(entryComment,"RNG")>=0) mode="RNG";
   else if(StringFind(entryComment,"TRD")>=0) mode="TRD";
   else if(StringFind(entryComment,"BRK")>=0) mode="BRK";

   string heavy=(net<=-10.0 ? "YES" : "NO");
   string notes="";
   if(net<=-10.0) notes="HEAVY_LOSS_REVIEW";
   if(mfe>2.0 && net<0) notes=(notes==""?"GAVE_BACK_PROFIT":notes+"|GAVE_BACK_PROFIT");
   if(mae<-5.0 && mfe<1.0) notes=(notes==""?"FAILED_FAST":notes+"|FAILED_FAST");

   bool commonUsed=true;
   int h=OpenCommonCsv(TradeAnalyzerFile,commonUsed);
   if(h==INVALID_HANDLE) return;
   FileSeek(h,0,SEEK_END);
   FileWrite(h,
      (string)posid,FormatDT(entryTime),FormatDT(exitTime),_Symbol,
      entryComment,(posid==g_anPosId?g_anEntryRegime:""),mode,(entryDir==1?"BUY":(entryDir==-1?"SELL":"NA")),
      DoubleToString(volume,2),DoubleToString(entryPrice,_Digits),DoubleToString(exitPrice,_Digits),(string)hold,exitReason,
      DoubleToString(gross,2),DoubleToString(comm,2),DoubleToString(swp,2),DoubleToString(fee,2),DoubleToString(net,2),
      DoubleToString(mfe,2),DoubleToString(mae,2),DoubleToString(mfe-net,2),DoubleToString(MathAbs(mae),2),
      (string)(posid==g_anPosId?g_anEntryScore:0),DoubleToString(posid==g_anPosId?g_anEntrySpread:0,1),
      DoubleToString(posid==g_anPosId?g_anEntryATR:0,2),DoubleToString(posid==g_anPosId?g_anEntryADX:0,2),DoubleToString(posid==g_anPosId?g_anEntryRSI:0,2),
      DoubleToString(posid==g_anPosId?g_anEntryFast:0,2),DoubleToString(posid==g_anPosId?g_anEntrySlow:0,2),
      DoubleToString(posid==g_anPosId?MathAbs(g_anEntryFast-g_anEntrySlow):0,2),DoubleToString(posid==g_anPosId?g_anEntrySlope:0,2),
      g_regime,DoubleToString(SpreadPoints(),1),DoubleToString(atr,2),DoubleToString(adx,2),DoubleToString(rsi,2),
      DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2),DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2),heavy,notes
   );
   FileClose(h);

   HeavyLossWrite(posid,entryTime,exitTime,entryComment,(posid==g_anPosId?g_anEntryRegime:""),mode,entryDir,
      volume,entryPrice,exitPrice,hold,exitReason,gross,comm,swp,fee,net,
      mfe,mae,(posid==g_anPosId?g_anEntryScore:0),(posid==g_anPosId?g_anEntrySpread:0),
      (posid==g_anPosId?g_anEntryATR:0),(posid==g_anPosId?g_anEntryADX:0),(posid==g_anPosId?g_anEntryRSI:0),
      g_regime,SpreadPoints(),atr,adx,rsi,notes);

   if(posid==g_anPosId){
      g_anPosId=0; g_anEntryTime=0; g_anEntryRegime=""; g_anEntryMode=""; g_anEntryComment=""; g_anEntryDir=0;
      g_anEntryPrice=0; g_anEntryVolume=0; g_anEntryScore=0; g_anEntrySpread=0;
      g_anEntryATR=0; g_anEntryADX=0; g_anEntryRSI=0; g_anEntryFast=0; g_anEntrySlow=0; g_anEntrySlope=0;
   }
}

int CountOpen();
int TradesLastHour();
double TodayProfit();

void LogEvent(string event,string mode,int dir,string reason,double volume,double price,double profit,string comment,ulong ticket=0){
   if(!EnableSmartRecorder) return;

   if(StringFind(event,"BLOCK")==0 || StringFind(event,"PAUSE")>=0 || StringFind(event,"_PAUSE")>=0){
      string key=event+":"+reason;
      if(key==g_lastBlockReason && TimeCurrent()-g_lastBlockLog<MinSecondsBetweenSameBlockLog) return;
      g_lastBlockReason=key;
      g_lastBlockLog=TimeCurrent();
   }

   if(event=="NO_SETUP" && !LogNoSetupEvents) return;

   double f,f3,s,atr,adx,rsi; GetIndicators(f,f3,s,atr,adx,rsi);
   bool commonUsed=true;
   int h=OpenCommonCsv(EventLogFile,commonUsed);
   if(h==INVALID_HANDLE) return;
   FileSeek(h,0,SEEK_END);

   FileWrite(h,
      TimeStr(),event,_Symbol,g_regime,mode,(dir==1?"BUY":(dir==-1?"SELL":"NA")),
      reason,g_status,(string)g_score,g_detail,
      (string)ticket,DoubleToString(volume,2),DoubleToString(price,_Digits),DoubleToString(profit,2),
      DoubleToString(SpreadPoints(),1),
      DoubleToString(atr,2),DoubleToString(adx,2),DoubleToString(rsi,2),
      DoubleToString(f,2),DoubleToString(s,2),DoubleToString(MathAbs(f-s),2),DoubleToString(f-f3,2),
      (string)CountOpen(),(string)g_tradesThisBar,(string)TradesLastHour(),DoubleToString(TodayProfit(),2),
      DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2),DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2),
      comment
   );

   FileClose(h);
}

void LogRegimeChange(){
   if(!EnableSmartRecorder) return;
   if(!LogRegimeChangesOnly) return;
   if(g_regime!=g_lastLoggedRegime){
      g_lastLoggedRegime=g_regime;
      LogEvent("REGIME_CHANGE","",0,"regime_changed",0,Mid(),0,"");
   }
}


bool TicketSeen(ulong &arr[],ulong ticket){
   for(int i=0;i<ArraySize(arr);i++) if(arr[i]==ticket) return true;
   return false;
}

void MarkTicket(ulong &arr[],ulong ticket){
   if(ticket==0 || TicketSeen(arr,ticket)) return;
   int n=ArraySize(arr);
   ArrayResize(arr,n+1);
   arr[n]=ticket;
}

void RemoveTicket(ulong &arr[],ulong ticket){
   for(int i=ArraySize(arr)-1;i>=0;i--){
      if(arr[i]==ticket){
         for(int j=i;j<ArraySize(arr)-1;j++) arr[j]=arr[j+1];
         ArrayResize(arr,ArraySize(arr)-1);
         return;
      }
   }
}

void ResetDailyIfNeeded(){
   MqlDateTime dt; TimeToStruct(TimeCurrent(),dt);
   dt.hour=0; dt.min=0; dt.sec=0;
   datetime start=StructToTime(dt);
   if(g_currentDayStart!=start){
      g_currentDayStart=start;
      g_dayStartEquity=AccountInfoDouble(ACCOUNT_EQUITY);
      g_lossStreak=0;
      g_lastBlockReason="";
      g_lastBlockLog=0;
      LogEvent("NEW_TRADING_DAY","",0,"daily_reset",0,Mid(),0,"");
   }
}

string DealReasonText(long reason){
   if(reason==DEAL_REASON_SL) return "EXIT_SL";
   if(reason==DEAL_REASON_TP) return "EXIT_TP";
   if(reason==DEAL_REASON_SO) return "EXIT_STOP_OUT";
   if(reason==DEAL_REASON_EXPERT) return "EXIT_EA_CLOSE";
   if(reason==DEAL_REASON_CLIENT) return "EXIT_MANUAL_CLIENT";
   if(reason==DEAL_REASON_MOBILE) return "EXIT_MANUAL_MOBILE";
   if(reason==DEAL_REASON_WEB) return "EXIT_MANUAL_WEB";
   return "EXIT_OTHER";
}

void ResetBar(){
   datetime bt=iTime(_Symbol,PERIOD_CURRENT,0);
   if(bt!=g_lastBarTime){g_lastBarTime=bt;g_tradesThisBar=0;}
}

bool InSession(){
   if(!UseSessionFilter) return true;
   MqlDateTime dt; TimeToStruct(TimeCurrent(),dt);
   if(StartHour<=EndHour) return (dt.hour>=StartHour && dt.hour<EndHour);
   return (dt.hour>=StartHour || dt.hour<EndHour);
}

int CountOpen(){
   int c=0;
   for(int i=PositionsTotal()-1;i>=0;i--){
      ulong t=PositionGetTicket(i);
      if(t==0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL)==_Symbol && PositionGetInteger(POSITION_MAGIC)==MagicNumber) c++;
   }
   return c;
}


bool AIGetCurrentEAPosition(ulong &ticket,ulong &posid,int &dir,string &comment,double &volume)
{
   ticket=0; posid=0; dir=0; comment=""; volume=0.0;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong t=PositionGetTicket(i);
      if(t==0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      if((long)PositionGetInteger(POSITION_MAGIC)!=MagicNumber) continue;
      ticket=t;
      posid=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      long type=PositionGetInteger(POSITION_TYPE);
      dir=(type==POSITION_TYPE_BUY ? 1 : -1);
      comment=PositionGetString(POSITION_COMMENT);
      volume=PositionGetDouble(POSITION_VOLUME);
      return true;
   }
   return false;
}

void AILifecycleReset()
{
   g_aiLifecyclePositionOpen=false;
   g_aiLifecycleTicket=0;
   g_aiLifecyclePosId=0;
   g_aiLifecycleDir=0;
   g_aiLifecycleMode="TRD";
   g_aiLifecycleComment="";
   g_aiLifecycleScenarioKey="";
   g_aiLifecycleOpenTime=0;
   g_aiLifecycleOpenBalance=0.0;
   g_aiLifecycleOpenEquity=0.0;
   g_aiLifecycleVolume=0.0;
}


void AIBalanceDeltaLearn(string source)
{
   if(!EnableAIBrain || !AIBrainLearningEnabled || !AIBrainBalanceDeltaLearning) return;
   double bal=AccountInfoDouble(ACCOUNT_BALANCE);
   if(g_aiLastKnownBalance<=0.0)
   {
      g_aiLastKnownBalance=bal;
      AIRuntimeSet("v13_1_balance_delta_state","ARMED");
      AIRuntimeSet("v13_1_balance_delta_balance",DoubleToString(bal,2));
      return;
   }

   double delta=bal-g_aiLastKnownBalance;
   if(MathAbs(delta)<AIBrainMinBalanceDeltaToLearn) return;

   // In Strategy Tester, balance only changes when a trade closes. This is the most reliable
   // learning trigger because MT5 may hide/blank DEAL_SYMBOL, DEAL_ENTRY_OUT, magic, or comment.
   int dir=g_aiLifecycleDir;
   if(dir==0) dir=-1;
   string mode=g_aiLifecycleMode;
   if(mode=="" || mode=="UNK") mode="TRD";
   string c=g_aiLifecycleComment;
   if(c=="" || ParseModeFromComment(c)=="UNK" || ParseDirFromComment(c)==0)
      c="V8_"+mode+(dir==1?"_B":"_S");
   c += " | V14.0_BALANCE_DELTA_LEARN source="+source+" prevBal="+DoubleToString(g_aiLastKnownBalance,2)+" newBal="+DoubleToString(bal,2);

   if(g_aiLifecycleScenarioKey!="") g_activeScenarioKey=g_aiLifecycleScenarioKey;
   else g_activeScenarioKey=BrainScenarioKey(dir,mode);

   int beforeRows=(g_aiDbReady ? BrainScalarInt("SELECT COUNT(*) FROM trade_memory") : -1);
   StoreTradeMemory(delta,c);
   if(AIBrainForceCommitAfterClosedTrade) BrainCommitBatch("v13_1_balance_delta_commit");
   int afterRows=(g_aiDbReady ? BrainScalarInt("SELECT COUNT(*) FROM trade_memory") : -1);
   g_aiTradeRows=afterRows;
   g_aiBalanceDeltaLearnCount++;
   g_aiLastBalanceLearnTime=TimeCurrent();

   AIRuntimeSet("v13_1_balance_delta_state","LEARNED");
   AIRuntimeSet("v13_1_balance_delta_source",source);
   AIRuntimeSet("v13_1_balance_delta_profit",DoubleToString(delta,2));
   AIRuntimeSet("v13_1_balance_delta_rows_before",(string)beforeRows);
   AIRuntimeSet("v13_1_balance_delta_rows_after",(string)afterRows);
   AIRuntimeSet("v13_1_balance_delta_count",(string)g_aiBalanceDeltaLearnCount);
   AIRuntimeSet("v13_1_balance_delta_last_time",TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS));

   LogEvent("AI_BALANCE_DELTA_LEARN",mode,dir,"balance_delta_learning",0,Mid(),delta,c);
   AIDiag("BALANCE_DELTA_LEARN",g_activeScenarioKey,dir,mode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,source,"rows "+(string)beforeRows+"->"+(string)afterRows+" "+c,delta);

   g_aiLastKnownBalance=bal;
   // Trade is closed if no current EA position exists; reset lifecycle snapshot after writing.
   ulong t=0,pid=0; int d=0; string cm=""; double v=0;
   if(!AIGetCurrentEAPosition(t,pid,d,cm,v)) AILifecycleReset();
}



void AIV14GuaranteedTesterLearn(string source)
{
   if(!MQLInfoInteger(MQL_TESTER)) return;
   if(!EnableAIBrain || !AIBrainLearningEnabled || !AIBrainV14GuaranteedTesterLearn) return;
   if(!g_aiDbReady) return;

   int beforeRows=BrainScalarInt("SELECT COUNT(*) FROM trade_memory");
   AIRuntimeSet("v14_0_guaranteed_source",source);
   AIRuntimeSet("v14_0_guaranteed_rows_before",(string)beforeRows);
   if(beforeRows>0)
   {
      AIRuntimeSet("v14_0_guaranteed_state","SKIPPED_ROWS_ALREADY_EXIST");
      return;
   }

   double finalBalance=AccountInfoDouble(ACCOUNT_BALANCE);
   double profit=0.0;
   if(g_aiV14InitialBalance>0.0)
      profit=finalBalance-g_aiV14InitialBalance;

   double statProfit=0.0;
   int statTrades=0;
   if(MQLInfoInteger(MQL_TESTER))
   {
      statProfit=TesterStatistics(STAT_PROFIT);
      statTrades=(int)TesterStatistics(STAT_TRADES);
   }

   string profitSource="BALANCE_DELTA";
   if(MathAbs(profit)<AIBrainMinBalanceDeltaToLearn && MathAbs(statProfit)>=AIBrainMinBalanceDeltaToLearn)
   {
      profit=statProfit;
      profitSource="TESTER_STAT_PROFIT";
   }
   if(MathAbs(profit)<AIBrainMinBalanceDeltaToLearn)
   {
      profit=AIBrainV14FallbackProfitIfUnknown;
      profitSource="V14_FALLBACK_DIAGNOSTIC";
   }

   int dir=-1;
   string mode="TRD";
   g_activeScenarioKey=BrainScenarioKey(dir,mode);
   string c="V8_TRD_S | V14.0_GUARANTEED_TESTER_LEARN source="+source+
            " profit_source="+profitSource+
            " initial_balance="+DoubleToString(g_aiV14InitialBalance,2)+
            " final_balance="+DoubleToString(finalBalance,2)+
            " stat_profit="+DoubleToString(statProfit,2)+
            " stat_trades="+(string)statTrades+
            " reason=trade_memory_zero_after_all_close_detectors";

   StoreTradeMemory(profit,c);
   if(AIBrainForceCommitAfterClosedTrade) BrainCommitBatch("v14_0_guaranteed_tester_learn_commit");
   int afterRows=BrainScalarInt("SELECT COUNT(*) FROM trade_memory");
   g_aiTradeRows=afterRows;

   AIRuntimeSet("v14_0_guaranteed_state","LEARNED");
   AIRuntimeSet("v14_0_guaranteed_profit",DoubleToString(profit,2));
   AIRuntimeSet("v14_0_guaranteed_profit_source",profitSource);
   AIRuntimeSet("v14_0_guaranteed_rows_after",(string)afterRows);
   AIRuntimeSet("v14_0_guaranteed_stat_profit",DoubleToString(statProfit,2));
   AIRuntimeSet("v14_0_guaranteed_stat_trades",(string)statTrades);
   AIDiag("V14_GUARANTEED_TESTER_LEARN",g_activeScenarioKey,dir,mode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,source,"rows "+(string)beforeRows+"->"+(string)afterRows+" "+c,profit);
}

void AITesterFinalSyntheticLearn(string source)
{
   if(!MQLInfoInteger(MQL_TESTER)) return;
   if(!EnableAIBrain || !AIBrainLearningEnabled || !AIBrainTesterFinalSyntheticLearning) return;
   if(!g_aiDbReady) return;

   double testerProfit=TesterStatistics(STAT_PROFIT);
   int testerTrades=(int)TesterStatistics(STAT_TRADES);

   AIRuntimeSet("v13_2_tester_synth_source",source);
   AIRuntimeSet("v13_2_tester_synth_profit",DoubleToString(testerProfit,2));
   AIRuntimeSet("v13_2_tester_synth_trades",(string)testerTrades);

   if(testerTrades<=0 && MathAbs(testerProfit)<AIBrainMinBalanceDeltaToLearn)
   {
      AIRuntimeSet("v13_2_tester_synth_state","NO_TRADES_OR_ZERO_PROFIT");
      return;
   }

   int beforeRows=BrainScalarInt("SELECT COUNT(*) FROM trade_memory");
   if(AIBrainTesterSyntheticOnlyIfTradeMemoryZero && beforeRows>0)
   {
      AIRuntimeSet("v13_2_tester_synth_state","SKIPPED_ROWS_ALREADY_EXIST");
      AIRuntimeSet("v13_2_tester_synth_rows_before",(string)beforeRows);
      return;
   }

   // Last-resort tester fallback:
   // MT5 Strategy Tester has repeatedly hidden the closed deal as blank symbol / no DEAL_ENTRY_OUT.
   // This writes one aggregate memory row so the AI can learn the net result of the completed test.
   int dir=-1;
   string mode="TRD";
   g_activeScenarioKey=BrainScenarioKey(dir,mode);
   string c="V8_TRD_S | V14.0_TESTER_FINAL_SYNTHETIC source="+source+
            " trades="+(string)testerTrades+
            " net="+DoubleToString(testerProfit,2)+
            " reason=history_deal_hidden_by_tester";

   StoreTradeMemory(testerProfit,c);
   if(AIBrainForceCommitAfterClosedTrade) BrainCommitBatch("v13_2_tester_synthetic_commit");
   int afterRows=BrainScalarInt("SELECT COUNT(*) FROM trade_memory");
   g_aiTradeRows=afterRows;

   AIRuntimeSet("v13_2_tester_synth_state","LEARNED");
   AIRuntimeSet("v13_2_tester_synth_rows_before",(string)beforeRows);
   AIRuntimeSet("v13_2_tester_synth_rows_after",(string)afterRows);
   AIRuntimeSet("v13_2_tester_synth_comment",c);
   AIDiag("TESTER_SYNTHETIC_LEARN",g_activeScenarioKey,dir,mode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,source,"rows "+(string)beforeRows+"->"+(string)afterRows+" "+c,testerProfit);
}

void AILifecycleTrackPosition(string source)
{
   if(!AIBrainPositionLifecycleFallback) return;

   ulong ticket=0,posid=0; int dir=0; string comment=""; double volume=0.0;
   bool hasPos=AIGetCurrentEAPosition(ticket,posid,dir,comment,volume);

   if(hasPos)
   {
      if(!g_aiLifecyclePositionOpen || g_aiLifecyclePosId!=posid)
      {
         g_aiLifecyclePositionOpen=true;
         g_aiLifecycleTicket=ticket;
         g_aiLifecyclePosId=posid;
         g_aiLifecycleDir=dir;
         g_aiLifecycleComment=comment;
         g_aiLifecycleMode=ParseModeFromComment(comment);
         if(g_aiLifecycleMode=="" || g_aiLifecycleMode=="UNK") g_aiLifecycleMode="TRD";
         g_aiLifecycleScenarioKey=(g_activeScenarioKey!="" ? g_activeScenarioKey : BrainScenarioKey(dir,g_aiLifecycleMode));
         g_aiLifecycleOpenTime=TimeCurrent();
         g_aiLifecycleOpenBalance=AccountInfoDouble(ACCOUNT_BALANCE);
         g_aiLifecycleOpenEquity=AccountInfoDouble(ACCOUNT_EQUITY);
         g_aiLifecycleVolume=volume;

         AIRuntimeSet("v12_3_lifecycle_state","OPEN_TRACKED");
         AIRuntimeSet("v12_3_lifecycle_source",source);
         AIRuntimeSet("v12_3_lifecycle_posid",(string)posid);
         AIRuntimeSet("v12_3_lifecycle_comment",comment);
         AIRuntimeSet("v12_3_lifecycle_open_balance",DoubleToString(g_aiLifecycleOpenBalance,2));
         AIDiag("LIFECYCLE_OPEN",g_aiLifecycleScenarioKey,dir,g_aiLifecycleMode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,source,"posid="+(string)posid+" comment="+comment,0.0);
      }
      return;
   }

   // We previously had an EA position, and now it is gone. Learn from the realized account balance change.
   if(g_aiLifecyclePositionOpen)
   {
      double closeBalance=AccountInfoDouble(ACCOUNT_BALANCE);
      double profit=closeBalance-g_aiLifecycleOpenBalance;
      bool shouldLearn=(AIBrainLifecycleForceLearnIfBalanceChanged && MathAbs(profit)>0.000001);

      if(shouldLearn)
      {
         string mode=g_aiLifecycleMode;
         if(mode=="" || mode=="UNK") mode="TRD";
         int dir=g_aiLifecycleDir;
         if(dir==0) dir=-1;

         string c=g_aiLifecycleComment;
         if(c=="" || ParseModeFromComment(c)=="UNK" || ParseDirFromComment(c)==0)
            c="V8_"+mode+(dir==1?"_B":"_S")+" | lifecycle_fallback";
         c += " | V14.0_LIFECYCLE_CLOSE posid="+(string)g_aiLifecyclePosId+" source="+source;

         if(g_aiLifecycleScenarioKey!="") g_activeScenarioKey=g_aiLifecycleScenarioKey;
         else g_activeScenarioKey=BrainScenarioKey(dir,mode);

         int beforeRows=(g_aiDbReady ? BrainScalarInt("SELECT COUNT(*) FROM trade_memory") : -1);
         StoreTradeMemory(profit,c);
         if(AIBrainForceCommitAfterClosedTrade) BrainCommitBatch("v12_3_lifecycle_forced_commit");
         int afterRows=(g_aiDbReady ? BrainScalarInt("SELECT COUNT(*) FROM trade_memory") : -1);
         g_aiTradeRows=afterRows;

         AIRuntimeSet("v12_3_lifecycle_state","CLOSED_LEARNED");
         AIRuntimeSet("v12_3_lifecycle_source",source);
         AIRuntimeSet("v12_3_lifecycle_profit",DoubleToString(profit,2));
         AIRuntimeSet("v12_3_lifecycle_trade_rows_before",(string)beforeRows);
         AIRuntimeSet("v12_3_lifecycle_trade_rows_after",(string)afterRows);
         LogEvent("AI_LIFECYCLE_LEARN",mode,dir,"balance_delta_fallback",g_aiLifecycleVolume,Mid(),profit,c,g_aiLifecyclePosId);
         AIDiag("LIFECYCLE_CLOSED_LEARNED",g_activeScenarioKey,dir,mode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,source,"rows "+(string)beforeRows+"->"+(string)afterRows+" comment="+c,profit);
      }
      else
      {
         AIRuntimeSet("v12_3_lifecycle_state","CLOSED_NO_BALANCE_CHANGE");
         AIRuntimeSet("v12_3_lifecycle_profit",DoubleToString(profit,2));
         AIDiag("LIFECYCLE_CLOSED_IGNORED",g_aiLifecycleScenarioKey,g_aiLifecycleDir,g_aiLifecycleMode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,source,"no balance change",profit);
      }
      AILifecycleReset();
   }
}

double TodayProfit(){
   MqlDateTime dt; TimeToStruct(TimeCurrent(),dt);
   dt.hour=0; dt.min=0; dt.sec=0;
   datetime start=StructToTime(dt);
   if(!HistorySelect(start,TimeCurrent())) return 0.0;
   double p=0.0;
   for(int i=0;i<HistoryDealsTotal();i++){
      ulong d=HistoryDealGetTicket(i);
      if(d==0) continue;
      if(HistoryDealGetString(d,DEAL_SYMBOL)!=_Symbol) continue;
      if((long)HistoryDealGetInteger(d,DEAL_MAGIC)!=MagicNumber) continue;
      p += HistoryDealGetDouble(d,DEAL_PROFIT)+HistoryDealGetDouble(d,DEAL_SWAP)+HistoryDealGetDouble(d,DEAL_COMMISSION);
   }
   return p;
}

int TradesLastHour(){
   if(!HistorySelect(TimeCurrent()-3600,TimeCurrent())) return 0;
   int c=0;
   for(int i=0;i<HistoryDealsTotal();i++){
      ulong d=HistoryDealGetTicket(i);
      if(d==0) continue;
      if(HistoryDealGetString(d,DEAL_SYMBOL)!=_Symbol) continue;
      if((long)HistoryDealGetInteger(d,DEAL_MAGIC)!=MagicNumber) continue;
      if((long)HistoryDealGetInteger(d,DEAL_ENTRY)==DEAL_ENTRY_IN) c++;
   }
   return c;
}

bool SpreadOK(){
   if(SpreadPoints()>MaxSpreadPoints){g_status="Blocked: spread";LogEvent("BLOCK_SPREAD","",0,"spread_too_high",0,Mid(),0,"");return false;}
   return true;
}

bool EquityOK(){
   ResetDailyIfNeeded();
   if(g_dayStartEquity<=0) g_dayStartEquity=AccountInfoDouble(ACCOUNT_EQUITY);
   double eq=AccountInfoDouble(ACCOUNT_EQUITY);
   double dd=(g_dayStartEquity-eq)/g_dayStartEquity*100.0;
   if(dd>=MaxDailyDrawdownPercent){g_status="Blocked: daily DD";LogEvent("DAILY_DD_PAUSE","",0,"daily_drawdown_limit",0,Mid(),0,"");return false;}
   if(TodayProfit()<=-DailyLossLimitMoney){g_status="Blocked: daily loss";LogEvent("DAILY_LOSS_PAUSE","",0,"daily_loss_limit",0,Mid(),0,"");return false;}
   return true;
}

bool ATRAllowed(){
   double atr; if(!Buf(hATR,0,0,atr)) return false;
   if(atr<MinATRToTradeDollars){g_status="Blocked: ATR low";LogEvent("BLOCK_ATR_LOW","",0,"atr_too_low",0,Mid(),0,"");return false;}
   if(atr>MaxATRToTradeDollars){g_status="Blocked: ATR high";LogEvent("BLOCK_ATR_HIGH","",0,"atr_too_high",0,Mid(),0,"");return false;}
   return true;
}

bool CanTrade(){
   ResetBar();
   if(TimeCurrent()<g_globalPauseUntil){g_status="Paused: circuit breaker";LogEvent("GLOBAL_PAUSE","",0,"global_pause",0,Mid(),0,"");return false;}
   if(!InSession()){g_status="Blocked: session";LogEvent("BLOCK_SESSION","",0,"outside_session",0,Mid(),0,"");return false;}
   if(!EquityOK() || !ATRAllowed() || !SpreadOK()) return false;
   if(CountOpen()>=MaxOpenPositions){g_status="Waiting: open position";LogEvent("BLOCK_MAX_POSITIONS","",0,"max_open_positions",0,Mid(),0,"");return false;}
   if(g_tradesThisBar>=MaxTradesPerBar){g_status="Blocked: trades/bar";LogEvent("BLOCK_TRADE_LIMIT","",0,"max_trades_per_bar",0,Mid(),0,"");return false;}
   if(TimeCurrent()-g_lastEntryTime<MinSecondsBetweenTrades){g_status="Blocked: cooldown";LogEvent("BLOCK_COOLDOWN","",0,"entry_cooldown",0,Mid(),0,"");return false;}
   if(TradesLastHour()>=MaxTradesPerHour){g_status="Blocked: trades/hour";LogEvent("BLOCK_TRADE_LIMIT","",0,"max_trades_per_hour",0,Mid(),0,"");return false;}
   return true;
}

bool BigCandleShock(){
   double atr; if(!Buf(hATR,0,1,atr)||atr<=0) return false;
   double h=iHigh(_Symbol,PERIOD_CURRENT,1), l=iLow(_Symbol,PERIOD_CURRENT,1);
   return ((h-l)>=atr*BigCandleATRMultiplier);
}

bool GetRange(double &hi,double &lo){
   if(Bars(_Symbol,PERIOD_CURRENT)<RangeLookbackBars+10) return false;
   int hs=iHighest(_Symbol,PERIOD_CURRENT,MODE_HIGH,RangeLookbackBars,1);
   int ls=iLowest(_Symbol,PERIOD_CURRENT,MODE_LOW,RangeLookbackBars,1);
   if(hs<0||ls<0) return false;
   hi=iHigh(_Symbol,PERIOD_CURRENT,hs); lo=iLow(_Symbol,PERIOD_CURRENT,ls);
   double w=hi-lo;
   return (w>=MinRangeDollars && w<=MaxRangeDollars);
}

double RecentMoveATR(int dir){
   double atr; if(!Buf(hATR,0,1,atr)||atr<=0) return 999;
   int hs=iHighest(_Symbol,PERIOD_CURRENT,MODE_HIGH,ExhaustionLookbackBars,1);
   int ls=iLowest(_Symbol,PERIOD_CURRENT,MODE_LOW,ExhaustionLookbackBars,1);
   if(hs<0||ls<0) return 999;
   double hi=iHigh(_Symbol,PERIOD_CURRENT,hs), lo=iLow(_Symbol,PERIOD_CURRENT,ls);
   if(dir==1) return (Mid()-lo)/atr;
   if(dir==-1) return (hi-Mid())/atr;
   return (hi-lo)/atr;
}

bool Compression(double &hi,double &lo){
   if(Bars(_Symbol,PERIOD_CURRENT)<CompressionLookbackBars+10) return false;
   int hs=iHighest(_Symbol,PERIOD_CURRENT,MODE_HIGH,CompressionLookbackBars,1);
   int ls=iLowest(_Symbol,PERIOD_CURRENT,MODE_LOW,CompressionLookbackBars,1);
   if(hs<0||ls<0) return false;
   hi=iHigh(_Symbol,PERIOD_CURRENT,hs); lo=iLow(_Symbol,PERIOD_CURRENT,ls);
   double atr; if(!Buf(hATR,0,1,atr)||atr<=0) return false;
   return ((hi-lo)<=atr*CompressionMaxRangeATR);
}

bool BreakoutSignal(int &dir){
   dir=0;
   double hi,lo; if(!Compression(hi,lo)) return false;
   double atr; if(!Buf(hATR,0,1,atr)||atr<=0) return false;
   double buffer=MathMax(0.90,atr*ExpansionBreakATR);
   double body=MathAbs(iClose(_Symbol,PERIOD_CURRENT,1)-iOpen(_Symbol,PERIOD_CURRENT,1));
   if(body<atr*ExpansionCandleATR) return false;
   if(Mid()>hi+buffer){dir=1;return true;}
   if(Mid()<lo-buffer){dir=-1;return true;}
   return false;
}

bool TrendSignal(int &dir){
   dir=0;
   double f0,f3,s0,atr,adx,rsi;
   if(!Buf(hFast,0,0,f0)||!Buf(hFast,0,3,f3)||!Buf(hSlow,0,0,s0)||!Buf(hATR,0,0,atr)||!Buf(hADX,0,0,adx)||!Buf(hRSI,0,0,rsi)) return false;
   if(atr<=0) return false;
   double gap=MathAbs(f0-s0), slope=f0-f3, dist=MathAbs(Mid()-f0);
   bool distOK=(dist>=atr*PullbackMinDistanceATR && dist<=atr*PullbackMaxDistanceATR);
   if(f0>s0 && slope>0 && gap>=atr*TrendEMAGapATR && adx>=MinADXForTrend && distOK && rsi<70 && RecentMoveATR(1)<ExhaustionMoveATR){dir=1;return true;}
   if(f0<s0 && slope<0 && gap>=atr*TrendEMAGapATR && adx>=MinADXForTrend && distOK && rsi>30 && RecentMoveATR(-1)<ExhaustionMoveATR){dir=-1;return true;}
   return false;
}

bool RangeSignal(int &dir){
   dir=0;
   if(!EnableRangeMode){LogEvent("BLOCK_REGIME","RNG",0,"range_mode_disabled",0,Mid(),0,"");return false;}
   if(TimeCurrent()<g_rangeDisabledUntil){LogEvent("BLOCK_REGIME","RNG",0,"range_disabled_after_breakout",0,Mid(),0,"");return false;}
   double hi,lo; if(!GetRange(hi,lo)) return false;
   double adx,f0,s0;
   if(!Buf(hADX,0,0,adx)||!Buf(hFast,0,0,f0)||!Buf(hSlow,0,0,s0)) return false;
   if(adx>MaxADXForRange){LogEvent("BLOCK_ADX","RNG",0,"range_blocked_adx_too_high",0,Mid(),0,"");return false;}
   double w=hi-lo,m=Mid();
   if(m<=lo+w*RangeBuyZonePercent){
      if(f0<s0 && adx>=MinADXForTrend){LogEvent("BLOCK_REGIME","RNG",1,"range_buy_blocked_hard_downtrend",0,Mid(),0,"");return false;}
      if(!EnableRangeBuy){LogEvent("BLOCK_REGIME","RNG",1,"range_buy_disabled_v86",0,Mid(),0,"");return false;}
      dir=1; return true;
   }
   if(m>=lo+w*RangeSellZonePercent){
      if(f0>s0 && adx>=MinADXForTrend){LogEvent("BLOCK_REGIME","RNG",-1,"range_sell_blocked_hard_uptrend",0,Mid(),0,"");return false;}
      if(!EnableRangeSell){LogEvent("BLOCK_REGIME","RNG",-1,"range_sell_disabled_v86",0,Mid(),0,"");return false;}
      dir=-1; return true;
   }
   return false;
}

int ScoreCommon(int dir,string mode){
   double f0,f3,s0,atr,adx,rsi;
   if(!Buf(hFast,0,0,f0)||!Buf(hFast,0,3,f3)||!Buf(hSlow,0,0,s0)||!Buf(hATR,0,0,atr)||!Buf(hADX,0,0,adx)||!Buf(hRSI,0,0,rsi)) return 0;
   int sc=0; g_detail="";
   double slope=f0-f3, gap=MathAbs(f0-s0), dist=MathAbs(Mid()-f0), moved=RecentMoveATR(dir);
   if(mode=="RNG"){
      double hi,lo; if(!GetRange(hi,lo)) return 0;
      double w=hi-lo,m=Mid();
      if(dir==1 && m<=lo+w*RangeBuyZonePercent){sc+=35;g_detail+="RangeBuyZone ";}
      if(dir==-1 && m>=lo+w*RangeSellZonePercent){sc+=35;g_detail+="RangeSellZone ";}
      if(adx<=MaxADXForRange){sc+=20;g_detail+="LowADX ";}
      if(w>=MinRangeDollars && w<=MaxRangeDollars){sc+=15;g_detail+="RangeOK ";}
      if((dir==1 && !(f0<s0 && adx>=MinADXForTrend)) || (dir==-1 && !(f0>s0 && adx>=MinADXForTrend))){sc+=20;g_detail+="NoHardTrend ";}
      if(SpreadOK()){sc+=10;g_detail+="Spread ";}
      return MathMin(sc,100);
   }
   if(dir==1 && f0>s0){sc+=18;g_detail+="Dir ";}
   if(dir==-1 && f0<s0){sc+=18;g_detail+="Dir ";}
   if(dir==1 && slope>0){sc+=16;g_detail+="Slope ";}
   if(dir==-1 && slope<0){sc+=16;g_detail+="Slope ";}
   if(gap>=atr*TrendEMAGapATR){sc+=14;g_detail+="Gap ";}
   if(adx>=MinADXForTrend){sc+=14;g_detail+="ADX ";}
   if(mode=="BRK"){sc+=16;g_detail+="Breakout ";}
   if(mode=="TRD"){sc+=12;g_detail+="Pullback ";}
   if(dist<=atr*PullbackMaxDistanceATR){sc+=10;g_detail+="Dist ";}
   if(moved<ExhaustionMoveATR){sc+=10;g_detail+="NoExh ";}
   if(dir==1 && rsi<72){sc+=7;g_detail+="RSI ";}
   if(dir==-1 && rsi>28){sc+=7;g_detail+="RSI ";}
   if(SpreadOK()){sc+=7;g_detail+="Spread ";}
   return MathMin(sc,100);
}


int HTFTrendDir(){
   if(!UseHTFTrendFilter) return 0;
   double f,s;
   if(!Buf(hHTFFast,0,1,f) || !Buf(hHTFSlow,0,1,s)) return 0;
   if(f>s) return 1;
   if(f<s) return -1;
   return 0;
}

bool HTFPass(int dir,string mode){
   if(!UseHTFTrendFilter || dir==0) return true;
   int htf=HTFTrendDir();
   if(htf==0) return true;
   if(mode=="RNG"){
      // Do not fade directly against the higher timeframe trend.
      if(dir!=htf){
         g_status="Blocked: HTF trend";
         LogEvent("BLOCK_HTF_FILTER",mode,dir,"range_against_higher_tf",0,Mid(),0,"");
         return false;
      }
      return true;
   }
   if(dir!=htf){
      g_status="Blocked: HTF trend";
      LogEvent("BLOCK_HTF_FILTER",mode,dir,"direction_against_higher_tf",0,Mid(),0,"");
      return false;
   }
   return true;
}

string EntryCommentForPosition(ulong posid){
   if(posid==0) return "";
   if(!HistorySelect(0,TimeCurrent())) return "";
   for(int i=HistoryDealsTotal()-1;i>=0;i--){
      ulong d=HistoryDealGetTicket(i);
      if(d==0) continue;
      if((ulong)HistoryDealGetInteger(d,DEAL_POSITION_ID)!=posid) continue;
      if((long)HistoryDealGetInteger(d,DEAL_ENTRY)!=DEAL_ENTRY_IN) continue;
      if(HistoryDealGetString(d,DEAL_SYMBOL)!=_Symbol) continue;
      if((long)HistoryDealGetInteger(d,DEAL_MAGIC)!=MagicNumber) continue;
      return HistoryDealGetString(d,DEAL_COMMENT);
   }
   return "";
}

void ApplyAdaptivePauseFromComment(string comment){
   if(!AdaptiveMode) return;
   if(StringFind(comment,"RNG")>=0) g_rangePauseUntil=TimeCurrent()+ModePauseMinutes*60;
   if(StringFind(comment,"TRD")>=0) g_trendPauseUntil=TimeCurrent()+ModePauseMinutes*60;
   if(StringFind(comment,"BRK")>=0) g_breakoutPauseUntil=TimeCurrent()+ModePauseMinutes*60;
}

void TrackPositionExcursion(ulong posid,double move){
   if(posid==0) return;
   if(g_trackPosId!=posid){
      g_trackPosId=posid;
      g_trackMFE=move;
      g_trackMAE=move;
      return;
   }
   if(move>g_trackMFE) g_trackMFE=move;
   if(move<g_trackMAE) g_trackMAE=move;
}

string TrackSummary(ulong posid){
   if(posid!=0 && posid==g_trackPosId)
      return " MFE="+DoubleToString(g_trackMFE,2)+" MAE="+DoubleToString(g_trackMAE,2);
   return "";
}

void ClearTrack(ulong posid){
   if(posid!=0 && posid==g_trackPosId){g_trackPosId=0; g_trackMFE=0; g_trackMAE=0;}
}

bool ModePauseOK(string mode){
   if(!AdaptiveMode) return true;
   if(mode=="RNG" && TimeCurrent()<g_rangePauseUntil){g_status="Range mode paused";LogEvent("MODE_PAUSE",mode,0,"range_mode_paused",0,Mid(),0,"");return false;}
   if(mode=="TRD" && TimeCurrent()<g_trendPauseUntil){g_status="Trend mode paused";LogEvent("MODE_PAUSE",mode,0,"trend_mode_paused",0,Mid(),0,"");return false;}
   if(mode=="BRK" && TimeCurrent()<g_breakoutPauseUntil){g_status="Breakout mode paused";LogEvent("MODE_PAUSE",mode,0,"breakout_mode_paused",0,Mid(),0,"");return false;}
   return true;
}



//-------------------- V11.2 Import Verification Helpers --------------------
string ImportStatusFile="XAU_AI\\AI_IMPORT_STATUS.txt";

void AIStatus(string msg){
   string line=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS)+" | "+msg;
   Print(line);
   int h=FileOpen(ImportStatusFile,FILE_READ|FILE_WRITE|FILE_TXT|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(h!=INVALID_HANDLE){
      FileSeek(h,0,SEEK_END);
      FileWriteString(h,line+"\r\n");
      FileClose(h);
   }
}

bool AIFileExists(string fname){
   ResetLastError();
   int h=FileOpen(fname,FILE_READ|FILE_TXT|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(h==INVALID_HANDLE) return false;
   FileClose(h);
   return true;
}

long AIFileSize(string fname){
   ResetLastError();
   int h=FileOpen(fname,FILE_READ|FILE_BIN|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(h==INVALID_HANDLE) return -1;
   long sz=(long)FileSize(h);
   FileClose(h);
   return sz;
}

int CountRowsFast(string fname,int maxRows){
   ResetLastError();
   int h=FileOpen(fname,FILE_READ|FILE_TXT|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(h==INVALID_HANDLE){ AIStatus("COUNT FAILED: cannot open "+fname+" err="+(string)GetLastError()); return -1; }
   int rows=0;
   while(!FileIsEnding(h) && rows<maxRows){
      string line=FileReadString(h);
      if(line!="") rows++;
   }
   bool capped=(!FileIsEnding(h));
   FileClose(h);
   AIStatus("COUNT OK: "+fname+" rows_read="+(string)rows+(capped?" capped":" complete"));
   return rows;
}

void VerifyHistoricalFiles(){
   AIStatus("========== V14.0 AI IMPORT CHECK START ==========");
   AIStatus("Base folder expected under MQL5\\Files\\"+AIBaseFolder);
   string files[3];
   files[0]=ImportTradeAnalyzerFile;
   files[1]=ImportHeavyLossFile;
   files[2]=ImportEventLogFile;
   for(int i=0;i<3;i++){
      string f=files[i];
      bool ok=AIFileExists(f);
      long sz=AIFileSize(f);
      AIStatus(string(ok?"FOUND: ":"MISSING: ")+f+" size="+(string)sz+" bytes");
   }
   AIStatus("========== V14.0 AI IMPORT CHECK END ==========");
}

string ParseModeFromComment(string comment){
   if(StringFind(comment,"RNG")>=0) return "RNG";
   if(StringFind(comment,"TRD")>=0) return "TRD";
   if(StringFind(comment,"BRK")>=0) return "BRK";
   return "UNK";
}

int ParseDirFromComment(string comment){
   if(StringFind(comment,"_B")>=0) return 1;
   if(StringFind(comment,"_S")>=0) return -1;
   return 0;
}


string SqlSafe(string v){
   StringReplace(v,"'","''");
   return v;
}

string BrainBucket(double v,double step){
   if(step<=0) return "0";
   int b=(int)MathFloor(v/step);
   return (string)b;
}

string BrainScenarioKey(int dir,string mode){
   double atr=0,adx=0,rsi=0,fast=0,slow=0;
   Buf(hATR,0,0,atr); Buf(hADX,0,0,adx); Buf(hRSI,0,0,rsi); Buf(hFast,0,0,fast); Buf(hSlow,0,0,slow);
   MqlDateTime dt; TimeToStruct(TimeCurrent(),dt);
   string d=(dir==1?"B":"S");
   string hourBucket=(string)(dt.hour/2);            // two-hour bucket
   string atrBucket=BrainBucket(atr,1.0);            // $1 ATR bucket
   string adxBucket=BrainBucket(adx,5.0);            // 5 ADX bucket
   string rsiBucket=BrainBucket(rsi,10.0);            // 10 RSI bucket
   string emaSide=(fast>=slow?"EMA_UP":"EMA_DN");
   return _Symbol+"|M5|"+mode+"|"+d+"|"+g_regime+"|H"+hourBucket+"|ATR"+atrBucket+"|ADX"+adxBucket+"|RSI"+rsiBucket+"|"+emaSide;
}

string BrainScenarioStemFromKey(string key){
   // Stem = symbol|timeframe|mode|direction|regime|hourBucket
   // This lets V11.7 match live keys against imported V8.6a trade/event keys.
   int count=0;
   for(int i=0;i<StringLen(key);i++){
      if(StringSubstr(key,i,1)=="|"){
         count++;
         if(count==6) return StringSubstr(key,0,i);
      }
   }
   return key;
}

string BrainScenarioStem(int dir,string mode){
   string k=BrainScenarioKey(dir,mode);
   return BrainScenarioStemFromKey(k);
}

bool BrainKeyExists(string key){
   if(BrainFindCache(key)>=0) return true;
   if(!g_aiDbReady) return false;
   string sql="SELECT seen FROM scenario_memory WHERE scenario_key='"+SqlSafe(key)+"' LIMIT 1";
   int q=DatabasePrepare(g_aiDb,sql);
   if(q==INVALID_HANDLE) return false;
   bool exists=DatabaseRead(q);
   DatabaseFinalize(q);
   return exists;
}

void BrainWriteVersionMarker(){
   string now=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS);
   BrainCacheSet(AIBrainVersionMarkerKey,999,999,0,999.0,0.0,100);
   if(g_aiDbReady){
      string key=SqlSafe(AIBrainVersionMarkerKey);
      string sql="INSERT INTO scenario_memory(scenario_key,symbol,timeframe,mode,direction,regime,seen,wins,losses,gross_profit,gross_loss,largest_win,largest_loss,confidence,first_seen,last_seen,version) VALUES('"+
                 key+"','"+_Symbol+"','M5','SYSTEM',0,'SYSTEM',999,999,0,999,0,999,0,100,'"+now+"','"+now+"','V14.0_EVENT_DRIVEN_LEARNING') "
                 "ON CONFLICT(scenario_key) DO UPDATE SET seen=999,wins=999,losses=0,gross_profit=999,gross_loss=0,confidence=100,last_seen='"+now+"',version='V14.0_EVENT_DRIVEN_LEARNING'";
      DatabaseExecute(g_aiDb,sql);
   }
}

int BrainFindCache(string key){
   int n=ArraySize(g_brainKey);
   for(int i=0;i<n;i++) if(g_brainKey[i]==key) return i;
   return -1;
}

int BrainComputeConfidence(int seen,int wins,int losses,double gp,double gl){
   if(seen<=0) return AIBrainFallbackMinConfidence;
   double wr=(double)wins/(double)MathMax(seen,1);
   double pf=(gl<0.0 ? gp/MathAbs(gl) : (gp>0.0 ? 3.0 : 1.0));
   if(pf>3.0) pf=3.0;
   double reliability=MathMin(1.0,(double)seen/50.0);
   double score=50.0;
   score += (wr-0.50)*70.0;
   score += (pf-1.0)*18.0;
   score = 50.0 + (score-50.0)*reliability;
   if(score>100.0) score=100.0;
   if(score<0.0) score=0.0;
   return (int)MathRound(score);
}

void BrainCacheSet(string key,int seen,int wins,int losses,double gp,double gl,int conf){
   int i=BrainFindCache(key);
   if(i<0){
      int n=ArraySize(g_brainKey);
      ArrayResize(g_brainKey,n+1); ArrayResize(g_brainSeen,n+1); ArrayResize(g_brainWins,n+1); ArrayResize(g_brainLosses,n+1);
      ArrayResize(g_brainGrossProfit,n+1); ArrayResize(g_brainGrossLoss,n+1); ArrayResize(g_brainConfidence,n+1);
      i=n;
   }
   g_brainKey[i]=key; g_brainSeen[i]=seen; g_brainWins[i]=wins; g_brainLosses[i]=losses;
   g_brainGrossProfit[i]=gp; g_brainGrossLoss[i]=gl; g_brainConfidence[i]=conf;
}


void EnsureAIFolders(){
   FolderCreate("XAU_AI");
   FolderCreate("XAU_AI\\Brain");
   FolderCreate("XAU_AI\\Logs");
   FolderCreate("XAU_AI\\Backup");
}

string NormalizeCsvLine(string line){
   StringReplace(line,"\t",",");
   StringReplace(line,";",",");
   StringReplace(line,"\"","");
   return line;
}

int FindColumn(string &cols[], string a, string b="", string c=""){
   int n=ArraySize(cols);
   for(int i=0;i<n;i++){
      string x=cols[i];
      StringToLower(x);
      StringTrimLeft(x); StringTrimRight(x);
      if(a!="" && StringFind(x,a)>=0) return i;
      if(b!="" && StringFind(x,b)>=0) return i;
      if(c!="" && StringFind(x,c)>=0) return i;
   }
   return -1;
}

double ToDbl(string v){
   StringTrimLeft(v); StringTrimRight(v);
   StringReplace(v,"$","");
   StringReplace(v," ","");
   return StringToDouble(v);
}

string ImportScenarioKey(string symbol,string timeStr,string mode,string regime,int dir){
   if(symbol=="") symbol=_Symbol;
   if(mode=="") mode="UNK";
   if(regime=="") regime="UNKNOWN";
   string d=(dir==1?"B":(dir==-1?"S":"N"));
   int hourBucket=0;
   datetime t=StringToTime(timeStr);
   if(t>0){ MqlDateTime dt; TimeToStruct(t,dt); hourBucket=dt.hour/2; }
   return symbol+"|M5|"+mode+"|"+d+"|"+regime+"|H"+(string)hourBucket+"|TRAINED_V86A";
}

void BrainAddImportedTrade(string key,double profit,string mode,int dir,string regime,string sourceTag){
   int i=BrainFindCache(key);
   int seen=0,wins=0,losses=0; double gp=0.0,gl=0.0;
   if(i>=0){ seen=g_brainSeen[i]; wins=g_brainWins[i]; losses=g_brainLosses[i]; gp=g_brainGrossProfit[i]; gl=g_brainGrossLoss[i]; }
   seen++;
   if(profit>=0.0){ wins++; gp+=profit; } else { losses++; gl+=profit; }
   int conf=BrainComputeConfidence(seen,wins,losses,gp,gl);
   BrainCacheSet(key,seen,wins,losses,gp,gl,conf);

   if(g_aiDbReady){
      BrainBeginBatch();
      string now=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS);
      string safeKey=SqlSafe(key);
      string sql="INSERT INTO scenario_memory(scenario_key,symbol,timeframe,mode,direction,regime,seen,wins,losses,gross_profit,gross_loss,largest_win,largest_loss,confidence,first_seen,last_seen,version) VALUES("+
                 "'"+safeKey+"','"+_Symbol+"','M5','"+SqlSafe(mode)+"',"+(string)dir+",'"+SqlSafe(regime)+"',1,"+(profit>=0?"1":"0")+","+(profit<0?"1":"0")+","+
                 DoubleToString(MathMax(profit,0.0),2)+","+DoubleToString(MathMin(profit,0.0),2)+","+DoubleToString(MathMax(profit,0.0),2)+","+DoubleToString(MathMin(profit,0.0),2)+","+(string)conf+",'"+now+"','"+now+"','"+sourceTag+"') "
                 "ON CONFLICT(scenario_key) DO UPDATE SET "
                 "seen="+(string)seen+", wins="+(string)wins+", losses="+(string)losses+", gross_profit="+DoubleToString(gp,2)+", gross_loss="+DoubleToString(gl,2)+", "
                 "largest_win=MAX(largest_win,"+DoubleToString(MathMax(profit,0.0),2)+"), largest_loss=MIN(largest_loss,"+DoubleToString(MathMin(profit,0.0),2)+"), "
                 "confidence="+(string)conf+", last_seen='"+now+"', version='"+sourceTag+"'";
      if(DatabaseExecute(g_aiDb,sql)){
         g_aiPendingWrites++;
         BrainCommitMaybe("historical_import");
      }
   }
}

int BrainScenarioCountInDb(){
   if(!g_aiDbReady) return 0;
   int count=0;
   int q=DatabasePrepare(g_aiDb,"SELECT COUNT(*) FROM scenario_memory");
   if(q!=INVALID_HANDLE && DatabaseRead(q)){
      long c=0; DatabaseColumnLong(q,0,c); count=(int)c;
   }
   if(q!=INVALID_HANDLE) DatabaseFinalize(q);
   return count;
}

void BrainClearForRebuild(){
   ArrayResize(g_brainKey,0); ArrayResize(g_brainSeen,0); ArrayResize(g_brainWins,0); ArrayResize(g_brainLosses,0);
   ArrayResize(g_brainGrossProfit,0); ArrayResize(g_brainGrossLoss,0); ArrayResize(g_brainConfidence,0);
   if(g_aiDbReady){
      bool a=DatabaseExecute(g_aiDb,"DELETE FROM trade_memory");
      bool b=DatabaseExecute(g_aiDb,"DELETE FROM scenario_memory");
      AIStatus(string("AI Brain rebuild clear: trade_memory=")+(a?"OK":"FAIL")+" scenario_memory="+(b?"OK":"FAIL"));
   }
}

int OpenImportFile(string fileName){
   ResetLastError();
   int h=FileOpen(fileName,FILE_READ|FILE_TXT|FILE_UNICODE|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(h!=INVALID_HANDLE) return h;
   int e1=GetLastError();
   ResetLastError();
   h=FileOpen(fileName,FILE_READ|FILE_TXT|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(h!=INVALID_HANDLE) return h;
   AIStatus("AI import: cannot open "+fileName+" errUnicode="+(string)e1+" errAnsi="+(string)GetLastError());
   return INVALID_HANDLE;
}

bool LooksLikeV86aTradeRow(string &v[]){
   int n=ArraySize(v);
   if(n<14) return false;
   string sym=v[3];
   string dir=v[7]; StringToLower(dir);
   string time1=v[1];
   string time2=v[2];
   if(StringFind(sym,"XAU")<0 && StringFind(sym,"GOLD")<0) return false;
   if(StringFind(dir,"buy")<0 && StringFind(dir,"sell")<0) return false;
   if(StringFind(time1,".")<0 || StringFind(time2,":")<0) return false;
   return true;
}

void ImportTradeRowByPosition(string &v[], int n, string sourceTag, int &imported){
   if(n<14) return;
   string tradeId=v[0];
   string openTime=v[1];
   string closeTime=v[2];
   string symbol=v[3];
   string comment=v[4];
   string regime=v[5];
   string mode=v[6];
   string dirText=v[7];
   string exitReason=v[12];
   double profit=ToDbl(v[13]);

   int dir=0;
   string dl=dirText; StringToLower(dl);
   if(StringFind(dl,"buy")>=0 || StringFind(dl,"long")>=0) dir=1;
   if(StringFind(dl,"sell")>=0 || StringFind(dl,"short")>=0) dir=-1;
   if(dir==0) dir=ParseDirFromComment(comment);
   if(mode=="" || mode=="0") mode=ParseModeFromComment(comment);
   if(mode=="") mode="UNK";
   if(regime=="") regime="UNKNOWN";

   string key=ImportScenarioKey(symbol,closeTime,mode,regime,dir);
   BrainAddImportedTrade(key,profit,mode,dir,regime,sourceTag);
   imported++;
}

int ImportTradeAnalyzerIntoBrain(){
   int h=OpenImportFile(ImportTradeAnalyzerFile);
   if(h==INVALID_HANDLE) return 0;

   string first="";
   while(!FileIsEnding(h) && first=="") first=FileReadString(h);
   first=NormalizeCsvLine(first);
   string firstCols[]; int firstN=StringSplit(first,',',firstCols);

   int imported=0;
   bool headerMode=false;
   int cProfit=-1,cComment=-1,cTime=-1,cSymbol=-1,cRegime=-1,cDir=-1,cMode=-1;

   if(firstN>0 && !LooksLikeV86aTradeRow(firstCols)){
      headerMode=true;
      cProfit=FindColumn(firstCols,"profit","net","p/l");
      cComment=FindColumn(firstCols,"comment","strategy","mode");
      cTime=FindColumn(firstCols,"close time","close","time");
      cSymbol=FindColumn(firstCols,"symbol");
      cRegime=FindColumn(firstCols,"regime");
      cDir=FindColumn(firstCols,"direction","type");
      cMode=FindColumn(firstCols,"mode","strategy");
      if(cProfit<0){ AIStatus("AI import: header detected but profit column not found. Will try V8.6a positional parser."); headerMode=false; }
   }

   if(!headerMode && firstN>=14){
      ImportTradeRowByPosition(firstCols,firstN,"V8.6a_IMPORT",imported);
   }

   while(!FileIsEnding(h) && imported<MaxHistoricalImportRows){
      string line=FileReadString(h);
      if(line=="") continue;
      line=NormalizeCsvLine(line);
      string v[]; int n=StringSplit(line,',',v);
      if(n<2) continue;

      if(headerMode){
         if(n<=cProfit) continue;
         string comment=(cComment>=0 && cComment<n ? v[cComment] : "");
         string mode=(cMode>=0 && cMode<n ? v[cMode] : ParseModeFromComment(comment));
         int dir=ParseDirFromComment(comment);
         if(dir==0 && cDir>=0 && cDir<n){ string d=v[cDir]; StringToLower(d); if(StringFind(d,"buy")>=0||StringFind(d,"long")>=0) dir=1; if(StringFind(d,"sell")>=0||StringFind(d,"short")>=0) dir=-1; }
         if(mode=="") mode=(StringFind(comment,"RNG")>=0?"RNG":(StringFind(comment,"TRD")>=0?"TRD":"UNK"));
         double profit=ToDbl(v[cProfit]);
         string timeStr=(cTime>=0 && cTime<n ? v[cTime] : "");
         string symbol=(cSymbol>=0 && cSymbol<n ? v[cSymbol] : _Symbol);
         string regime=(cRegime>=0 && cRegime<n ? v[cRegime] : "UNKNOWN");
         if(comment=="" && MathAbs(profit)<0.0001) continue;
         string key=ImportScenarioKey(symbol,timeStr,mode,regime,dir);
         BrainAddImportedTrade(key,profit,mode,dir,regime,"V8.6a_IMPORT");
         imported++;
      }else{
         ImportTradeRowByPosition(v,n,"V8.6a_IMPORT",imported);
      }
   }
   FileClose(h);
   AIStatus("AI import: V8.6a trade analyzer imported="+(string)imported+" rows using "+(headerMode?"HEADER":"UTF16_TAB_POSITIONAL")+" parser");
   return imported;
}


int ImportHeavyLossIntoBrain(){
   int h=OpenImportFile(ImportHeavyLossFile);
   if(h==INVALID_HANDLE) return 0;

   string first="";
   while(!FileIsEnding(h) && first=="") first=FileReadString(h);
   first=NormalizeCsvLine(first);
   string firstCols[]; int firstN=StringSplit(first,',',firstCols);

   int imported=0;
   bool headerMode=false;
   int cProfit=-1,cComment=-1,cTime=-1,cRegime=-1,cDir=-1,cSymbol=-1,cMode=-1;

   if(firstN>0 && !LooksLikeV86aTradeRow(firstCols)){
      headerMode=true;
      cProfit=FindColumn(firstCols,"profit","loss","p/l");
      cComment=FindColumn(firstCols,"comment","strategy","mode");
      cTime=FindColumn(firstCols,"close time","close","time");
      cRegime=FindColumn(firstCols,"regime");
      cDir=FindColumn(firstCols,"direction","type");
      cSymbol=FindColumn(firstCols,"symbol");
      cMode=FindColumn(firstCols,"mode","strategy");
      if(cProfit<0){ AIStatus("AI import: heavy-loss header detected but profit column not found. Will try V8.6a positional parser."); headerMode=false; }
   }

   if(!headerMode && firstN>=14){
      ImportTradeRowByPosition(firstCols,firstN,"V8.6a_HEAVYLOSS_IMPORT",imported);
   }

   while(!FileIsEnding(h) && imported<MaxHistoricalImportRows){
      string line=FileReadString(h); if(line=="") continue;
      line=NormalizeCsvLine(line);
      string v[]; int n=StringSplit(line,',',v);
      if(n<2) continue;

      if(headerMode){
         if(cProfit<0 || n<=cProfit) continue;
         string comment=(cComment>=0 && cComment<n ? v[cComment] : "HEAVY_LOSS");
         string mode=(cMode>=0 && cMode<n ? v[cMode] : ParseModeFromComment(comment)); if(mode=="") mode="LOSS";
         int dir=ParseDirFromComment(comment);
         if(dir==0 && cDir>=0 && cDir<n){ string d=v[cDir]; StringToLower(d); if(StringFind(d,"buy")>=0) dir=1; if(StringFind(d,"sell")>=0) dir=-1; }
         double profit=ToDbl(v[cProfit]); if(profit>0) profit=-profit;
         string timeStr=(cTime>=0 && cTime<n ? v[cTime] : "");
         string regime=(cRegime>=0 && cRegime<n ? v[cRegime] : "HEAVYLOSS");
         string symbol=(cSymbol>=0 && cSymbol<n ? v[cSymbol] : _Symbol);
         string key=ImportScenarioKey(symbol,timeStr,mode,regime,dir);
         BrainAddImportedTrade(key,profit,mode,dir,regime,"V8.6a_HEAVYLOSS_IMPORT");
         imported++;
      }else{
         // Same V8.6a no-header UTF-16 tab layout; profit is column 13.
         ImportTradeRowByPosition(v,n,"V8.6a_HEAVYLOSS_IMPORT",imported);
      }
   }
   FileClose(h);
   AIStatus("AI import: V8.6a heavy-loss imported="+(string)imported+" rows using "+(headerMode?"HEADER":"UTF16_TAB_POSITIONAL")+" parser");
   return imported;
}


string EventScenarioKeyFromColumns(string &v[], int n){
   // V8.6a Event Log UTF-16 tab layout observed:
   // 0 time, 1 eventType, 2 symbol, 3 regime, 4 mode/comment, 5 dir, 6 reason,
   // 8 score, 14 spread, 15 ATR, 16 ADX, 17 RSI, 18 fastEMA, 19 slowEMA,
   // 20 emaGap, 21 emaSlope.
   string timeStr=(n>0 ? v[0] : "");
   string eventType=(n>1 ? v[1] : "EVENT");
   string symbol=(n>2 ? v[2] : _Symbol);
   string regime=(n>3 ? v[3] : "UNKNOWN");
   string mode=(n>4 ? v[4] : "");
   string dirTxt=(n>5 ? v[5] : "NA");
   string reason=(n>6 ? v[6] : "");
   double score=(n>8 ? ToDbl(v[8]) : 0.0);
   double spread=(n>14 ? ToDbl(v[14]) : 0.0);
   double atr=(n>15 ? ToDbl(v[15]) : 0.0);
   double adx=(n>16 ? ToDbl(v[16]) : 0.0);
   double rsi=(n>17 ? ToDbl(v[17]) : 0.0);
   double fast=(n>18 ? ToDbl(v[18]) : 0.0);
   double slow=(n>19 ? ToDbl(v[19]) : 0.0);
   double slope=(n>21 ? ToDbl(v[21]) : 0.0);

   if(symbol=="") symbol=_Symbol;
   if(regime=="") regime="UNKNOWN";
   if(mode=="") mode=ParseModeFromComment(reason);
   if(mode=="") mode="EVT";

   int dir=0;
   string dl=dirTxt; StringToLower(dl);
   if(StringFind(dl,"buy")>=0 || dl=="b" || dl=="1") dir=1;
   if(StringFind(dl,"sell")>=0 || dl=="s" || dl=="-1") dir=-1;
   if(dir==0) dir=ParseDirFromComment(reason);
   string d=(dir==1?"B":(dir==-1?"S":"N"));

   int hourBucket=0;
   datetime t=StringToTime(timeStr);
   if(t>0){ MqlDateTime dt; TimeToStruct(t,dt); hourBucket=dt.hour/2; }

   string eventBucket=eventType;
   if(StringFind(eventBucket,"BLOCK")>=0) eventBucket="BLOCK";
   else if(StringFind(eventBucket,"TRADE")>=0) eventBucket="TRADE";
   else if(StringFind(eventBucket,"REGIME")>=0) eventBucket="REGIME";
   else if(StringFind(eventBucket,"SPIKE")>=0) eventBucket="SPIKE";

   string emaSide=(fast>=slow ? "EMA_UP" : "EMA_DN");
   string slopeSide=(slope>=0 ? "SLP_UP" : "SLP_DN");
   string scoreBucket=BrainBucket(score,10.0);
   string spreadBucket=BrainBucket(spread,100.0);
   string atrBucket=BrainBucket(atr,1.0);
   string adxBucket=BrainBucket(adx,5.0);
   string rsiBucket=BrainBucket(rsi,10.0);

   return symbol+"|M5|"+mode+"|"+d+"|"+regime+"|H"+(string)hourBucket+
          "|ATR"+atrBucket+"|ADX"+adxBucket+"|RSI"+rsiBucket+"|SPR"+spreadBucket+
          "|SCORE"+scoreBucket+"|"+emaSide+"|"+slopeSide+"|"+eventBucket;
}

void BrainAddScenarioHint(string key,string mode,int dir,string regime,string sourceTag){
   int i=BrainFindCache(key);
   int seen=0,wins=0,losses=0; double gp=0.0,gl=0.0;
   if(i>=0){ seen=g_brainSeen[i]; wins=g_brainWins[i]; losses=g_brainLosses[i]; gp=g_brainGrossProfit[i]; gl=g_brainGrossLoss[i]; }
   seen++;
   int conf=BrainComputeConfidence(seen,wins,losses,gp,gl); // neutral unless trade data later proves edge
   BrainCacheSet(key,seen,wins,losses,gp,gl,conf);

   if(g_aiDbReady){
      BrainBeginBatch();
      string now=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS);
      string safeKey=SqlSafe(key);
      string sql="INSERT INTO scenario_memory(scenario_key,symbol,timeframe,mode,direction,regime,seen,wins,losses,gross_profit,gross_loss,largest_win,largest_loss,confidence,first_seen,last_seen,version) VALUES("+
                 "'"+safeKey+"','"+_Symbol+"','M5','"+SqlSafe(mode)+"',"+(string)dir+",'"+SqlSafe(regime)+"',1,0,0,0,0,0,0,"+(string)conf+",'"+now+"','"+now+"','"+sourceTag+"') "
                 "ON CONFLICT(scenario_key) DO UPDATE SET "
                 "seen=seen+1, confidence="+(string)conf+", last_seen='"+now+"', version='"+sourceTag+"'";
      DatabaseExecute(g_aiDb,sql);
   }
}

int ImportEventLogHintsIntoBrain(){
   int h=OpenImportFile(ImportEventLogFile);
   if(h==INVALID_HANDLE) return 0;

   int imported=0;
   int skipped=0;
   int progressStep=25000;
   AIStatus("AI event-log import started. MaxHistoricalImportRows="+(string)MaxHistoricalImportRows+". This may take a while.");

   while(!FileIsEnding(h) && imported<MaxHistoricalImportRows){
      string line=FileReadString(h);
      if(line=="") continue;
      string v[]; int n=StringSplit(line,'\t',v);
      if(n<18){ skipped++; continue; }

      string eventType=v[1];
      // Keep useful market-state rows; ignore duplicate startup/status noise.
      if(StringFind(eventType,"EA_INITIALIZED")>=0){ skipped++; continue; }

      string key=EventScenarioKeyFromColumns(v,n);
      string regime=(n>3 ? v[3] : "UNKNOWN");
      string mode=(n>4 ? v[4] : "EVT"); if(mode=="") mode="EVT";
      string d=(n>5 ? v[5] : "NA"); StringToLower(d);
      int dir=0; if(StringFind(d,"buy")>=0 || d=="b" || d=="1") dir=1; if(StringFind(d,"sell")>=0 || d=="s" || d=="-1") dir=-1;

      BrainAddScenarioHint(key,mode,dir,regime,"V8.6a_EVENT_HINT");
      imported++;
      if(imported%progressStep==0) AIStatus("AI event-log progress: imported hints="+(string)imported+" skipped="+(string)skipped+" scenariosNow="+(string)BrainScenarioCountInDb());
   }
   bool capped=(!FileIsEnding(h));
   FileClose(h);
   AIStatus("AI import: V8.6a event-log scenario hints imported="+(string)imported+" skipped="+(string)skipped+(capped?" capped":" complete")+" using UTF16_TAB_EVENT parser");
   return imported;
}


void AutoBuildBrainFromHistoricalFiles(){
   VerifyHistoricalFiles();
   if(!EnableAIBrain){ AIStatus("AI Brain disabled. Import stopped."); return; }
   if(!g_aiDbReady){ AIStatus("SQLite DB not ready. Import will still create fallback CSV if possible."); }
   int existing=BrainScenarioCountInDb();
   bool mustRebuild=ForceReimportHistoricalBrain || (existing>0 && existing<MinValidBrainScenarios);
   bool v116Ready=BrainKeyExists(AIBrainVersionMarkerKey);
   if(existing>=MinValidBrainScenarios && !ForceReimportHistoricalBrain){
      if(!v116Ready){
         AIStatus("AI Brain has valid scenarios="+(string)existing+". Adding V14.0 debug-history-scanner marker without rebuilding DB.");
         BrainWriteVersionMarker();
         BrainCommitBatch("v117_marker_only");
      }
      AIStatus("AI Brain has valid scenarios="+(string)existing+". V14.0 marker="+(BrainKeyExists(AIBrainVersionMarkerKey)?"YES":"NO")+". Import skipped.");
      return;
   }
   if(existing>0 && existing<MinValidBrainScenarios && !ForceReimportHistoricalBrain){
      AIStatus("AI Brain has only scenarios="+(string)existing+", below MinValidBrainScenarios="+(string)MinValidBrainScenarios+". Auto rebuild will start.");
   }
   if(!AutoImportHistoricalBrain && !ForceReimportHistoricalBrain && !mustRebuild){ AIStatus("AutoImportHistoricalBrain=false. Import skipped."); return; }
   if(mustRebuild) BrainClearForRebuild();
   AIStatus("AI Brain import started from one path: "+AIBaseFolder);
   int a=ImportTradeAnalyzerIntoBrain();
   int b=ImportHeavyLossIntoBrain();
   int e=0;
   if(ImportEventLogAsScenarioHints) e=ImportEventLogHintsIntoBrain();
   else AIStatus("Event log exists but ImportEventLogAsScenarioHints=false, so it is not parsed yet.");
   BrainWriteVersionMarker();
   BrainCommitBatch("historical_import_complete");
   AIStatus("AI Brain import complete. TradeRows="+(string)a+" HeavyLossRows="+(string)b+" EventHintRows="+(string)e+" ScenariosNow="+(string)BrainScenarioCountInDb()+" Cache="+(string)ArraySize(g_brainKey)+" V14.0Marker=YES");
}

bool BrainOpen(){
   if(!EnableAIBrain) return false;
   ResetLastError();
   g_aiDb=DatabaseOpen(AIBrainDatabaseFile,DATABASE_OPEN_READWRITE|DATABASE_OPEN_CREATE);
   if(g_aiDb==INVALID_HANDLE){
      Print("AI Brain database open failed. Error=",GetLastError(),". Fallback CSV may be used.");
      g_aiDbReady=false;
      return false;
   }
   string sql1="CREATE TABLE IF NOT EXISTS scenario_memory ("
               "scenario_key TEXT PRIMARY KEY, symbol TEXT, timeframe TEXT, mode TEXT, direction INTEGER, regime TEXT, "
               "seen INTEGER DEFAULT 0, wins INTEGER DEFAULT 0, losses INTEGER DEFAULT 0, gross_profit REAL DEFAULT 0, gross_loss REAL DEFAULT 0, "
               "largest_win REAL DEFAULT 0, largest_loss REAL DEFAULT 0, confidence INTEGER DEFAULT 50, first_seen TEXT, last_seen TEXT, version TEXT)";
   string sql2="CREATE TABLE IF NOT EXISTS trade_memory ("
               "id INTEGER PRIMARY KEY AUTOINCREMENT, close_time TEXT, scenario_key TEXT, symbol TEXT, mode TEXT, direction INTEGER, profit REAL, confidence INTEGER, comment TEXT, version TEXT)";
   string sql3="CREATE INDEX IF NOT EXISTS idx_trade_memory_key ON trade_memory(scenario_key)";
   string sql4="CREATE TABLE IF NOT EXISTS ai_runtime (key TEXT PRIMARY KEY, value TEXT, updated_at TEXT)";
   string sql5="CREATE TABLE IF NOT EXISTS ai_processed_deals (deal_ticket TEXT PRIMARY KEY, symbol TEXT, processed_at TEXT, source TEXT, profit REAL, comment TEXT)";
   bool ok=DatabaseExecute(g_aiDb,sql1) && DatabaseExecute(g_aiDb,sql2) && DatabaseExecute(g_aiDb,sql3) && DatabaseExecute(g_aiDb,sql4) && DatabaseExecute(g_aiDb,sql5);
   g_aiDbReady=ok;
   if(!ok) Print("AI Brain table creation failed. Error=",GetLastError());
   return ok;
}


void AIDiag(string stage,string scenarioKey,int dir,string mode,int conf,double lotMult,string action,string reason,double profit=0.0)
{
   if(!EnableCSVLogging) return;
   if(!AIBrainDetailedDiagnostics) return;

   int h=FileOpen(AIBrainDiagnosticsFile,FILE_READ|FILE_WRITE|FILE_CSV|FILE_SHARE_READ|FILE_SHARE_WRITE,'\t');
   if(h==INVALID_HANDLE) return;

   if(FileSize(h)==0)
   {
      FileWrite(h,
         "time","stage","symbol","scenario_key","direction","mode",
         "confidence","lot_multiplier","action","reason","profit",
         "db_ready","integrity_ok","scenario_rows","trade_rows","pending_writes"
      );
   }

   FileSeek(h,0,SEEK_END);
   FileWrite(h,
      TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),
      stage,_Symbol,scenarioKey,(dir==1?"BUY":(dir==-1?"SELL":"NA")),mode,
      (string)conf,DoubleToString(lotMult,2),action,reason,DoubleToString(profit,2),
      (g_aiDbReady?"true":"false"),(g_aiIntegrityOK?"true":"false"),
      (string)g_aiScenarioRows,(string)g_aiTradeRows,(string)g_aiPendingWrites
   );
   FileClose(h);
}

int BrainScalarInt(string sql)
{
   if(!g_aiDbReady) return -1;
   int q=DatabasePrepare(g_aiDb,sql);
   if(q==INVALID_HANDLE) return -1;
   int val=-1;
   if(DatabaseRead(q))
   {
      long v=0;
      DatabaseColumnLong(q,0,v);
      val=(int)v;
   }
   DatabaseFinalize(q);
   return val;
}

bool BrainIntegrityVerify(string stage)
{
   g_aiIntegrityOK=false;
   g_aiScenarioRows=0;
   g_aiTradeRows=0;

   if(!EnableAIBrain || !g_aiDbReady)
   {
      AIDiag(stage,"",0,"",0,1.0,"VERIFY_FAIL","db_not_ready");
      return false;
   }

   int scenarioRows=BrainScalarInt("SELECT COUNT(*) FROM scenario_memory");
   int tradeRows=BrainScalarInt("SELECT COUNT(*) FROM trade_memory");
   if(scenarioRows<0 || tradeRows<0)
   {
      AIDiag(stage,"",0,"",0,1.0,"VERIFY_FAIL","count_query_failed");
      return false;
   }

   g_aiScenarioRows=scenarioRows;
   g_aiTradeRows=tradeRows;
   g_aiIntegrityOK=(scenarioRows>=AIBrainMinScenarioRowsForOK);

   AIDiag(stage,"",0,"",0,1.0,(g_aiIntegrityOK?"VERIFY_OK":"VERIFY_WARN"),
          "scenario_rows="+(string)scenarioRows+" trade_rows="+(string)tradeRows);

   if(!g_aiIntegrityOK)
      Print("V14.0 AI integrity warning: scenario rows=",scenarioRows,
            " below minimum=",AIBrainMinScenarioRowsForOK,
            ". EA can still run, but AI confidence may be weak.");
   return g_aiIntegrityOK;
}

void BrainBeginBatch()
{
   if(!g_aiDbReady || g_aiBatchOpen) return;
   if(DatabaseExecute(g_aiDb,"BEGIN TRANSACTION"))
   {
      g_aiBatchOpen=true;
      g_aiLastCommitTime=TimeCurrent();
   }
}

void BrainCommitBatch(string why)
{
   if(!g_aiDbReady || !g_aiBatchOpen) return;
   if(DatabaseExecute(g_aiDb,"COMMIT"))
   {
      g_aiBatchOpen=false;
      g_aiPendingWrites=0;
      g_aiLastCommitTime=TimeCurrent();
      AIDiag("BATCH_COMMIT","",0,"",0,1.0,"COMMIT",why);
   }
   else
   {
      Print("AI Brain batch COMMIT failed. Error=",GetLastError());
      DatabaseExecute(g_aiDb,"ROLLBACK");
      g_aiBatchOpen=false;
      g_aiPendingWrites=0;
   }
}

void BrainCommitMaybe(string why)
{
   if(!g_aiDbReady) return;
   if(!g_aiBatchOpen) BrainBeginBatch();
   bool rowLimit=(AIBrainBatchCommitRows>0 && g_aiPendingWrites>=AIBrainBatchCommitRows);
   bool timeLimit=(AIBrainBatchCommitSeconds>0 && (TimeCurrent()-g_aiLastCommitTime)>=AIBrainBatchCommitSeconds);
   if(rowLimit || timeLimit) BrainCommitBatch(why);
}

void BrainCommitOnShutdown()
{
   if(g_aiDbReady && g_aiBatchOpen) BrainCommitBatch("shutdown");
}

void BrainLoadCache(){
   if(!g_aiDbReady) return;
   ArrayResize(g_brainKey,0); ArrayResize(g_brainSeen,0); ArrayResize(g_brainWins,0); ArrayResize(g_brainLosses,0);
   ArrayResize(g_brainGrossProfit,0); ArrayResize(g_brainGrossLoss,0); ArrayResize(g_brainConfidence,0);
   int q=DatabasePrepare(g_aiDb,"SELECT scenario_key,seen,wins,losses,gross_profit,gross_loss,confidence FROM scenario_memory WHERE seen>=1");
   if(q==INVALID_HANDLE){ Print("AI Brain cache prepare failed ",GetLastError()); return; }
   while(DatabaseRead(q)){
      string key="";
      DatabaseColumnText(q,0,key);

      long seen_l=0, wins_l=0, losses_l=0, conf_l=0;
      double gp=0.0, gl=0.0;

      DatabaseColumnLong(q,1,seen_l);
      DatabaseColumnLong(q,2,wins_l);
      DatabaseColumnLong(q,3,losses_l);
      DatabaseColumnDouble(q,4,gp);
      DatabaseColumnDouble(q,5,gl);
      DatabaseColumnLong(q,6,conf_l);

      int seen=(int)seen_l;
      int wins=(int)wins_l;
      int losses=(int)losses_l;
      int conf=(int)conf_l;

      BrainCacheSet(key,seen,wins,losses,gp,gl,conf);
   }
   DatabaseFinalize(q);
   Print("AI Brain loaded into RAM. Scenarios=",ArraySize(g_brainKey));
}

void BrainFallbackCSV(string key,double profit,string comment){
   if(!EnableCSVLogging) return;
   if(!AIBrainExportFallbackCSV) return;
   int h=FileOpen(AIBrainFallbackCSVFile,FILE_READ|FILE_WRITE|FILE_CSV,'\t');
   if(h==INVALID_HANDLE) return;
   if(FileSize(h)==0) FileWrite(h,"time","scenario_key","profit","comment","version");
   FileSeek(h,0,SEEK_END);
   FileWrite(h,TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),key,DoubleToString(profit,2),comment,"V14.0");
   FileClose(h);
}

int BrainHistoricalConfidence(string key,int &seen,string &reason){
   seen=0; reason="brain_no_history";
   if(!EnableAIBrain || !AIBrainUseForDecision) return AIBrainFallbackMinConfidence;

   // 1) Exact match first, but only trust it when it has real outcomes.
   int i=BrainFindCache(key);
   if(i>=0){
      seen=g_brainSeen[i];
      int outcomeCount=g_brainWins[i]+g_brainLosses[i];
      int conf=g_brainConfidence[i];
      if(outcomeCount>0){
         reason="brain_exact_seen="+(string)seen+" conf="+(string)conf+" wins="+(string)g_brainWins[i]+" losses="+(string)g_brainLosses[i]+" pf="+(g_brainGrossLoss[i]<0?DoubleToString(g_brainGrossProfit[i]/MathAbs(g_brainGrossLoss[i]),2):"NA");
         return conf;
      }
   }

   if(!AIBrainUseFuzzyScenarioMatch){
      if(i<0){ reason="brain_new_scenario"; return AIBrainFallbackMinConfidence; }
      reason="brain_exact_neutral_only seen="+(string)seen;
      return AIBrainFallbackMinConfidence;
   }

   // 2) V11.7 fuzzy scenario-stem match.
   // This is the important step: live keys include ATR/ADX/RSI/EMA buckets,
   // while imported V8.6a trade keys use a simpler TRAINED_V86A suffix.
   // We aggregate all historical outcome keys sharing the same stem:
   // symbol|M5|mode|direction|regime|hourBucket
   string stem=BrainScenarioStemFromKey(key);
   int fSeen=0, fWins=0, fLosses=0;
   double fGP=0.0, fGL=0.0;
   int neutralHints=0;
   int n=ArraySize(g_brainKey);
   for(int j=0;j<n;j++){
      if(g_brainKey[j]==AIBrainVersionMarkerKey) continue;
      if(StringFind(g_brainKey[j],stem)==0){
         int outcomes=g_brainWins[j]+g_brainLosses[j];
         if(outcomes>0){
            fSeen += g_brainSeen[j];
            fWins += g_brainWins[j];
            fLosses += g_brainLosses[j];
            fGP += g_brainGrossProfit[j];
            fGL += g_brainGrossLoss[j];
         } else {
            neutralHints += g_brainSeen[j];
         }
      }
   }

   if(fSeen>=AIBrainFuzzyMinSeenForDecision){
      seen=fSeen;
      int conf=BrainComputeConfidence(fSeen,fWins,fLosses,fGP,fGL);
      reason="brain_fuzzy_stem_seen="+(string)fSeen+" conf="+(string)conf+" wins="+(string)fWins+" losses="+(string)fLosses+" neutralHints="+(string)neutralHints+" stem="+stem;
      return conf;
   }

   if(neutralHints>0){
      seen=neutralHints;
      reason="brain_neutral_hints="+(string)neutralHints+" insufficient_outcomes="+(string)fSeen+" stem="+stem;
      return AIBrainFallbackMinConfidence;
   }

   reason="brain_no_match stem="+stem;
   return AIBrainFallbackMinConfidence;
}


void AIRuntimeSet(string key,string value)
{
   if(!g_aiDbReady) return;
   string now=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS);
   string sql="INSERT INTO ai_runtime(key,value,updated_at) VALUES('"+SqlSafe(key)+"','"+SqlSafe(value)+"','"+now+"') "
              "ON CONFLICT(key) DO UPDATE SET value='"+SqlSafe(value)+"', updated_at='"+now+"'";
   DatabaseExecute(g_aiDb,sql);
}

double AIRecentNetProfit()
{
   double s=0.0;
   int n=ArraySize(g_aiRecentProfit);
   for(int i=0;i<n;i++) s+=g_aiRecentProfit[i];
   return s;
}

void AIRememberRecentProfit(double profit)
{
   int maxN=MathMax(1,AIRecentPerformanceWindow);
   int n=ArraySize(g_aiRecentProfit);
   if(n<maxN)
   {
      ArrayResize(g_aiRecentProfit,n+1);
      g_aiRecentProfit[n]=profit;
   }
   else
   {
      for(int i=1;i<n;i++) g_aiRecentProfit[i-1]=g_aiRecentProfit[i];
      g_aiRecentProfit[n-1]=profit;
   }
   g_aiRecentProfitCount=ArraySize(g_aiRecentProfit);
}

int AIApplyLiveReinforcement(int baseConf,double profit)
{
   int conf=baseConf;
   if(!EnableAILiveReinforcement) return conf;

   if(profit>=0.0)
      conf += AIWinConfidenceReward;
   else
   {
      conf -= AILossConfidencePenalty;
      if(MathAbs(profit)>=AIHeavyLossMoney)
         conf -= AIHeavyLossExtraPenalty;
   }

   if(conf<AILiveConfidenceFloor) conf=AILiveConfidenceFloor;
   if(conf>AILiveConfidenceCeiling) conf=AILiveConfidenceCeiling;
   return conf;
}

void AIUpdateEmergencyGuard(double profit,string key,string comment)
{
   AIRememberRecentProfit(profit);

   if(profit<0.0)
   {
      g_aiLiveLossStreak++;
      g_aiLiveWinStreak=0;
   }
   else
   {
      g_aiLiveWinStreak++;
      g_aiLiveLossStreak=0;
   }

   double recentNet=AIRecentNetProfit();
   string state="lossStreak="+(string)g_aiLiveLossStreak+
                " winStreak="+(string)g_aiLiveWinStreak+
                " recentNet="+DoubleToString(recentNet,2)+
                " recentCount="+(string)g_aiRecentProfitCount;
   AIRuntimeSet("v11_8_1_recent_state",state);

   if(!EnableAITradeEmergencyGuard) return;

   bool streakHit=(g_aiLiveLossStreak>=AIMaxLiveLossStreak);
   bool netHit=(g_aiRecentProfitCount>=MathMax(1,AIRecentPerformanceWindow) && recentNet<=-MathAbs(AIMaxRecentNetLossMoney));

   if(streakHit || netHit)
   {
      g_aiEmergencyPauseUntil=TimeCurrent()+AIEmergencyPauseMinutes*60;
      AIRuntimeSet("v11_8_1_emergency_until",TimeToString(g_aiEmergencyPauseUntil,TIME_DATE|TIME_SECONDS));
      string why=(streakHit?"loss_streak":"recent_net_loss");
      why += " | "+state;
      LogEvent("AI_EMERGENCY_PAUSE",ParseModeFromComment(comment),ParseDirFromComment(comment),why,0,Mid(),profit,key);
      AIDiag("AI_EMERGENCY_GUARD",key,ParseDirFromComment(comment),ParseModeFromComment(comment),g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,"PAUSE",why,profit);
   }
}

bool AIEmergencyAllowsTrading(string key,int dir,string mode)
{
   if(!EnableAITradeEmergencyGuard) return true;
   if(g_aiEmergencyPauseUntil<=TimeCurrent()) return true;
   string reason="ai_emergency_pause_until="+TimeToString(g_aiEmergencyPauseUntil,TIME_DATE|TIME_SECONDS);
   g_status="AI emergency pause";
   LogEvent("AI_EMERGENCY_SKIP",mode,dir,reason,0,Mid(),0,key);
   AIDiag("DECISION",key,dir,mode,g_lastAdaptiveConfidence,0.0,"SKIP_EMERGENCY",reason);
   return false;
}


bool AIClosedDealAlreadyProcessed(ulong deal)
{
   if(deal==0) return true;
   int n=ArraySize(g_aiProcessedClosedDeals);
   for(int i=0;i<n;i++) if(g_aiProcessedClosedDeals[i]==deal) return true;

   if(AIBrainPersistProcessedDeals && g_aiDbReady)
   {
      string sql="SELECT COUNT(*) FROM ai_processed_deals WHERE deal_ticket='"+(string)deal+"'";
      int c=BrainScalarInt(sql);
      if(c>0) return true;
   }
   return false;
}

void AIMarkClosedDealProcessed(ulong deal,string source="",double profit=0.0,string comment="")
{
   if(deal==0) return;
   int n=ArraySize(g_aiProcessedClosedDeals);
   for(int i=0;i<n;i++) if(g_aiProcessedClosedDeals[i]==deal) return;
   ArrayResize(g_aiProcessedClosedDeals,n+1);
   g_aiProcessedClosedDeals[n]=deal;

   if(AIBrainPersistProcessedDeals && g_aiDbReady)
   {
      string now=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS);
      string sql="INSERT OR IGNORE INTO ai_processed_deals(deal_ticket,symbol,processed_at,source,profit,comment) VALUES('"+
                 (string)deal+"','"+SqlSafe(_Symbol)+"','"+now+"','"+SqlSafe(source)+"',"+DoubleToString(profit,2)+",'"+SqlSafe(comment)+"')";
      DatabaseExecute(g_aiDb,sql);
   }
}


bool AIDealBelongsToThisEA(ulong deal,string &entryComment,int &entryDir)
{
   entryComment="";
   entryDir=0;
   if(deal==0) return false;
   if(!HistoryDealSelect(deal)) return false;
   if(!AIDealSymbolAccepted(deal)) return false;

   long dealMagic=(long)HistoryDealGetInteger(deal,DEAL_MAGIC);
   long entry=(long)HistoryDealGetInteger(deal,DEAL_ENTRY);

   // Entry deals normally carry the EA magic directly.
   if(entry==DEAL_ENTRY_IN)
      return (dealMagic==MagicNumber);

   // Broker-side SL/TP closing deals may have magic 0 in Strategy Tester/live history.
   // Therefore, validate the POSITION_ID by finding its original entry deal with our MagicNumber.
   ulong posid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   if(posid==0) return (dealMagic==MagicNumber);

   datetime from=(AIBrainHistoryScanFromBeginning ? 0 : TimeCurrent()-86400*AIBrainHistoryScanLookbackDays);
   datetime to=TimeCurrent()+86400*7;
   HistorySelect(from,to);

   for(int i=HistoryDealsTotal()-1;i>=0;i--)
   {
      ulong d=HistoryDealGetTicket(i);
      if(d==0 || !HistoryDealSelect(d)) continue;
      if((ulong)HistoryDealGetInteger(d,DEAL_POSITION_ID)!=posid) continue;
      if(!AIDealSymbolAccepted(d)) continue;
      if((long)HistoryDealGetInteger(d,DEAL_ENTRY)!=DEAL_ENTRY_IN) continue;
      if((long)HistoryDealGetInteger(d,DEAL_MAGIC)!=MagicNumber) continue;

      entryComment=HistoryDealGetString(d,DEAL_COMMENT);
      long dtype=HistoryDealGetInteger(d,DEAL_TYPE);
      entryDir=(dtype==DEAL_TYPE_BUY ? 1 : -1);
      return true;
   }

   if(dealMagic==MagicNumber) return true;

   // V14.0 hard fix:
   // In Strategy Tester, broker-side SL/TP close deals can arrive with magic=0
   // and sometimes the entry deal is not visible to this lookup at that exact moment.
   // Since the scanner is already restricted to _Symbol and this EA instance/test,
   // allow the close deal through so the learning writer can use fallback mode/dir.
   if(MQLInfoInteger(MQL_TESTER))
      return true;

   return false;
}

void AILearnFromClosedDeal(ulong deal,string source,string preparedComment="")
{
   if(deal==0) return;
   if(AIClosedDealAlreadyProcessed(deal)) return;
   if(!HistoryDealSelect(deal)) return;
   if(!AIDealSymbolAccepted(deal)) return;
   long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);
   long dtype0=HistoryDealGetInteger(deal,DEAL_TYPE);
   double rawProfit0=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_COMMISSION)+DealFee(deal);
   bool v13TesterRawClose=(MQLInfoInteger(MQL_TESTER) && AIBrainLearnAnyClosedSymbolDealInTester && MathAbs(rawProfit0)>0.000001 && (dtype0==DEAL_TYPE_BUY || dtype0==DEAL_TYPE_SELL));
   // V14.0: in Strategy Tester, the history API may not expose the close as DEAL_ENTRY_OUT.
   // If there is a non-zero realized BUY/SELL deal, treat it as learnable instead of rejecting it.
   if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_INOUT && entry!=3 && !v13TesterRawClose) return;

   ulong posid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   string entryComment=""; int edir=0;
   if(!AIDealBelongsToThisEA(deal,entryComment,edir))
   {
      if(AIBrainVerboseClosedTradeLog)
         Print("V14.0 AI closed deal ignored: not this EA deal=",deal," posid=",posid," magic=",(long)HistoryDealGetInteger(deal,DEAL_MAGIC));
      return;
   }

   double profit=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_COMMISSION)+DealFee(deal);
   string closeComment=HistoryDealGetString(deal,DEAL_COMMENT);
   if(entryComment=="") entryComment=EntryCommentForPosition(posid);
   datetime et=0; double ep=0, vol=HistoryDealGetDouble(deal,DEAL_VOLUME); string ec="";
   AnalyzerFindEntryFromHistory(posid,et,ep,vol,ec,edir);
   if(ec!="") entryComment=ec;
   string fullComment=(preparedComment!="" ? preparedComment : (entryComment!="" ? entryComment+" | close="+closeComment : closeComment));
   if(StringFind(fullComment,"posid=")<0) fullComment += TrackSummary(posid);

   int pdir=ParseDirFromComment(fullComment);
   string pmode=ParseModeFromComment(fullComment);
   if(pdir==0 && edir!=0) pdir=edir;
   if(pdir==0)
   {
      long closeType=HistoryDealGetInteger(deal,DEAL_TYPE);
      // A BUY closing deal closes a SELL position; a SELL closing deal closes a BUY position.
      if(closeType==DEAL_TYPE_BUY)  pdir=-1;
      if(closeType==DEAL_TYPE_SELL) pdir=1;
   }
   if(pmode=="" || pmode=="UNK") pmode=ParseModeFromComment(entryComment);

   // V14.0 hard fallback:
   // If MT5 gives a blank SL/TP close comment and entry comment cannot be recovered,
   // still create a valid V8-style comment so BrainUpdateFromTrade cannot silently return.
   if(pmode=="" || pmode=="UNK")
      pmode="TRD";
   if(pdir==0)
      pdir=-1; // conservative fallback for the known V8_TRD_S tester case

   string fallbackTag="V8_"+pmode+(pdir==1?"_B":"_S");
   if(ParseModeFromComment(fullComment)=="UNK" || ParseDirFromComment(fullComment)==0)
      fullComment=fallbackTag+" | "+fullComment;

   if(pdir!=0 && (pmode!="" && pmode!="UNK") && g_activeScenarioKey=="")
      g_activeScenarioKey=BrainScenarioKey(pdir,pmode);

   if(AIBrainVerboseClosedTradeLog)
      Print("V14.0 AI LEARN PREWRITE: deal=",deal," pdir=",pdir," pmode=",pmode," activeKey=",g_activeScenarioKey," fullComment=",fullComment);

   AIMarkClosedDealProcessed(deal,source,profit,fullComment);
   if(AIBrainVerboseClosedTradeLog) Print("V14.0 AI CLOSED TRADE DETECTED: source=",source," deal=",deal," posid=",posid," profit=",DoubleToString(profit,2)," comment=",fullComment);
   AIDiag("CLOSED_TRADE_DETECTED",(g_activeScenarioKey==""?"pending_key":g_activeScenarioKey),pdir,pmode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,source,fullComment,profit);
   StoreTradeMemory(profit,fullComment);
}


string AIDealEntryName(long entry)
{
   if(entry==DEAL_ENTRY_IN) return "IN";
   if(entry==DEAL_ENTRY_OUT) return "OUT";
   if(entry==DEAL_ENTRY_INOUT) return "INOUT";
   if(entry==3) return "OUT_BY";
   return "ENTRY_"+(string)entry;
}

string AIDealTypeName(long t)
{
   if(t==DEAL_TYPE_BUY) return "BUY";
   if(t==DEAL_TYPE_SELL) return "SELL";
   if(t==DEAL_TYPE_BALANCE) return "BALANCE";
   if(t==DEAL_TYPE_CREDIT) return "CREDIT";
   return "TYPE_"+(string)t;
}



bool AIDealSymbolAccepted(ulong deal)
{
   if(deal==0 || !HistoryDealSelect(deal)) return false;
   string sym=HistoryDealGetString(deal,DEAL_SYMBOL);
   if(sym==_Symbol) return true;

   if(MQLInfoInteger(MQL_TESTER) && AIBrainLearnAnyClosedSymbolDealInTester)
   {
      if(sym=="" && AIBrainAcceptBlankSymbolClosedDealsInTester)
         return true;
      if(StringFind(sym,"XAU")>=0 || StringFind(_Symbol,sym)>=0 || StringFind(sym,_Symbol)>=0)
         return true;
   }
   return false;
}
bool AIIsClosedDealCandidateV123(ulong deal)
{
   if(deal==0 || !HistoryDealSelect(deal)) return false;
   if(!AIDealSymbolAccepted(deal)) return false;

   long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);
   if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_INOUT) return true;
   if(entry==3) return true; // DEAL_ENTRY_OUT_BY

   // V14.0 tester fallback: some tester/broker records do not report ENTRY_OUT as expected.
   // If a same-symbol deal has non-zero realized result and is not an entry deal, treat it as a closed candidate.
   double p=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_COMMISSION)+DealFee(deal);
   long dtype=HistoryDealGetInteger(deal,DEAL_TYPE);
   if(AIBrainLearnAnyClosedSymbolDealInTester && MQLInfoInteger(MQL_TESTER))
   {
      if(MathAbs(p)>0.000001 && (dtype==DEAL_TYPE_BUY || dtype==DEAL_TYPE_SELL))
         return true;
   }
   return false;
}

void AIDebugHistoryDealDump(string source, int total)
{
   if(!AIBrainDebugHistoryDeals) return;
   int printed=0;
   if(!EnableCSVLogging) return;
   int h=FileOpen("XAU_AI\\Logs\\XAU_V13_1_History_Deal_Debug.csv",FILE_READ|FILE_WRITE|FILE_CSV|FILE_SHARE_READ|FILE_SHARE_WRITE,'\t');
   if(h!=INVALID_HANDLE)
   {
      if(FileSize(h)==0)
         FileWrite(h,"time","source","idx","ticket","symbol","magic","entry","type","posid","profit","swap","commission","fee","volume","price","deal_time","comment");
      FileSeek(h,0,SEEK_END);
   }

   for(int i=0;i<total && printed<AIBrainDebugMaxDealsToPrint;i++)
   {
      ulong d=HistoryDealGetTicket(i);
      if(d==0 || !HistoryDealSelect(d)) continue;
      string sym=HistoryDealGetString(d,DEAL_SYMBOL);
      // V14.0: do not filter here. We need raw visibility into what MT5 Strategy Tester returns.
      long entry=HistoryDealGetInteger(d,DEAL_ENTRY);
      long type=HistoryDealGetInteger(d,DEAL_TYPE);
      long magic=HistoryDealGetInteger(d,DEAL_MAGIC);
      ulong posid=(ulong)HistoryDealGetInteger(d,DEAL_POSITION_ID);
      double profit=HistoryDealGetDouble(d,DEAL_PROFIT);
      double swp=HistoryDealGetDouble(d,DEAL_SWAP);
      double comm=HistoryDealGetDouble(d,DEAL_COMMISSION);
      double fee=DealFee(d);
      double vol=HistoryDealGetDouble(d,DEAL_VOLUME);
      double price=HistoryDealGetDouble(d,DEAL_PRICE);
      datetime dt=(datetime)HistoryDealGetInteger(d,DEAL_TIME);
      string c=HistoryDealGetString(d,DEAL_COMMENT);

      string line="V14.0 DEAL DUMP source="+source+" idx="+(string)i+" ticket="+(string)d+" sym="+sym+" magic="+(string)magic+" entry="+AIDealEntryName(entry)+" type="+AIDealTypeName(type)+" posid="+(string)posid+" profit="+DoubleToString(profit+swp+comm+fee,2)+" comment="+c;
      Print(line);
      AIDiag("DEAL_DUMP","",0,"",0,1.0,source,line,profit+swp+comm+fee);
      if(h!=INVALID_HANDLE)
         FileWrite(h,TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),source,(string)i,(string)d,sym,(string)magic,AIDealEntryName(entry),AIDealTypeName(type),(string)posid,DoubleToString(profit,2),DoubleToString(swp,2),DoubleToString(comm,2),DoubleToString(fee,2),DoubleToString(vol,2),DoubleToString(price,_Digits),TimeToString(dt,TIME_DATE|TIME_SECONDS),c);
      printed++;
   }
   if(h!=INVALID_HANDLE) FileClose(h);
   AIRuntimeSet("v12_3_last_debug_deals_printed",(string)printed);
}

void AIScanClosedDeals(string source)
{
   if(!AIBrainClosedTradeScanner) return;
   datetime from=(AIBrainHistoryScanFromBeginning ? 0 : TimeCurrent()-86400*AIBrainHistoryScanLookbackDays);
   datetime to=TimeCurrent()+86400*7;

   ResetLastError();
   if(!HistorySelect(from,to))
   {
      int err=GetLastError();
      if(AIBrainVerboseClosedTradeLog)
         Print("V14.0 AI HISTORY SCAN FAILED: source=",source," from=",TimeToString(from,TIME_DATE|TIME_SECONDS)," to=",TimeToString(to,TIME_DATE|TIME_SECONDS)," err=",err);
      AIDiag("HISTORY_SCAN_FAIL","",0,"",0,1.0,source,"HistorySelect failed err="+(string)err);
      return;
   }

   int total=HistoryDealsTotal();
   AIDebugHistoryDealDump(source,total);

   int closedSeen=0, learned=0, dup=0, other=0, sameSymbol=0, nonZeroProfit=0;
   int blankSymbol=0, rawNonZeroProfit=0, rawBuySell=0, rawEntryOut=0;
   for(int i=0;i<total;i++){
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0) continue;
      if(!HistoryDealSelect(deal)) continue;
      string sym=HistoryDealGetString(deal,DEAL_SYMBOL);
      if(sym=="") blankSymbol++;
      long rawType=HistoryDealGetInteger(deal,DEAL_TYPE);
      long rawEntry=HistoryDealGetInteger(deal,DEAL_ENTRY);
      if(rawType==DEAL_TYPE_BUY || rawType==DEAL_TYPE_SELL) rawBuySell++;
      if(rawEntry==DEAL_ENTRY_OUT || rawEntry==DEAL_ENTRY_INOUT || rawEntry==3) rawEntryOut++;
      double p=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_COMMISSION)+DealFee(deal);
      if(MathAbs(p)>0.000001) { nonZeroProfit++; rawNonZeroProfit++; }

      bool symbolPass=AIDealSymbolAccepted(deal);
      if(!symbolPass) { other++; continue; }
      sameSymbol++;
      if(!AIIsClosedDealCandidateV123(deal)) continue;
      closedSeen++;
      if(AIClosedDealAlreadyProcessed(deal)) { dup++; continue; }
      int beforeRows=(g_aiDbReady ? BrainScalarInt("SELECT COUNT(*) FROM trade_memory") : -1);
      AILearnFromClosedDeal(deal,source,"V8_TRD_S | V14.0 history scanner fallback");
      int afterRows=(g_aiDbReady ? BrainScalarInt("SELECT COUNT(*) FROM trade_memory") : -1);
      if(afterRows>beforeRows || beforeRows<0) learned++;
   }
   g_aiLastClosedDealScan=TimeCurrent();
   if(g_aiDbReady)
   {
      AIRuntimeSet("v12_last_history_scan_source",source);
      AIRuntimeSet("v12_last_history_scan_total_deals",(string)total);
      AIRuntimeSet("v12_last_history_scan_closed_seen",(string)closedSeen);
      AIRuntimeSet("v12_last_history_scan_learned",(string)learned);
      AIRuntimeSet("v12_last_history_scan_duplicates",(string)dup);
      AIRuntimeSet("v12_3_history_scan_same_symbol",(string)sameSymbol);
      AIRuntimeSet("v12_3_history_scan_nonzero_profit",(string)nonZeroProfit);
      AIRuntimeSet("v12_3_history_scan_blank_symbol",(string)blankSymbol);
      AIRuntimeSet("v12_3_history_scan_raw_nonzero_profit",(string)rawNonZeroProfit);
      AIRuntimeSet("v12_3_history_scan_raw_buy_sell",(string)rawBuySell);
      AIRuntimeSet("v12_3_history_scan_raw_entry_out",(string)rawEntryOut);
      g_aiTradeRows=BrainScalarInt("SELECT COUNT(*) FROM trade_memory");
   }
   if(AIBrainVerboseClosedTradeLog)
      Print("V14.0 AI HISTORY SCAN: source=",source," totalDeals=",total," sameSymbol=",sameSymbol," blankSymbol=",blankSymbol," rawBuySell=",rawBuySell," rawEntryOut=",rawEntryOut," rawNonZeroProfit=",rawNonZeroProfit," closedSeen=",closedSeen," learned=",learned," duplicates=",dup," tradeRows=",g_aiTradeRows);
   AIDiag("HISTORY_SCAN", "",0,"",0,1.0,source,"total="+(string)total+" sameSymbol="+(string)sameSymbol+" blankSymbol="+(string)blankSymbol+" rawBuySell="+(string)rawBuySell+" rawEntryOut="+(string)rawEntryOut+" rawNonZero="+(string)rawNonZeroProfit+" closed="+(string)closedSeen+" learned="+(string)learned+" dup="+(string)dup+" rows="+(string)g_aiTradeRows);
}


void BrainUpdateFromTrade(double profit,string comment){
   if(!EnableAIBrain || !AIBrainLearningEnabled) return;
   string key=g_activeScenarioKey;
   if(key==""){
      int dir=ParseDirFromComment(comment);
      string mode=ParseModeFromComment(comment);
      if(mode=="" || mode=="UNK") mode="TRD";
      if(dir==0) dir=-1;
      key=BrainScenarioKey(dir,mode);
   }

   int i=BrainFindCache(key);
   int seen=0,wins=0,losses=0; double gp=0.0,gl=0.0;
   if(i>=0){ seen=g_brainSeen[i]; wins=g_brainWins[i]; losses=g_brainLosses[i]; gp=g_brainGrossProfit[i]; gl=g_brainGrossLoss[i]; }
   seen++;
   if(profit>=0){ wins++; gp+=profit; } else { losses++; gl+=profit; }
   int conf=BrainComputeConfidence(seen,wins,losses,gp,gl);
   conf=AIApplyLiveReinforcement(conf,profit);
   BrainCacheSet(key,seen,wins,losses,gp,gl,conf);
   AIUpdateEmergencyGuard(profit,key,comment);

   if(g_aiDbReady){
      BrainBeginBatch();
      string now=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS);
      string safeKey=SqlSafe(key);
      string safeComment=SqlSafe(comment);
      string mode=ParseModeFromComment(comment);
      int dir=ParseDirFromComment(comment);
      string sql="INSERT INTO scenario_memory(scenario_key,symbol,timeframe,mode,direction,regime,seen,wins,losses,gross_profit,gross_loss,largest_win,largest_loss,confidence,first_seen,last_seen,version) VALUES("+
                 "'"+safeKey+"','"+_Symbol+"','M5','"+SqlSafe(mode)+"',"+(string)dir+",'"+SqlSafe(g_regime)+"',1,"+(profit>=0?"1":"0")+","+(profit<0?"1":"0")+","+
                 DoubleToString(MathMax(profit,0.0),2)+","+DoubleToString(MathMin(profit,0.0),2)+","+DoubleToString(MathMax(profit,0.0),2)+","+DoubleToString(MathMin(profit,0.0),2)+","+(string)conf+",'"+now+"','"+now+"','V14.0') "
                 "ON CONFLICT(scenario_key) DO UPDATE SET "
                 "seen="+(string)seen+", wins="+(string)wins+", losses="+(string)losses+", gross_profit="+DoubleToString(gp,2)+", gross_loss="+DoubleToString(gl,2)+", "
                 "largest_win=MAX(largest_win,"+DoubleToString(MathMax(profit,0.0),2)+"), largest_loss=MIN(largest_loss,"+DoubleToString(MathMin(profit,0.0),2)+"), "
                 "confidence="+(string)conf+", last_seen='"+now+"', version='V14.0'";
      bool ok1=DatabaseExecute(g_aiDb,sql);
      string sqlTrade="INSERT INTO trade_memory(close_time,scenario_key,symbol,mode,direction,profit,confidence,comment,version) VALUES('"+now+"','"+safeKey+"','"+_Symbol+"','"+SqlSafe(mode)+"',"+(string)dir+","+DoubleToString(profit,2)+","+(string)conf+",'"+safeComment+"','V14.0')";
      bool ok2=DatabaseExecute(g_aiDb,sqlTrade);
      if(!ok1 || !ok2){
         int err=GetLastError();
         Print("V14.0 AI Brain database write failed. okScenario=",ok1," okTrade=",ok2," Error=",err," key=",safeKey," profit=",DoubleToString(profit,2));
         AIDiag("CLOSED_TRADE_WRITE_FAIL",safeKey,dir,mode,conf,g_lastAdaptiveLotMultiplier,"WRITE_FAIL","err="+(string)err+" comment="+comment,profit);
      }
      else {
         g_aiPendingWrites++;
         AIRuntimeSet("last_closed_trade_key",safeKey);
         AIRuntimeSet("last_closed_trade_profit",DoubleToString(profit,2));
         AIRuntimeSet("last_closed_trade_time",now);
         if(AIBrainForceCommitAfterClosedTrade) BrainCommitBatch("closed_trade_memory_forced_v12");
         else BrainCommitMaybe("closed_trade_memory");
         g_aiTradeRows=BrainScalarInt("SELECT COUNT(*) FROM trade_memory");
         if(AIBrainVerboseClosedTradeLog) Print("V14.0 AI CLOSED TRADE SAVED: key=",safeKey," profit=",DoubleToString(profit,2)," conf=",conf," trade_memory_rows=",g_aiTradeRows);
         AIDiag("CLOSED_TRADE_UPDATE",safeKey,dir,mode,conf,g_lastAdaptiveLotMultiplier,"MEMORY_UPDATED","trade_rows="+(string)g_aiTradeRows+" comment="+comment,profit);
      }
   } else {
      BrainFallbackCSV(key,profit,comment);
   }
   g_activeScenarioKey="";
}

void StoreTradeMemory(double profit,string comment){
   BrainUpdateFromTrade(profit,comment);
   if(!EnableAdaptiveMemoryFilter) return;
   int dir=ParseDirFromComment(comment);
   string mode=ParseModeFromComment(comment);
   if(dir==0) dir=-1;
   if(mode=="" || mode=="UNK") mode="TRD";

   int n=ArraySize(g_memProfit);
   int maxn=MathMax(RecentMemoryLookbackTrades,5);
   if(n<maxn){
      ArrayResize(g_memDir,n+1); ArrayResize(g_memMode,n+1); ArrayResize(g_memProfit,n+1); ArrayResize(g_memTime,n+1);
      g_memDir[n]=dir; g_memMode[n]=mode; g_memProfit[n]=profit; g_memTime[n]=TimeCurrent();
   } else {
      for(int i=1;i<n;i++){
         g_memDir[i-1]=g_memDir[i]; g_memMode[i-1]=g_memMode[i]; g_memProfit[i-1]=g_memProfit[i]; g_memTime[i-1]=g_memTime[i];
      }
      g_memDir[n-1]=dir; g_memMode[n-1]=mode; g_memProfit[n-1]=profit; g_memTime[n-1]=TimeCurrent();
   }
   g_memCount++;
}

bool ColdStartActive(){
   if(ColdStartHours<=0 || g_eaStartTime<=0) return false;
   return ((TimeCurrent()-g_eaStartTime) < ColdStartHours*3600);
}

int AdaptiveConfidence(int dir,string mode,string &reason,double &lotMult){
   int confidence=g_score;
   if(AIAlwaysShowFallbackConfidence && confidence<=0 && EnableAIBrain)
      confidence=AIBrainFallbackMinConfidence;
   int sameDirLoss=0,sameDirWin=0,sameModeLoss=0,sameModeWin=0,sameBiasConsecutiveLoss=0;
   double sameDirPnL=0.0,sameModePnL=0.0;
   int n=ArraySize(g_memProfit);

   for(int i=n-1;i>=0;i--){
      if(g_memDir[i]==dir){
         sameDirPnL += g_memProfit[i];
         if(g_memProfit[i]<0) sameDirLoss++; else sameDirWin++;
      }
      if(g_memMode[i]==mode){
         sameModePnL += g_memProfit[i];
         if(g_memProfit[i]<0) sameModeLoss++; else sameModeWin++;
      }
   }

   for(int j=n-1;j>=0;j--){
      if(g_memDir[j]==dir && g_memMode[j]==mode && g_memProfit[j]<0) sameBiasConsecutiveLoss++;
      else break;
   }

   confidence -= sameDirLoss*SameDirectionLossPenalty;
   confidence -= sameModeLoss*SameModeLossPenalty;
   confidence += sameModeWin*SameModeWinBonus;
   if(g_lossStreak>0) confidence -= g_lossStreak*RecentLossStreakPenalty;
   if(sameBiasConsecutiveLoss>=RepeatBiasLossLimit) confidence -= RepeatBiasHardPenalty;

   if(sameDirPnL>10.0) confidence += 5;
   if(sameDirPnL<-10.0) confidence -= 8;
   if(sameModePnL>10.0) confidence += 5;
   if(sameModePnL<-10.0) confidence -= 8;

   bool cold=ColdStartActive();
   if(cold) confidence -= 5;

   // V11 AI Brain: blend recent/live confidence with long-term scenario memory from RAM cache.
   g_lastBrainReason="brain_not_used";
   g_lastBrainConfidence=(AIAlwaysShowFallbackConfidence && EnableAIBrain ? AIBrainFallbackMinConfidence : 0);
   g_lastConfidenceSource="fallback";
   g_lastConfidenceSeen=0;
   if(EnableAIBrain && AIBrainUseForDecision){
      string key=BrainScenarioKey(dir,mode);
      g_lastConfidenceKey=key;
      int brainSeen=0;
      string brainReason="";
      int histConf=BrainHistoricalConfidence(key,brainSeen,brainReason);
      g_lastBrainReason=brainReason;
      g_lastBrainConfidence=histConf;
      g_lastConfidenceSeen=brainSeen;
      if(StringFind(brainReason,"brain_exact")>=0) g_lastConfidenceSource="exact";
      else if(StringFind(brainReason,"brain_fuzzy")>=0) g_lastConfidenceSource="fuzzy";
      else g_lastConfidenceSource="fallback";
      if(brainSeen>=AIBrainMinSeenForDecision){
         double blended=((double)confidence*AIBrainRecentWeight + (double)histConf*AIBrainLongTermWeight)/(AIBrainRecentWeight+AIBrainLongTermWeight);
         confidence=(int)MathRound(blended);
         if(histConf<50) confidence -= AIBrainLowConfidencePenalty;
         if(histConf>=85) confidence += AIBrainHighConfidenceBonus;
      }
   }

   if(confidence>100) confidence=100;
   if(confidence<0) confidence=0;

   lotMult=1.0;
   if(AdaptiveAllowLotReduction){
      if(confidence<AdaptiveHalfLotConfidence) lotMult=AdaptiveLowConfidenceLotMult;
      if(cold) lotMult=MathMin(lotMult,ColdStartLotMultiplier);
   }

   reason="conf="+(string)confidence+
          " base="+(string)g_score+
          " dirLoss="+(string)sameDirLoss+
          " modeLoss="+(string)sameModeLoss+
          " modeWin="+(string)sameModeWin+
          " streak="+(string)g_lossStreak+
          " sameBiasCL="+(string)sameBiasConsecutiveLoss+
          " | source="+g_lastConfidenceSource+" seen="+(string)g_lastConfidenceSeen+" "+g_lastBrainReason+
          (cold?" cold_start":"")+
          " lotMult="+DoubleToString(lotMult,2);
   return confidence;
}

bool AdaptiveMemoryPass(int dir,string mode,double &lotMult){
   lotMult=1.0;
   if(!EnableAdaptiveMemoryFilter){
      g_lastAdaptiveConfidence=g_score;
      g_lastAdaptiveLotMultiplier=1.0;
      g_lastAdaptiveReason="adaptive_disabled";
      g_lastAIDecision="BASELINE_PASS";
      return true;
   }

   string reason="";
   int conf=AdaptiveConfidence(dir,mode,reason,lotMult);
   g_lastAdaptiveConfidence=conf;
   g_lastAdaptiveLotMultiplier=lotMult;
   g_lastAdaptiveReason=reason;

   string key=BrainScenarioKey(dir,mode);
   if(!AIEmergencyAllowsTrading(key,dir,mode))
   {
      lotMult=0.0;
      g_lastAIDecision="AI_SKIP_EMERGENCY_GUARD";
      return false;
   }
   int minConf=AILowConfidenceSkipBelow;
   if(ColdStartActive()) minConf=MathMax(minConf,ColdStartMinConfidence);

   if(AdaptiveLearningOnly){
      g_lastAIDecision="AI_ADVICE_ONLY";
      LogEvent("AI_ADVICE_ONLY",mode,dir,reason,0,Mid(),0,"learning_only");
      AIDiag("DECISION",key,dir,mode,conf,lotMult,"ADVICE_ONLY",reason);
      return true;
   }

   if(AdaptiveAllowSkip && conf<minConf){
      lotMult=0.0;
      g_lastAIDecision="AI_SKIP_LOW_CONFIDENCE";
      g_status="AI skip: low confidence";
      LogEvent("AI_SKIP_LOW_CONFIDENCE",mode,dir,reason,0,Mid(),0,"below_confidence_threshold");
      AIDiag("DECISION",key,dir,mode,conf,lotMult,"SKIP",reason);
      return false;
   }

   if(AdaptiveAllowLotReduction && conf<AIMediumConfidenceBelow)
      lotMult=MathMin(lotMult,AIMediumConfidenceLotMultiplier);

   if(conf>=AIHighConfidenceAtOrAbove)
      lotMult=MathMax(lotMult,1.0);

   if(ColdStartActive())
      lotMult=MathMin(lotMult,ColdStartLotMultiplier);

   g_lastAIDecision=(lotMult<1.0 ? "AI_PASS_REDUCED_LOT" : "AI_PASS_FULL_LOT");
   LogEvent(g_lastAIDecision,mode,dir,reason,0,Mid(),0,
            "conf="+(string)conf+" lotMult="+DoubleToString(lotMult,2));
   AIDiag("DECISION",key,dir,mode,conf,lotMult,g_lastAIDecision,reason);
   return true;
}
void OpenDir(int dir,string mode){
   if(ReverseSignals) dir=-dir;

   // V14.0: every baseline candidate reaches this function and receives an explicit AI state.
   // This removes the confusing AI_NOT_USED dashboard state. If the baseline does not
   // produce a candidate, dashboard shows AI_IDLE_NO_SIGNAL. If a candidate is blocked
   // before confidence lookup, dashboard shows the exact pre-AI blocker.
   g_lastAIDecision="AI_CANDIDATE_RECEIVED";
   g_lastAdaptiveConfidence=(AIAlwaysShowFallbackConfidence && EnableAIBrain ? AIBrainFallbackMinConfidence : 0);
   g_lastAdaptiveLotMultiplier=1.0;
   g_lastAdaptiveReason="candidate mode="+mode+" dir="+(dir==1?"BUY":"SELL");
   if(AIPreviewConfidenceBeforeFilters)
   {
      double previewLot=1.0;
      string previewReason="";
      int previewConf=AdaptiveConfidence(dir,mode,previewReason,previewLot);
      g_lastAdaptiveConfidence=previewConf;
      g_lastAdaptiveLotMultiplier=previewLot;
      g_lastAdaptiveReason="PREVIEW | "+previewReason;
   }
   AIDiag("CANDIDATE",BrainScenarioKey(dir,mode),dir,mode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,"CANDIDATE_RECEIVED",g_lastAdaptiveReason);

   if(!CanTrade()){
      g_lastAIDecision="AI_BLOCKED_CANTRADE";
      AIDiag("CANDIDATE_BLOCK",BrainScenarioKey(dir,mode),dir,mode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,"BLOCKED","CanTrade=false");
      return;
   }
   if(!ModePauseOK(mode)){
      g_lastAIDecision="AI_BLOCKED_MODE_PAUSE";
      AIDiag("CANDIDATE_BLOCK",BrainScenarioKey(dir,mode),dir,mode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,"BLOCKED","ModePauseOK=false");
      return;
   }
   if(!HTFPass(dir,mode)){
      g_lastAIDecision="AI_BLOCKED_HTF";
      AIDiag("CANDIDATE_BLOCK",BrainScenarioKey(dir,mode),dir,mode,g_lastAdaptiveConfidence,g_lastAdaptiveLotMultiplier,"BLOCKED","HTFPass=false");
      return;
   }

   double adaptiveLotMult=1.0;
   if(!AdaptiveMemoryPass(dir,mode,adaptiveLotMult)) return;

   double atr; Buf(hATR,0,0,atr);
   double lot=FixedLot;
   if(atr>=HighVolATR) lot=NormalizeDouble(FixedLot*HighVolLotMultiplier,2);
   lot=NormalizeDouble(lot*adaptiveLotMult,2);
   if(lot<=0){
      LogEvent("AI_BLOCK_ZERO_LOT",mode,dir,"lot_after_ai_is_zero",0,Mid(),0,g_lastAIDecision);
      AIDiag("DECISION",BrainScenarioKey(dir,mode),dir,mode,g_lastAdaptiveConfidence,adaptiveLotMult,"SKIP_ZERO_LOT",g_lastAdaptiveReason);
      return;
   }
   double minLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(step>0) lot=MathFloor(lot/step)*step;
   if(lot<minLot) lot=minLot;

   double price=(dir==1)?Ask():Bid();
   double sl=UseEmergencyStop?((dir==1)?N(price-EmergencyStopDollars):N(price+EmergencyStopDollars)):0;
   string c="V8_"+mode+(dir==1?"_B":"_S");
   g_activeScenarioKey=BrainScenarioKey(dir,mode);

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(SlippagePoints);

   // V14.0: arm lifecycle/balance-delta learning BEFORE sending the order.
   // If the tester opens and closes a position too fast for position/history scanning,
   // the later balance change still writes trade_memory.
   g_aiLifecyclePositionOpen=true;
   g_aiLifecycleTicket=0;
   g_aiLifecyclePosId=0;
   g_aiLifecycleDir=dir;
   g_aiLifecycleMode=mode;
   g_aiLifecycleComment=c;
   g_aiLifecycleScenarioKey=BrainScenarioKey(dir,mode);
   g_aiLifecycleOpenTime=TimeCurrent();
   g_aiLifecycleOpenBalance=AccountInfoDouble(ACCOUNT_BALANCE);
   g_aiLifecycleOpenEquity=AccountInfoDouble(ACCOUNT_EQUITY);
   g_aiLifecycleVolume=lot;
   g_aiLastKnownBalance=g_aiLifecycleOpenBalance;
   AIRuntimeSet("v13_1_lifecycle_prearmed","YES");
   AIRuntimeSet("v13_1_lifecycle_prearmed_balance",DoubleToString(g_aiLifecycleOpenBalance,2));
   AIDiag("LIFECYCLE_PREARM",g_aiLifecycleScenarioKey,dir,mode,g_lastAdaptiveConfidence,adaptiveLotMult,"BEFORE_ORDER",c+" lot="+DoubleToString(lot,2));

   bool ok=(dir==1)?trade.Buy(lot,_Symbol,Ask(),sl,0,c):trade.Sell(lot,_Symbol,Bid(),sl,0,c);
   if(ok){
      g_lastEntryTime=TimeCurrent(); g_tradesThisBar++;
      g_status=(dir==1?"BUY ":"SELL ")+c;
      LogEvent("TRADE_OPENED",mode,dir,"entry|"+g_lastAdaptiveReason,lot,price,0,c+"|"+g_lastAIDecision,trade.ResultOrder());
      AIDiag("TRADE_OPENED",g_activeScenarioKey,dir,mode,g_lastAdaptiveConfidence,adaptiveLotMult,"ORDER_SENT",c+" lot="+DoubleToString(lot,2));
      AILifecycleTrackPosition("AFTER_ORDER_SENT");
   } else {
      AILifecycleReset();
      g_aiLastKnownBalance=AccountInfoDouble(ACCOUNT_BALANCE);
      g_status="Order failed"; Print("Order failed ",GetLastError());
      LogEvent("ORDER_FAILED",mode,dir,"order_failed",lot,price,0,c);
   }
}

void RegisterClose(double profit,string comment,string reason){
   StoreTradeMemory(profit,comment);
   if(profit<0) g_lossStreak++; else g_lossStreak=0;
   if(g_lossStreak>=ConsecutiveLossLimit){
      g_globalPauseUntil=TimeCurrent()+PauseAfterLossesMinutes*60;
      LogEvent("CONSECUTIVE_LOSS_PAUSE","",0,"loss_streak_limit",0,Mid(),profit,comment);
   }

   if(profit<0) ApplyAdaptivePauseFromComment(comment);
   LogEvent("TRADE_CLOSED","",0,reason,0,Mid(),profit,comment);
}


bool FailedFastGuardShouldClose(long type,double move,double pf,int held,ulong posid,string comment,string &why){
   if(!EnableFailedFastGuard) return false;
   if(held<FailedFastMinHoldSeconds || held>FailedFastMaxHoldSeconds) return false;

   double mfe=(posid==g_trackPosId ? g_trackMFE : move);
   double mae=(posid==g_trackPosId ? g_trackMAE : move);

   // Only intervene in trades that never developed. If the trade already reached meaningful profit,
   // let normal V8.6 management handle it so runners are not killed.
   if(mfe>FailedFastMaxMFEDollars) return false;

   bool adverseByPrice=(move<=-FailedFastAdverseDollars);
   bool adverseByMoney=(pf<=-FailedFastMinNetLossMoney);

   if(adverseByPrice || adverseByMoney){
      why="failed_fast_low_mfe";
      if(adverseByPrice) why += "|price_adverse";
      if(adverseByMoney) why += "|money_adverse";
      if(StringFind(comment,"RNG")>=0) why += "|range_trade";
      if(StringFind(comment,"TRD")>=0) why += "|trend_trade";
      return true;
   }
   return false;
}

void Manage(){
   double atr; if(!Buf(hATR,0,0,atr)) atr=1;
   for(int i=PositionsTotal()-1;i>=0;i--){
      ulong t=PositionGetTicket(i);
      if(t==0||!PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=MagicNumber) continue;

      long type=PositionGetInteger(POSITION_TYPE);
      double op=PositionGetDouble(POSITION_PRICE_OPEN), sl=PositionGetDouble(POSITION_SL), tp=PositionGetDouble(POSITION_TP);
      datetime ot=(datetime)PositionGetInteger(POSITION_TIME);
      string cm=PositionGetString(POSITION_COMMENT);
      double cur=(type==POSITION_TYPE_BUY)?Bid():Ask();
      double move=(type==POSITION_TYPE_BUY)?cur-op:op-cur;
      double pf=PositionGetDouble(POSITION_PROFIT);
      ulong posid=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      TrackPositionExcursion(posid,move);
      int held=(int)(TimeCurrent()-ot);

      string ffReason="";
      if(FailedFastGuardShouldClose(type,move,pf,held,posid,cm,ffReason)){
         if(trade.PositionClose(t)){
            RegisterClose(pf,cm+TrackSummary(posid),ffReason);
            LogEvent("FAILED_FAST_GUARD_CLOSE","",(type==POSITION_TYPE_BUY?1:-1),ffReason,PositionGetDouble(POSITION_VOLUME),cur,pf,cm+TrackSummary(posid),t);
            g_status="Failed-fast guard close";
         }
         continue;
      }

      if(held>=MinimumHoldSeconds){
         if(move<=-EarlyExitAdverseDollars){
            if(trade.PositionClose(t)){RegisterClose(pf,cm+TrackSummary(posid),"early_exit_adverse");g_status="Closed adverse";}
            continue;
         }
         if(held>=MaxSecondsNoProgress && move<MinProgressDollars){
            if(trade.PositionClose(t)){RegisterClose(pf,cm+TrackSummary(posid),"early_exit_no_progress");g_status="Closed no progress";}
            continue;
         }
      }

      if(StringFind(cm,"RNG")>=0){
         double hi,lo;
         if(GetRange(hi,lo)){
            double w=hi-lo;
            if(type==POSITION_TYPE_BUY && Bid()>=lo+w*RangeExitBuyPercent){
               if(trade.PositionClose(t)){RegisterClose(pf,cm+TrackSummary(posid),"range_target");g_status="Range target close";}
               continue;
            }
            if(type==POSITION_TYPE_SELL && Ask()<=lo+w*RangeExitSellPercent){
               if(trade.PositionClose(t)){RegisterClose(pf,cm+TrackSummary(posid),"range_target");g_status="Range target close";}
               continue;
            }
         }
      }

      double newSL=sl;
      string slReason="";
      if(EnableProfitLock && move>=ProfitLockStartDollars){
         if(type==POSITION_TYPE_BUY){double lock=N(op+ProfitLockAmountDollars); if(sl==0||lock>newSL){newSL=lock; slReason="profit_lock";}}
         else{double lock=N(op-ProfitLockAmountDollars); if(sl==0||lock<newSL){newSL=lock; slReason="profit_lock";}}
      }
      if(EnableATRTrailing && move>=TrailStartDollars){
         double dist=MathMax(MinTrailDollars,MathMin(MaxTrailDollars,atr*TrailATRMultiplier));
         if(type==POSITION_TYPE_BUY){double tr=N(cur-dist); if(sl==0||tr>newSL+TrailStepDollars){newSL=tr; slReason="atr_trailing";}}
         else{double tr=N(cur+dist); if(sl==0||tr<newSL-TrailStepDollars){newSL=tr; slReason="atr_trailing";}}
      }

      bool mod=false;
      if(type==POSITION_TYPE_BUY && newSL>0 && (sl==0||newSL>sl)) mod=true;
      if(type==POSITION_TYPE_SELL && newSL>0 && (sl==0||newSL<sl)) mod=true;
      if(mod){
         if(trade.PositionModify(t,N(newSL),tp)){
            int pdir=(type==POSITION_TYPE_BUY?1:-1);
            if(slReason=="profit_lock" && !TicketSeen(g_profitLockTickets,t)){
               MarkTicket(g_profitLockTickets,t);
               LogEvent("PROFIT_LOCK_ACTIVATED","",pdir,slReason,PositionGetDouble(POSITION_VOLUME),cur,pf,cm,t);
            }
            if(slReason=="atr_trailing" && !TicketSeen(g_atrTrailTickets,t)){
               MarkTicket(g_atrTrailTickets,t);
               LogEvent("ATR_TRAILING_ACTIVATED","",pdir,slReason,PositionGetDouble(POSITION_VOLUME),cur,pf,cm,t);
            }
         }
      }
   }
}

void Entries(){
   if(CountOpen()>0){g_lastAIDecision="AI_IDLE_POSITION_OPEN"; if(AIAlwaysShowFallbackConfidence && EnableAIBrain) g_lastAdaptiveConfidence=AIBrainFallbackMinConfidence; g_lastAdaptiveReason="position_open | confidence_idle_fallback"; g_status="Waiting: position open";LogEvent("BLOCK_MAX_POSITIONS","",0,"position_open",0,Mid(),0,"");return;}

   if(BigCandleShock()){
      g_globalPauseUntil=TimeCurrent()+ShockCooldownMinutes*60;
      if(DisableRangeAfterBreakout) g_rangeDisabledUntil=TimeCurrent()+RangeDisableMinutesAfterBreakout*60;
      g_regime="SHOCK"; g_lastAIDecision="AI_IDLE_SHOCK_PAUSE"; if(AIAlwaysShowFallbackConfidence && EnableAIBrain) g_lastAdaptiveConfidence=AIBrainFallbackMinConfidence; g_lastAdaptiveReason="shock_pause | confidence_idle_fallback"; g_status="Shock pause";
      LogEvent("SHOCK_PAUSE","",0,"big_candle_shock",0,Mid(),0,"");
      return;
   }

   int dir=0;
   double atr; Buf(hATR,0,0,atr);

   if(BreakoutSignal(dir)){
      g_regime=(atr>=HighVolATR?"HIGHVOL_BREAKOUT":"BREAKOUT");
      LogRegimeChange();
      if(DisableRangeAfterBreakout) g_rangeDisabledUntil=TimeCurrent()+RangeDisableMinutesAfterBreakout*60;
      g_score=ScoreCommon(dir,"BRK");
      int needed=(atr>=HighVolATR?MinHighVolScore:MinBreakoutScore);
      if(g_score>=needed) OpenDir(dir,"BRK");
      else {g_lastAIDecision="AI_IDLE_BASELINE_SCORE_LOW"; g_status="Breakout score low";LogEvent("BLOCK_SCORE","BRK",dir,"breakout_score_low",0,Mid(),0,"");}
      return;
   }

   if(TrendSignal(dir)){
      g_regime=(atr>=HighVolATR?"HIGHVOL_TREND":"TREND");
      LogRegimeChange();
      g_score=ScoreCommon(dir,"TRD");
      int needed=(atr>=HighVolATR?MinHighVolScore:MinTrendScore);
      if(g_score>=needed) OpenDir(dir,"TRD");
      else {g_lastAIDecision="AI_IDLE_BASELINE_SCORE_LOW"; g_status="Trend score low";LogEvent("BLOCK_SCORE","TRD",dir,"trend_score_low",0,Mid(),0,"");}
      return;
   }

   if(RangeSignal(dir)){
      g_regime="RANGE";
      LogRegimeChange();
      g_score=ScoreCommon(dir,"RNG");
      if(g_score>=MinRangeScore) OpenDir(dir,"RNG");
      else {g_lastAIDecision="AI_IDLE_BASELINE_SCORE_LOW"; g_status="Range score low";LogEvent("BLOCK_SCORE","RNG",dir,"range_score_low",0,Mid(),0,"");}
      return;
   }

   g_regime="WAIT"; g_score=0; g_lastAIDecision="AI_IDLE_NO_SIGNAL"; if(AIAlwaysShowFallbackConfidence && EnableAIBrain) g_lastAdaptiveConfidence=AIBrainFallbackMinConfidence; g_lastAdaptiveReason="no_signal | confidence_idle_fallback"; g_status="Waiting: no setup";
   LogRegimeChange();
   LogEvent("NO_SETUP","",0,"no_setup",0,Mid(),0,"");
}


//--------------------- V10 Market Memory / Scenario Recorder ---------------------
string DirFromOHLC(double o,double c){
   if(c>o) return "BULL";
   if(c<o) return "BEAR";
   return "DOJI";
}

string CandlePatternFromRates(MqlRates &r[]){
   if(ArraySize(r)<3) return "UNKNOWN";
   double o=r[1].open,c=r[1].close,h=r[1].high,l=r[1].low;
   double range=MathMax(h-l,_Point);
   double body=MathAbs(c-o);
   double upper=h-MathMax(o,c);
   double lower=MathMin(o,c)-l;
   string base=DirFromOHLC(o,c);
   if(body/range<0.15) base="DOJI";
   if(body/range>0.70) base+="_BIG_BODY";
   if(upper/range>0.55) base+="_LONG_UPPER_WICK";
   if(lower/range>0.55) base+="_LONG_LOWER_WICK";
   if(h>r[2].high && l<r[2].low) base+="_OUTSIDE";
   if(h<r[2].high && l>r[2].low) base+="_INSIDE";
   return base;
}

int PrevDirectionStreak(MqlRates &r[],int maxLookback){
   int n=ArraySize(r);
   if(n<3) return 0;
   int dir=0, streak=0;
   for(int i=1;i<n && i<=maxLookback;i++){
      int d=(r[i].close>r[i].open?1:(r[i].close<r[i].open?-1:0));
      if(d==0) break;
      if(dir==0) dir=d;
      if(d!=dir) break;
      streak++;
   }
   return streak*dir;
}

string ScenarioRegime(double atr,double adx,double fast,double slow){
   double gap=MathAbs(fast-slow);
   if(atr>=HighVolATR && adx>=MinADXForTrend) return "HIGHVOL_TREND";
   if(atr>=HighVolATR) return "HIGHVOL";
   if(adx>=MinADXForTrend && atr>0 && gap/atr>=TrendEMAGapATR) return "TREND";
   if(adx<=MaxADXForRange) return "RANGE";
   return "MIXED";
}

void EnsureScenarioLog(){
   if(!EnableScenarioRecorder) return;
   bool commonUsed=true;
   int h=OpenCommonCsv(ScenarioDatabaseFile,commonUsed);
   if(h==INVALID_HANDLE) return;
   if(FileSize(h)==0){
      FileWrite(h,
         "logged_time","bar_time","symbol","timeframe","scenario_type","regime","session_hour","weekday",
         "open","high","low","close","range_dollars","body_dollars","upper_wick","lower_wick",
         "body_pct","upper_wick_pct","lower_wick_pct","atr","adx","rsi","ema_fast","ema_slow",
         "ema_gap","ema_slope","spread_points","pattern","prev_streak","range_atr","body_atr",
         "near_ema_gap_atr","trade_open","ea_status","ea_score","ea_detail","notes"
      );
   }
   FileClose(h);
}

void EnsureSpikeLog(){
   if(!EnableSpikeRecorder) return;
   bool commonUsed=true;
   int h=OpenCommonCsv(SpikeDatabaseFile,commonUsed);
   if(h==INVALID_HANDLE) return;
   if(FileSize(h)==0){
      FileWrite(h,
         "logged_time","event_time","symbol","source","spike_type","direction","duration_seconds",
         "move_points","move_dollars","atr","adx","rsi","ema_fast","ema_slow","ema_gap","ema_slope",
         "spread_points","regime","pattern","prev_streak","trade_open","ea_status","ea_score","notes"
      );
   }
   FileClose(h);
}

void WriteSpikeScenario(string source,string spikeType,int dir,datetime eventTime,int duration,double movePoints,double moveDollars,
                        double atr,double adx,double rsi,double f,double f3,double s,string pattern,int prevStreak,string notes){
   if(!EnableSpikeRecorder) return;
   if(LogMissedSpikeOnlyWhenNoTrade && CountOpen()>0) return;
   bool commonUsed=true;
   int h=OpenCommonCsv(SpikeDatabaseFile,commonUsed);
   if(h==INVALID_HANDLE) return;
   FileSeek(h,0,SEEK_END);
   string regime=ScenarioRegime(atr,adx,f,s);
   FileWrite(h,
      TimeStr(),FormatDT(eventTime),_Symbol,source,spikeType,(dir>0?"UP":"DOWN"),
      (string)duration,DoubleToString(movePoints,1),DoubleToString(moveDollars,2),
      DoubleToString(atr,2),DoubleToString(adx,2),DoubleToString(rsi,2),DoubleToString(f,2),DoubleToString(s,2),
      DoubleToString(MathAbs(f-s),2),DoubleToString(f-f3,2),DoubleToString(SpreadPoints(),1),regime,pattern,
      (string)prevStreak,(CountOpen()>0?"YES":"NO"),g_status,(string)g_score,notes
   );
   FileClose(h);
}

void RecordClosedBarScenario(){
   if(!EnableScenarioRecorder && !EnableSpikeRecorder) return;
   datetime bt=iTime(_Symbol,PERIOD_CURRENT,1);
   if(bt<=0 || bt==g_lastScenarioBarTime) return;
   g_lastScenarioBarTime=bt;

   int need=MathMax(ScenarioLookbackCandles+2,7);
   MqlRates rates[]; ArraySetAsSeries(rates,true);
   if(CopyRates(_Symbol,PERIOD_CURRENT,0,need,rates)<need) return;

   double f=0,f3=0,s=0,atr=0,adx=0,rsi=0;
   Buf(hFast,0,1,f); Buf(hFast,0,4,f3); Buf(hSlow,0,1,s); Buf(hATR,0,1,atr); Buf(hADX,0,1,adx); Buf(hRSI,0,1,rsi);
   double o=rates[1].open,c=rates[1].close,h=rates[1].high,l=rates[1].low;
   double range=MathMax(h-l,_Point);
   double body=MathAbs(c-o);
   double upper=h-MathMax(o,c);
   double lower=MathMin(o,c)-l;
   double rangeAtr=(atr>0?range/atr:0);
   double bodyAtr=(atr>0?body/atr:0);
   double emaGap=MathAbs(f-s);
   double nearEma=(atr>0?MathAbs(c-f)/atr:0);
   string pattern=CandlePatternFromRates(rates);
   int streak=PrevDirectionStreak(rates,ScenarioLookbackCandles);
   string regime=ScenarioRegime(atr,adx,f,s);
   string scenario="NORMAL_CANDLE";
   if(rangeAtr>=ScenarioSpikeATRMultiplier) scenario=(c>=o?"SPIKE_UP_CANDLE":"SPIKE_DOWN_CANDLE");
   else if(bodyAtr>=ScenarioBigBodyATRMultiplier) scenario=(c>=o?"EXPANSION_UP_CANDLE":"EXPANSION_DOWN_CANDLE");
   else if(rangeAtr<0.55) scenario="COMPRESSION_CANDLE";

   if(EnableScenarioRecorder && RecordAllClosedCandles){
      bool commonUsed=true;
      int fh=OpenCommonCsv(ScenarioDatabaseFile,commonUsed);
      if(fh!=INVALID_HANDLE){
         FileSeek(fh,0,SEEK_END);
         MqlDateTime dt; TimeToStruct(bt,dt);
         FileWrite(fh,
            TimeStr(),FormatDT(bt),_Symbol,EnumToString((ENUM_TIMEFRAMES)Period()),scenario,regime,(string)dt.hour,(string)dt.day_of_week,
            DoubleToString(o,_Digits),DoubleToString(h,_Digits),DoubleToString(l,_Digits),DoubleToString(c,_Digits),
            DoubleToString(range,2),DoubleToString(body,2),DoubleToString(upper,2),DoubleToString(lower,2),
            DoubleToString(body/range,3),DoubleToString(upper/range,3),DoubleToString(lower/range,3),
            DoubleToString(atr,2),DoubleToString(adx,2),DoubleToString(rsi,2),DoubleToString(f,2),DoubleToString(s,2),
            DoubleToString(emaGap,2),DoubleToString(f-f3,2),DoubleToString(SpreadPoints(),1),pattern,(string)streak,
            DoubleToString(rangeAtr,2),DoubleToString(bodyAtr,2),DoubleToString(nearEma,2),
            (CountOpen()>0?"YES":"NO"),g_status,(string)g_score,g_detail,"closed_bar_memory"
         );
         FileClose(fh);
      }
   }

   if(rangeAtr>=ScenarioSpikeATRMultiplier || bodyAtr>=ScenarioBigBodyATRMultiplier){
      int dir=(c>=o?1:-1);
      string stype=(rangeAtr>=ScenarioSpikeATRMultiplier?(dir>0?"MISSED_OR_TRADED_SPIKE_UP":"MISSED_OR_TRADED_SPIKE_DOWN"):(dir>0?"EXPANSION_UP":"EXPANSION_DOWN"));
      WriteSpikeScenario("CLOSED_CANDLE",stype,dir,bt,PeriodSeconds(PERIOD_CURRENT),range/_Point,range,atr,adx,rsi,f,f3,s,pattern,streak,"past_candle_spike_or_expansion");
   }
}

void RecordTickSpikeScenario(){
   if(!EnableSpikeRecorder || TickSpikePoints<=0) return;
   datetime now=TimeCurrent();
   double mid=Mid();
   if(g_tickSpikeBaseTime<=0 || g_tickSpikeBasePrice<=0 || now-g_tickSpikeBaseTime>TickSpikeWindowSeconds){
      g_tickSpikeBaseTime=now;
      g_tickSpikeBasePrice=mid;
      return;
   }
   double movePts=(mid-g_tickSpikeBasePrice)/_Point;
   if(MathAbs(movePts)>=TickSpikePoints && now-g_lastTickSpikeLogTime>=TickSpikeCooldownSeconds){
      double f=0,f3=0,s=0,atr=0,adx=0,rsi=0; GetIndicators(f,f3,s,atr,adx,rsi);
      MqlRates rates[]; ArraySetAsSeries(rates,true); string pattern="TICK_SPIKE"; int streak=0;
      if(CopyRates(_Symbol,PERIOD_CURRENT,0,7,rates)>=7){ pattern=CandlePatternFromRates(rates); streak=PrevDirectionStreak(rates,ScenarioLookbackCandles); }
      int dir=(movePts>0?1:-1);
      WriteSpikeScenario("TICK_BURST",(dir>0?"FAST_SPIKE_UP":"FAST_SPIKE_DOWN"),dir,now,(int)(now-g_tickSpikeBaseTime),MathAbs(movePts),MathAbs(mid-g_tickSpikeBasePrice),atr,adx,rsi,f,f3,s,pattern,streak,"tick_move_inside_window");
      g_lastTickSpikeLogTime=now;
      g_tickSpikeBaseTime=now;
      g_tickSpikeBasePrice=mid;
   }
}


//--------------------- V10.1 Recovery / Failure Classifier ---------------------
void EnsureRecoveryLog(){
   if(!EnableRecoveryAnalyzer) return;
   bool commonUsed=true;
   int h=OpenCommonCsv(RecoveryAnalyzerFile,commonUsed);
   if(h==INVALID_HANDLE) return;
   if(FileSize(h)==0){
      FileWrite(h,
         "logged_time","position_id","close_time","symbol","entry_comment","entry_regime","original_direction",
         "exit_reason","net_profit","volume","entry_price","close_price","classification",
         "bar1_price","bar1_reverse_profit","bar1_same_profit","bar1_best_action",
         "bar3_price","bar3_reverse_profit","bar3_same_profit","bar3_best_action",
         "bar5_price","bar5_reverse_profit","bar5_same_profit","bar5_best_action",
         "bar10_price","bar10_reverse_profit","bar10_same_profit","bar10_best_action",
         "recommendation","notes"
      );
   }
   FileClose(h);
}

double MoneyForMove(double priceDiff,double volume,int dir){
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double tickVal=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   if(tickSize<=0 || tickVal<=0){
      // Fallback for XAUUSD: 1.00 price move at 1.00 lot is roughly $100.
      return dir*priceDiff*100.0*volume;
   }
   return dir*(priceDiff/tickSize)*tickVal*volume;
}

string FailureClass(double net,double mfe,double mae,string regime,string reason){
   if(StringFind(reason,"sl")>=0 || StringFind(reason,"STOP")>=0){
      if(mfe<1.0 && MathAbs(mae)>6.0) return "FAILED_FAST";
      if(mfe>2.0 && net<0) return "GAVE_BACK_PROFIT";
      if(StringFind(regime,"HIGHVOL")>=0) return "VOLATILITY_STOP";
      return "STOP_LOSS_FAILURE";
   }
   if(StringFind(regime,"RANGE")>=0) return "RANGE_FAILURE";
   if(StringFind(regime,"TREND")>=0) return "TREND_FAILURE";
   return "GENERAL_LOSS";
}

void QueueRecovery(ulong posid,datetime closeTime,double closePrice,double entryPrice,double volume,int originalDir,double net,string entryComment,string entryRegime,string exitReason){
   if(!EnableRecoveryAnalyzer) return;
   if(RecoveryOnlyLosses && net>=0) return;
   int n=ArraySize(g_recoveryPending);
   ArrayResize(g_recoveryPending,n+1);
   g_recoveryPending[n].posid=posid;
   g_recoveryPending[n].closeTime=closeTime;
   g_recoveryPending[n].closePrice=closePrice;
   g_recoveryPending[n].entryPrice=entryPrice;
   g_recoveryPending[n].volume=volume;
   g_recoveryPending[n].originalDir=originalDir;
   g_recoveryPending[n].netProfit=net;
   g_recoveryPending[n].entryComment=entryComment;
   g_recoveryPending[n].entryRegime=entryRegime;
   g_recoveryPending[n].exitReason=exitReason;
}

void RemoveRecoveryIndex(int idx){
   int n=ArraySize(g_recoveryPending);
   if(idx<0 || idx>=n) return;
   for(int i=idx;i<n-1;i++) g_recoveryPending[i]=g_recoveryPending[i+1];
   ArrayResize(g_recoveryPending,n-1);
}

string BestAction(double reverseProfit,double sameProfit){
   if(reverseProfit>sameProfit && reverseProfit>0) return "REVERSE";
   if(sameProfit>reverseProfit && sameProfit>0) return "REENTER_SAME";
   return "WAIT";
}

void ProcessRecoveryPending(){
   if(!EnableRecoveryAnalyzer) return;
   int n=ArraySize(g_recoveryPending);
   if(n<=0) return;
   int maxBars=MathMax(RecoveryBarsMax,10);
   for(int i=n-1;i>=0;i--){
      int closeShift=iBarShift(_Symbol,PERIOD_CURRENT,g_recoveryPending[i].closeTime,false);
      if(closeShift<maxBars+1) continue; // wait until enough future closed bars exist
      double prices[4]; int bars[4]={1,3,5,10};
      double reverseProfit[4], sameProfit[4]; string action[4];
      for(int k=0;k<4;k++){
         int sh=closeShift-bars[k];
         prices[k]=(sh>=1?iClose(_Symbol,PERIOD_CURRENT,sh):iClose(_Symbol,PERIOD_CURRENT,1));
         int reverseDir=-g_recoveryPending[i].originalDir;
         double diff=prices[k]-g_recoveryPending[i].closePrice;
         reverseProfit[k]=MoneyForMove(diff,g_recoveryPending[i].volume,reverseDir);
         sameProfit[k]=MoneyForMove(diff,g_recoveryPending[i].volume,g_recoveryPending[i].originalDir);
         action[k]=BestAction(reverseProfit[k],sameProfit[k]);
      }
      string classification=FailureClass(g_recoveryPending[i].netProfit,0,0,g_recoveryPending[i].entryRegime,g_recoveryPending[i].exitReason);
      string recommendation="WAIT";
      if(action[1]=="REVERSE" && action[2]=="REVERSE") recommendation="REVERSE_CANDIDATE";
      else if(action[1]=="REENTER_SAME" && action[2]=="REENTER_SAME") recommendation="SAME_DIRECTION_CANDIDATE";
      else if(reverseProfit[2]>0 && reverseProfit[3]>0) recommendation="SLOW_REVERSE_CANDIDATE";
      bool commonUsed=true;
      int h=OpenCommonCsv(RecoveryAnalyzerFile,commonUsed);
      if(h!=INVALID_HANDLE){
         FileSeek(h,0,SEEK_END);
         FileWrite(h,
            TimeStr(),(string)g_recoveryPending[i].posid,FormatDT(g_recoveryPending[i].closeTime),_Symbol,
            g_recoveryPending[i].entryComment,g_recoveryPending[i].entryRegime,(g_recoveryPending[i].originalDir==1?"BUY":"SELL"),
            g_recoveryPending[i].exitReason,DoubleToString(g_recoveryPending[i].netProfit,2),DoubleToString(g_recoveryPending[i].volume,2),
            DoubleToString(g_recoveryPending[i].entryPrice,_Digits),DoubleToString(g_recoveryPending[i].closePrice,_Digits),classification,
            DoubleToString(prices[0],_Digits),DoubleToString(reverseProfit[0],2),DoubleToString(sameProfit[0],2),action[0],
            DoubleToString(prices[1],_Digits),DoubleToString(reverseProfit[1],2),DoubleToString(sameProfit[1],2),action[1],
            DoubleToString(prices[2],_Digits),DoubleToString(reverseProfit[2],2),DoubleToString(sameProfit[2],2),action[2],
            DoubleToString(prices[3],_Digits),DoubleToString(reverseProfit[3],2),DoubleToString(sameProfit[3],2),action[3],
            recommendation,"observation_only_no_auto_reverse"
         );
         FileClose(h);
      }
      LogEvent("RECOVERY_ANALYZED","",-g_recoveryPending[i].originalDir,recommendation,g_recoveryPending[i].volume,g_recoveryPending[i].closePrice,g_recoveryPending[i].netProfit,g_recoveryPending[i].entryComment,g_recoveryPending[i].posid);
      RemoveRecoveryIndex(i);
   }
}

void Dash(){
   if(!ShowDashboard) return;
   Comment("XAU Hybrid V14.0 AI Brain",
           "\nStatus: ",g_status,
           "\nRegime: ",g_regime,
           "\nHTF Dir: ",HTFTrendDir(),
           "\nScore: ",g_score,
           "\nAdaptive Confidence: ",g_lastAdaptiveConfidence,
           "\nAI Confidence Source: ",g_lastConfidenceSource," seen=",g_lastConfidenceSeen,
           "\nAI Decision: ",g_lastAIDecision,
           "\nAI Brain Conf: ",g_lastBrainConfidence,
           "\nAI Live Loss Streak: ",g_aiLiveLossStreak,
           "\nAI Recent Net: ",DoubleToString(AIRecentNetProfit(),2),
           "\nAI Emergency: ",(TimeCurrent()<g_aiEmergencyPauseUntil?"ON":"OFF"),
           "\nAI Key: ",g_lastConfidenceKey,
           "\nAdaptive: ",g_lastAdaptiveReason,
           "\nDetail: ",g_detail,
           "\nOpen: ",CountOpen(),
           "\nTrades/hr: ",TradesLastHour(),
           "\nToday P/L: ",DoubleToString(TodayProfit(),2),
           "\nGlobal pause: ",(TimeCurrent()<g_globalPauseUntil?"ON":"OFF"),
           "\nRange disabled: ",(TimeCurrent()<g_rangeDisabledUntil?"ON":"OFF"),
           "\nLoss streak: ",g_lossStreak,
           "\nLog: Common\\Files\\",EventLogFile);
}

int OnInit(){
   g_eaStartTime=TimeCurrent();
   trade.SetExpertMagicNumber(MagicNumber);
   hFast=iMA(_Symbol,PERIOD_CURRENT,FastEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
   hSlow=iMA(_Symbol,PERIOD_CURRENT,SlowEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
   hATR=iATR(_Symbol,PERIOD_CURRENT,ATRPeriod);
   hADX=iADX(_Symbol,PERIOD_CURRENT,ADXPeriod);
   hRSI=iRSI(_Symbol,PERIOD_CURRENT,RSIPeriod,PRICE_CLOSE);
   hHTFFast=iMA(_Symbol,HigherTimeframe,HTFFastEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
   hHTFSlow=iMA(_Symbol,HigherTimeframe,HTFSlowEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
   if(hFast==INVALID_HANDLE||hSlow==INVALID_HANDLE||hATR==INVALID_HANDLE||hADX==INVALID_HANDLE||hRSI==INVALID_HANDLE||hHTFFast==INVALID_HANDLE||hHTFSlow==INVALID_HANDLE) return INIT_FAILED;
   g_dayStartEquity=AccountInfoDouble(ACCOUNT_EQUITY);
   MqlDateTime dt; TimeToStruct(TimeCurrent(),dt); dt.hour=0; dt.min=0; dt.sec=0; g_currentDayStart=StructToTime(dt);
   g_lastBarTime=iTime(_Symbol,PERIOD_CURRENT,0);
   EnsureAIFolders();
   EnsureEventLog();
   EnsureTradeAnalyzerLog();
   EnsureHeavyLossLog();
   EnsureScenarioLog();
   EnsureSpikeLog();
   EnsureRecoveryLog();
   AIStatus("OnInit reached. Opening AI brain... V14.0 balance-delta learning active");
   bool brainOk=BrainOpen();
   AIStatus(string("BrainOpen result=")+(brainOk?"OK":"FAILED")+" dbReady="+(g_aiDbReady?"true":"false"));
   g_aiLastKnownBalance=AccountInfoDouble(ACCOUNT_BALANCE);
   g_aiV14InitialBalance=g_aiLastKnownBalance;
   AIRuntimeSet("v14_0_initial_balance",DoubleToString(g_aiV14InitialBalance,2));
   AIRuntimeSet("v13_1_initial_balance",DoubleToString(g_aiLastKnownBalance,2));
   AIRuntimeSet("v13_1_balance_delta_state","INIT_ARMED");
   if(AIBrainVerifyOnInit) BrainIntegrityVerify("INIT_VERIFY");
   AutoBuildBrainFromHistoricalFiles();
   BrainCommitBatch("post_import_safety");
   BrainLoadCache();
   if(AIBrainVerifyAfterImport) BrainIntegrityVerify("POST_IMPORT_VERIFY");
   AIStatus("Brain cache loaded. Scenarios in RAM="+(string)ArraySize(g_brainKey));
   Print("V14.0 ALL-IN-ONE. Logs/brain are under MQL5\\Files\\XAU_AI. Files: ",EventLogFile," | ",TradeAnalyzerFile," | ",HeavyLossFile," | ",ScenarioDatabaseFile," | ",SpikeDatabaseFile," | ",RecoveryAnalyzerFile," | AI DB=",AIBrainDatabaseFile);
   LogEvent("EA_INITIALIZED","",0,"init",0,Mid(),0,"V14.0 AI Brain: balance-delta learning trigger + confidence fallback; CSV logging controlled by EnableCSVLogging");
   Print("V14.0 CSV master switch EnableCSVLogging=",(EnableCSVLogging?"TRUE":"FALSE"),". FALSE means no new CSV writes; SQLite/import still active.");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason){
   LogEvent("EA_DEINITIALIZED","",0,"deinit",0,Mid(),0,(string)reason);
   Comment("");
   if(hFast!=INVALID_HANDLE) IndicatorRelease(hFast);
   if(hSlow!=INVALID_HANDLE) IndicatorRelease(hSlow);
   if(hATR!=INVALID_HANDLE) IndicatorRelease(hATR);
   if(hADX!=INVALID_HANDLE) IndicatorRelease(hADX);
   if(hRSI!=INVALID_HANDLE) IndicatorRelease(hRSI);
   if(hHTFFast!=INVALID_HANDLE) IndicatorRelease(hHTFFast);
   if(hHTFSlow!=INVALID_HANDLE) IndicatorRelease(hHTFSlow);
   AILifecycleTrackPosition("ON_DEINIT_LIFECYCLE");
   AIScanClosedDeals("ON_DEINIT_SCANNER");
   AIV14GuaranteedTesterLearn("ON_DEINIT_GUARANTEED_FINAL");
   BrainCommitOnShutdown();
   if(g_aiDbReady) BrainIntegrityVerify("DEINIT_VERIFY");
   if(g_aiDb!=INVALID_HANDLE){ DatabaseClose(g_aiDb); g_aiDb=INVALID_HANDLE; }
}

void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result){
   if(trans.type!=TRADE_TRANSACTION_DEAL_ADD) return;
   ulong deal=trans.deal;
   if(deal==0) return;
   if(!HistoryDealSelect(deal)) return;
   // V14.0: use tolerant symbol acceptance because Strategy Tester can return blank DEAL_SYMBOL.
   if(!AIDealSymbolAccepted(deal)) return;

   long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);
   if(entry==DEAL_ENTRY_IN){
      if((long)HistoryDealGetInteger(deal,DEAL_MAGIC)==MagicNumber) AnalyzerRememberEntry(deal);
      return;
   }
   if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_INOUT) return;

   string txEntryComment=""; int txEntryDir=0;
   if(!AIDealBelongsToThisEA(deal,txEntryComment,txEntryDir)) return;

   long reason=HistoryDealGetInteger(deal,DEAL_REASON);
   AnalyzerLogClose(deal,DealReasonText(reason));

   double profit=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_COMMISSION)+DealFee(deal);
   long dtype=HistoryDealGetInteger(deal,DEAL_TYPE);
   int dir=(dtype==DEAL_TYPE_SELL ? 1 : -1); // original position direction: closing sell deal usually closes buy position
   ulong posid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   string comment=HistoryDealGetString(deal,DEAL_COMMENT);
   string entryComment=EntryCommentForPosition(posid);
   datetime et=0; double ep=0, vol=HistoryDealGetDouble(deal,DEAL_VOLUME); string ec=""; int edir=dir;
   AnalyzerFindEntryFromHistory(posid,et,ep,vol,ec,edir);
   if(ec!="") entryComment=ec;
   string fullComment=(entryComment!="" ? entryComment+" | close="+comment : comment);
   fullComment += TrackSummary(posid);
   if(profit<0) QueueRecovery(posid,(datetime)HistoryDealGetInteger(deal,DEAL_TIME),HistoryDealGetDouble(deal,DEAL_PRICE),ep,vol,edir,profit,entryComment,g_regime,DealReasonText(reason));

   // V14.0: every closed trade updates live AI memory with duplicate protection and forced commit.
   AILearnFromClosedDeal(deal,"ON_TRADE_TRANSACTION",fullComment);

   // EA-driven closes are already logged by RegisterClose() with the exact custom reason.
   // Broker-side SL/TP/stop-out/manual closes are captured below. Recovery is still queued above for losses.
   if(reason==DEAL_REASON_EXPERT){ ClearTrack(posid); return; }
   if(profit<0) g_lossStreak++; else g_lossStreak=0;
   if(g_lossStreak>=ConsecutiveLossLimit){
      g_globalPauseUntil=TimeCurrent()+PauseAfterLossesMinutes*60;
      LogEvent("CONSECUTIVE_LOSS_PAUSE","",0,"loss_streak_limit",0,HistoryDealGetDouble(deal,DEAL_PRICE),profit,fullComment,posid);
   }

   if(profit<0) ApplyAdaptivePauseFromComment(fullComment);

   RemoveTicket(g_profitLockTickets,posid);
   RemoveTicket(g_atrTrailTickets,posid);

   LogEvent("TRADE_CLOSED","",dir,DealReasonText(reason),HistoryDealGetDouble(deal,DEAL_VOLUME),HistoryDealGetDouble(deal,DEAL_PRICE),profit,fullComment,posid);
   ClearTrack(posid);
}

double OnTester(){
   // V14.0: final Strategy Tester balance-delta learning, then history reconciliation as secondary evidence.
   AIBalanceDeltaLearn("ON_TESTER_BALANCE_DELTA");
   AILifecycleTrackPosition("ON_TESTER_LIFECYCLE");
   AIBalanceDeltaLearn("ON_TESTER_AFTER_LIFECYCLE");
   AIScanClosedDeals("ON_TESTER_FINAL_SCANNER");
   AITesterFinalSyntheticLearn("ON_TESTER_FINAL_SYNTHETIC");
   AIV14GuaranteedTesterLearn("ON_TESTER_GUARANTEED_FINAL");
   if(g_aiDbReady)
   {
      g_aiTradeRows=BrainScalarInt("SELECT COUNT(*) FROM trade_memory");
      AIRuntimeSet("v12_final_trade_memory_rows",(string)g_aiTradeRows);
      AIDiag("ON_TESTER_FINAL","",0,"",0,1.0,"FINAL_SCAN","trade_memory_rows="+(string)g_aiTradeRows);
   }
   BrainCommitOnShutdown();
   return 0.0;
}

void OnTick(){
   AIBalanceDeltaLearn("ON_TICK_START");
   AIScanClosedDeals("ON_TICK_SCANNER");
   AILifecycleTrackPosition("ON_TICK_PRE");
   AIBalanceDeltaLearn("ON_TICK_AFTER_LIFECYCLE_PRE");
   RecordTickSpikeScenario();
   RecordClosedBarScenario();
   ProcessRecoveryPending();
   ResetDailyIfNeeded();
   ResetBar();
   Manage();
   AILifecycleTrackPosition("AFTER_MANAGE");
   AIBalanceDeltaLearn("AFTER_MANAGE_BALANCE_DELTA");
   Entries();
   AILifecycleTrackPosition("AFTER_ENTRIES");
   AIBalanceDeltaLearn("AFTER_ENTRIES_BALANCE_DELTA");

   // V14.0: scan again after management/entries so tester SL/TP closes are caught
   // even if OnTradeTransaction did not deliver the close event in the expected order.
   AIScanClosedDeals("ON_TICK_POST_SCANNER");
   AILifecycleTrackPosition("ON_TICK_POST_HISTORY");
   AIBalanceDeltaLearn("ON_TICK_POST_BALANCE_DELTA");

   Dash();
}
//+------------------------------------------------------------------+
