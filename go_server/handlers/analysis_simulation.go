package handlers

import (
	"math"
)

// 散户羊群放大系数：真实彩民对热门的集中度是凸性的（热门越强，跟风越不成比例，
// 1.77 级热门可吸走 70%+ 资金），用幂变换 p^γ 模拟。γ=1 表示不放大。
// 用"竞彩模拟对比 vs 官方支持率"的批量差值回归校准时，只需调这一个值。
const retailHerdingGamma = 1.8

// simulatedHotColdIndexes 本地模拟冷热指数（约 -10 ~ +10，正值=资金变热，负值=遇冷）。
// 依据：欧赔初盘到即时盘的降赔幅度（降赔=真金白银进场），叠加亚盘主客投注热度偏移。
func simulatedHotColdIndexes(response *analysisMatchResponse) ([3]float64, bool) {
	current := response.averageOdds
	first := response.averageFirstOdds
	drops := [3]float64{}
	hasDrop := false
	if len(current) >= 3 && len(first) >= 3 {
		for index := 0; index < 3; index++ {
			if first[index] > 0 && current[index] > 0 {
				drops[index] = (first[index] - current[index]) / first[index] * 100
				hasDrop = true
			}
		}
	}

	homeHeatBias, guestHeatBias := 0.0, 0.0
	hasHeat := false
	if len(response.YapanAI) >= 2 && (response.YapanAI[0] > 0 || response.YapanAI[1] > 0) {
		homeHeatBias = (response.YapanAI[0] - 50) / 5
		guestHeatBias = (response.YapanAI[1] - 50) / 5
		hasHeat = true
	}
	if !hasDrop && !hasHeat {
		return [3]float64{}, false
	}

	return [3]float64{
		round2(clamp(drops[0]*0.6+homeHeatBias, -10, 10)),
		round2(clamp(drops[1]*0.6, -10, 10)),
		round2(clamp(drops[2]*0.6+guestHeatBias, -10, 10)),
	}, true
}

// ---------- 加权散户心理（模拟散户资金分布，纯本地计算，不使用竞彩数据） ----------
//
// 以平均欧赔隐含概率为基底，按五组本地信号做权重偏移：
//   1. 亚盘深度：散户追深盘强队，盘口越深强方加权越多；
//   2. 升降盘：即时盘相对初盘升盘 → 资金追强方，退盘 → 流出；
//   3. 历史交锋：交锋占优一方吸引跟风盘；
//   4. 最近状态：主客近5场场均净胜球差反映状态热度；
//   5. 综合均值：期望让球比实际盘口更深 → 强方被低估加权；
//      大小球盘口与球数均值决定平局权重（低于2.5中轴 → 平局加权）。

type retailWeightInputs struct {
	probabilities    [3]float64 // 隐含概率（百分比）
	handicapLine     float64    // 亚盘即时盘（主让为正）
	openingLine      float64    // 亚盘初盘
	goalLine         float64    // 大小球即时盘
	historyWinPct    float64
	historyLosePct   float64
	historyAvailable bool
	recentGoalDiff   float64 // 主客近5场场均净胜球差
	recentAvailable  bool
	combinedHandicap *float64 // 期望让球综合均值
	combinedGoals    *float64 // 球数综合均值
}

func simulatedRetailDistribution(in retailWeightInputs) [3]float64 {
	home, draw, away := in.probabilities[0], in.probabilities[1], in.probabilities[2]
	if home <= 0 || draw <= 0 || away <= 0 {
		return in.probabilities
	}

	sideShift := 0.0 // 正值偏向主队（百分点）
	// 1. 亚盘深度
	sideShift += clamp(in.handicapLine*3, -6, 6)
	// 2. 升降盘
	if in.openingLine != 0 || in.handicapLine != 0 {
		sideShift += clamp((in.handicapLine-in.openingLine)*8, -4, 4)
	}
	// 3. 历史交锋
	if in.historyAvailable {
		sideShift += clamp((in.historyWinPct-in.historyLosePct)*0.06, -4, 4)
	}
	// 4. 最近状态
	if in.recentAvailable {
		sideShift += clamp(in.recentGoalDiff*3, -4, 4)
	}
	// 5. 期望让球 vs 实际盘口
	if in.combinedHandicap != nil && in.handicapLine != 0 {
		sideShift += clamp((*in.combinedHandicap-in.handicapLine)*4, -3, 3)
	}
	sideShift = clamp(sideShift, -12, 12)

	// 平局权重：大小球盘口与球数均值加权成锚点，低盘/低均值 → 平局加权。
	goalAnchor := in.goalLine
	if in.combinedGoals != nil && goalAnchor > 0 {
		goalAnchor = goalAnchor*0.6 + *in.combinedGoals*0.4
	} else if in.combinedGoals != nil {
		goalAnchor = *in.combinedGoals
	}
	drawShift := 0.0
	if goalAnchor > 0 {
		drawShift = clamp((2.5-goalAnchor)*6, -5, 5)
	}

	home += sideShift
	away -= sideShift
	draw += drawShift
	// 平局的加减由主客按占比分摊，保持三项总量平衡。
	sideTotal := home + away
	if sideTotal > 0 {
		home -= drawShift * home / sideTotal
		away -= drawShift * away / sideTotal
	}

	home = clamp(home, 5, 85)
	draw = clamp(draw, 5, 85)
	away = clamp(away, 5, 85)

	// 6. 羊群放大：线性偏移之后做幂变换，模拟散户对热门的非线性集中。
	// 均势场次（三项接近）几乎不受影响，热门越突出放大越明显。
	home = math.Pow(home, retailHerdingGamma)
	draw = math.Pow(draw, retailHerdingGamma)
	away = math.Pow(away, retailHerdingGamma)

	total := home + draw + away
	return [3]float64{
		round2(home / total * 100),
		round2(draw / total * 100),
		round2(away / total * 100),
	}
}

// The comparison changes the stake distribution and settles at the same official prices.
func buildSimulatedSpfCompareMarket(response *analysisMatchResponse, official *bookmakerMarketResponse) (bookmakerMarketResponse, bool) {
	if official == nil || official.Simulated {
		return bookmakerMarketResponse{}, false
	}
	simOdds := [3]float64{official.Odds.Home, official.Odds.Draw, official.Odds.Away}
	distribution, ok := sanhuDistribution(*response)
	if !ok {
		return bookmakerMarketResponse{}, false
	}

	source := bookmakerOddsSource{Key: "sportterySim", Name: "竞彩模拟对比", Odds: simOdds}
	market := buildBookmakerMarket(source, distribution, true)
	market.Simulated = true

	market.SimulationNote = "采用本场竞彩胜平负赔率，按本地模拟支持率测算赔付和盈亏。冷热指数为本地推算。"

	if !market.OddsAvailable {
		market.SimulationNote = "竞彩胜平负赔率缺失，仅显示本地模拟支持率，盈亏暂缺。"
	}
	if hotCold, ok := simulatedHotColdIndexes(response); ok {
		applySimulatedHotCold(&market, hotCold)
	}
	return market, true
}

// applySimulatedHotCold 把模拟冷热指数写入官方值缺失的赛果行，返回是否有写入。
func applySimulatedHotCold(market *bookmakerMarketResponse, hotCold [3]float64) bool {
	applied := false
	for index := range market.BookmakerByOutcome {
		if index < 3 && market.BookmakerByOutcome[index].HotColdIndex == nil {
			market.BookmakerByOutcome[index].HotColdIndex = roundedFloatPointer(hotCold[index])
			applied = true
		}
	}
	return applied
}
