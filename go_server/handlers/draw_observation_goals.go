package handlers

// 球数指标：指标清单（doc/比赛分析工作台-复杂版指标清单）里跟球数有关的展示项，
// 原样取自前台分析已经算好的结果，供观察页和手机离线数据展示。
// 只做展示，不参与入选平、二次筛选和大小球模型的任何计算。
type drawObservationGoalIndicators struct {
	Tendency        string   `json:"tendency"`        // B14 / C02 大小球倾向
	HistoryAverage  *float64 `json:"historyAverage"`  // K09 / M01 历史平均球数
	RecentAverage   *float64 `json:"recentAverage"`   // M02 近期平均球数
	CombinedAverage *float64 `json:"combinedAverage"` // M03 综合均值
	// K10–K12：主队进球、主队单场最多、客队进球、客队单场最多、主队丢球、客队丢球（各队近期最多 5 场累计）。
	TeamTotals []interface{} `json:"teamTotals"`
	// 主队场均进球、客队场均进球、主队场均丢球、客队场均丢球、主队连续状态、客队连续状态。
	TeamAverages   []interface{}     `json:"teamAverages"`
	Pressure       []float64         `json:"pressure"`       // M06 / M07 大、小球压力
	Bands          platformGoalBands `json:"bands"`          // K13–K15 上档、本场、下档预测
	ZeroGoalAdvice string            `json:"zeroGoalAdvice"` // 零进球提示
	BalanceSignal  string            `json:"balanceSignal"`  // M18 均衡判断
	BalanceRows    []platformStatRow `json:"balanceRows"`    // M11–M17 按条件生成的警示
	// F02–F04：庄家、平台各自的进球数、比分、次选比分。
	Bookmaker platformGuidePrediction `json:"bookmaker"`
	Platform  platformGuidePrediction `json:"platform"`
	Evil      platformEvilCult        `json:"evil"` // G 小球组 / 追大组，以及主推逻辑的输入和 7 步评分
}

// response 必须已经过 attachAnalysisWeights（平台决策要用到盈亏市场）。
func drawObservationGoalValues(response *analysisMatchResponse) *drawObservationGoalIndicators {
	platform := buildPlatformDecision(response)
	if platform == nil {
		return nil
	}
	return &drawObservationGoalIndicators{
		Tendency:       response.QiuPrediction,
		HistoryAverage: response.HistoryGoalAverage, RecentAverage: response.RecentGoalAverage, CombinedAverage: response.CombinedGoalAverage,
		TeamTotals: response.QiuShuAll, TeamAverages: response.LiangDuiQiuShu, Pressure: response.QiushuAI,
		Bands: platform.Goals, ZeroGoalAdvice: platform.ZeroGoalAdvice,
		BalanceSignal: platform.GoalBalanceSignal, BalanceRows: platform.GoalBalanceAlertRows,
		Bookmaker: platform.Bookmaker, Platform: platform.Platform, Evil: platform.EvilCult,
	}
}
