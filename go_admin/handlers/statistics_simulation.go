// Package handlers: statistics_simulation.go ports the H5 "模拟盘" (simulated
// Sporttery) layer so the admin statistics can settle the simulated
// trade-profit-alignment (庄家舒服) dimension the same way the H5 platform block
// does. The H5 markets sportterySim / sportteryRqspfSim are computed live in
// go_server and never stored; this file rebuilds their bookmaker profit from the
// same raw inputs the admin already loads (avg 欧赔 + 盘口 + 交锋/近况), matching
// go_server/handlers/analysis_simulation.go's algorithm.
package handlers

import "math"

const (
	// 竞彩单关返还率，与 go_server simulatedSportteryReturn 保持一致。
	simSportteryReturn = 0.88
	// 散户模拟系数，与 go_server analysis_simulation.go 保持一致（2026-11-30 按普通彩民
	// 的下注理由调整：竞彩赔率起点、赔率变动、排名、近况积分、交锋、亚盘小权重，
	// γ=1.8 跟风 + 20% 不跟风资金）。后台缺排名和竞彩初赔，这两项按 0 计。
	simRetailHerdingGamma  = 1.8
	simRetailRationalShare = 0.2
	// 各项不设上限，初赔→即时赔隐含概率变化超过此值视为数据异常，同 go_server。
	simRetailOddsMoveAnomaly = 20.0
	// 盈亏测算基数，与 go_server bookmakerTotalStake 保持一致。
	simTotalStake = 50000000.0
)

// simRetailInputs mirrors go_server retailWeightInputs.
type simRetailInputs struct {
	probabilities        [3]float64
	openingProbabilities *[3]float64
	handicapLine         float64
	historyWinPct        float64
	historyLosePct       float64
	historyAvailable     bool
	homeRecentPoints     float64
	homeRecentMatches    float64
	guestRecentPoints    float64
	guestRecentMatches   float64
	homeRank, guestRank  int
}

// simRetailDistribution ports go_server simulatedRetailDistribution: implied
// probability base shifted by 亚盘/大小球/历史/近况/均值 signals plus 羊群放大.
func simRetailDistribution(in simRetailInputs) [3]float64 {
	base := in.probabilities
	if base[0] <= 0 || base[1] <= 0 || base[2] <= 0 {
		return base
	}
	side := 0.0
	if o := in.openingProbabilities; o != nil && o[0] > 0 && o[2] > 0 {
		homeMove, awayMove := base[0]-o[0], base[2]-o[2]
		if math.Abs(homeMove) <= simRetailOddsMoveAnomaly && math.Abs(awayMove) <= simRetailOddsMoveAnomaly {
			side += (homeMove - awayMove) * 0.5
		}
	}
	if in.homeRank > 0 && in.guestRank > 0 {
		side += float64(in.guestRank-in.homeRank) * 0.3
	}
	if in.homeRecentMatches >= 3 && in.guestRecentMatches >= 3 {
		side += (in.homeRecentPoints/in.homeRecentMatches - in.guestRecentPoints/in.guestRecentMatches) * 2
	}
	if in.historyAvailable {
		side += (in.historyWinPct - in.historyLosePct) * 0.04
	}
	side += in.handicapLine * 1.5

	drawShift := statisticsClamp(3-math.Abs(base[0]-base[2])*0.2, -4, 3)
	if in.homeRank > 0 && in.guestRank > 0 && math.Abs(float64(in.homeRank-in.guestRank)) <= 3 {
		drawShift++
	}
	home, draw, away := base[0]+side, base[1]+drawShift, base[2]-side
	if sideTotal := home + away; sideTotal > 0 {
		home -= drawShift * home / sideTotal
		away -= drawShift * away / sideTotal
	}
	shifted := [3]float64{math.Max(home, 0.5), math.Max(draw, 0.5), math.Max(away, 0.5)}
	total := 0.0
	herded := [3]float64{}
	for i, v := range shifted {
		herded[i] = math.Pow(v, simRetailHerdingGamma)
		total += herded[i]
	}
	baseTotal := base[0] + base[1] + base[2]
	result := [3]float64{}
	for i := range herded {
		result[i] = statisticsRound2((1-simRetailRationalShare)*herded[i]/total*100 + simRetailRationalShare*base[i]/baseTotal*100)
	}
	return result
}

// simPoissonPMF ports go_server poissonPMF.
func simPoissonPMF(lambda float64, maxCount int) []float64 {
	values := make([]float64, maxCount+1)
	term := math.Exp(-lambda)
	values[0] = term
	for count := 1; count <= maxCount; count++ {
		term = term * lambda / float64(count)
		values[count] = term
	}
	return values
}

// simRqspfGoal ports go_server simulatedRqspfGoal: maps the Asian line to a
// Sporttery-style integer handicap. current/first are 亚盘即时/初盘 (主让为正),
// winProb/loseProb are implied 胜/负 probabilities.
func simRqspfGoal(current, first, winProb, loseProb float64) (int, bool) {
	line := current
	if line == 0 {
		line = first
	}
	hasLine := current != 0 || first != 0
	switch {
	case line >= 2.5:
		return -3, true
	case line >= 1.75:
		return -2, true
	case line >= 0.75:
		return -1, true
	case line <= -2.5:
		return 3, true
	case line <= -1.75:
		return 2, true
	case line <= -0.75:
		return 1, true
	}
	if !hasLine && winProb == 0 && loseProb == 0 {
		return 0, false
	}
	if winProb >= loseProb {
		return -1, true
	}
	return 1, true
}

// simRqspfProbabilities ports go_server simulatedRqspfProbabilities: a Poisson
// score matrix with total-goal expectation = 大小球即时盘 and score-diff = 亚盘盘口,
// re-settled to 胜/平/负 after applying the handicap goal.
func simRqspfProbabilities(goalCurrent, goalFirst, ahCurrent, ahFirst float64, goal int) ([3]float64, bool) {
	totalLine := goalCurrent
	if totalLine <= 0 {
		totalLine = goalFirst
	}
	if totalLine <= 0 {
		totalLine = 2.5
	}
	totalLine = statisticsClamp(totalLine, 1.2, 4.5)

	diff := statisticsClamp(ahCurrent, -3.5, 3.5)
	if diff == 0 {
		diff = statisticsClamp(ahFirst, -3.5, 3.5)
	}

	homeLambda := math.Max(0.15, (totalLine+diff)/2)
	guestLambda := math.Max(0.15, (totalLine-diff)/2)

	const maxGoals = 9
	homePMF := simPoissonPMF(homeLambda, maxGoals)
	guestPMF := simPoissonPMF(guestLambda, maxGoals)

	win, draw, lose := 0.0, 0.0, 0.0
	for h := 0; h <= maxGoals; h++ {
		for g := 0; g <= maxGoals; g++ {
			probability := homePMF[h] * guestPMF[g]
			adjusted := h + goal
			switch {
			case adjusted > g:
				win += probability
			case adjusted == g:
				draw += probability
			default:
				lose += probability
			}
		}
	}
	total := win + draw + lose
	if total <= 0 {
		return [3]float64{}, false
	}
	return [3]float64{win / total, draw / total, lose / total}, true
}

// simComfortDirection returns the outcome whose bookmaker profit is highest,
// rebuilt exactly like go_server buildBookmakerOutcomes (5000万池, round2 payout),
// with home winning ties (same as go_server's strict-greater comparison). ok=false
// when the strongest outcome is not actually a bookmaker profit.
func simComfortDirection(distribution, odds [3]float64) (string, bool) {
	keys := [3]string{"home", "draw", "away"}
	best, bestProfit := "", math.Inf(-1)
	for index := 0; index < 3; index++ {
		betStake := simTotalStake * distribution[index] / 100
		payout := statisticsRound2(betStake * odds[index])
		profit := statisticsRound2(simTotalStake - payout)
		if profit > bestProfit {
			best, bestProfit = keys[index], profit
		}
	}
	if best == "" || bestProfit <= 0 {
		return "", false
	}
	return best, true
}

// simSpfComfort rebuilds the 竞彩模拟对比(胜平负) market and returns its 庄家舒服 dir.
func simSpfComfort(oddsRow, pankouRow, historyRow map[string]interface{}, match statisticsMatch) (string, bool) {
	avg := pickAvgOdds(oddsRow)
	if avg == nil {
		return "", false
	}
	total := 1/avg[0] + 1/avg[1] + 1/avg[2]
	if total <= 0 {
		return "", false
	}
	odds := [3]float64{
		statisticsRound2(simSportteryReturn * avg[0] * total),
		statisticsRound2(simSportteryReturn * avg[1] * total),
		statisticsRound2(simSportteryReturn * avg[2] * total),
	}
	distribution := simRetailDistribution(buildSimRetailInputs(oddsRow, pankouRow, historyRow, match))
	return simComfortDirection(distribution, odds)
}

// simRqspfComfort rebuilds the 竞彩让球模拟 market and returns its 庄家舒服 dir.
func simRqspfComfort(oddsRow, pankouRow, historyRow map[string]interface{}, match statisticsMatch) (string, bool) {
	probs := statisticsProbabilities(oddsRow)
	if len(probs) < 3 {
		return "", false
	}
	ahFirst, ahCurrent, _ := statisticsPankouLinePair(pankouRow, "bet365_asia", "asia_data")
	goalFirst, goalCurrent, hasGoal := statisticsPankouLinePair(pankouRow, "bet365_dxq", "dxq_data")
	if !hasGoal || goalCurrent <= 0 {
		// go_server 用 max(近期均球, 历史均球) 兜底缺失的大小球即时盘。
		against, homeRecent, guestRecent := statisticsHistory(historyRow)
		_, historyGoals, hasHistory := statisticsHeadToHead(match, against)
		recentGoals, hasRecent := statisticsRecentGoals(homeRecent, guestRecent)
		fallback := 0.0
		if hasRecent {
			fallback = recentGoals
		}
		if hasHistory && historyGoals > fallback {
			fallback = historyGoals
		}
		if fallback > 0 {
			goalCurrent = statisticsRound2(fallback)
		}
	}

	goal, ok := simRqspfGoal(ahCurrent, ahFirst, probs[0], probs[2])
	if !ok {
		return "", false
	}
	probabilities, ok := simRqspfProbabilities(goalCurrent, goalFirst, ahCurrent, ahFirst, goal)
	if !ok {
		return "", false
	}
	odds := [3]float64{}
	distribution := [3]float64{}
	for index := 0; index < 3; index++ {
		probability := math.Max(probabilities[index], 0.005)
		odds[index] = statisticsRound2(statisticsClamp(simSportteryReturn/probability, 1.01, 60))
		distribution[index] = statisticsRound2(probabilities[index] * 100)
	}
	return simComfortDirection(distribution, odds)
}

// statisticsSimulatedComfort returns the aligned 庄家舒服 direction when the two
// simulated markets (胜平负 & 让球) agree — the admin analogue of go_server's
// pfProfitAlignmentWarningRows simulated branch and of statisticsBookmakerComfort
// for the official markets.
func statisticsSimulatedComfort(oddsRow, pankouRow, historyRow map[string]interface{}, match statisticsMatch) (string, bool) {
	spfDir, ok := simSpfComfort(oddsRow, pankouRow, historyRow, match)
	if !ok {
		return "", false
	}
	rqDir, ok := simRqspfComfort(oddsRow, pankouRow, historyRow, match)
	if !ok || spfDir != rqDir {
		return "", false
	}
	return spfDir, true
}

// buildSimRetailInputs assembles the 散户心理 inputs from the admin's loaded
// tables, matching go_server analysis.go's construction of retailWeightInputs.
func buildSimRetailInputs(oddsRow, pankouRow, historyRow map[string]interface{}, match statisticsMatch) simRetailInputs {
	in := simRetailInputs{}
	// 普通彩民看到的赔率：竞彩即时优先，否则平均欧赔，同 go_server retailBase。
	probs := statisticsProbabilities(oddsRow)
	if jc := statisticsSportteryOdds(statisticsValue(oddsRow, "sporttery_trade", "sportteryTrade")); len(jc) >= 3 {
		total := 1/jc[0] + 1/jc[1] + 1/jc[2]
		probs = []float64{100 / jc[0] / total, 100 / jc[1] / total, 100 / jc[2] / total}
	}
	if len(probs) >= 3 {
		in.probabilities = [3]float64{statisticsRound2(probs[0]), statisticsRound2(probs[1]), statisticsRound2(probs[2])}
	}

	_, ahCurrent, _ := statisticsPankouLinePair(pankouRow, "bet365_asia", "asia_data")
	in.handicapLine = ahCurrent

	against, homeRecentRows, guestRecentRows := statisticsHistory(historyRow)
	winPct, losePct, hasWinLose := simHistoryWinLose(match, against)
	in.historyWinPct = winPct
	in.historyLosePct = losePct
	in.historyAvailable = hasWinLose

	homeForm := statisticsRecentForm(homeRecentRows, match.Home)
	guestForm := statisticsRecentForm(guestRecentRows, match.Guest)
	in.homeRecentPoints, in.homeRecentMatches = homeForm.Points, homeForm.Matches
	in.guestRecentPoints, in.guestRecentMatches = guestForm.Points, guestForm.Matches
	return in
}

// simHistoryWinLose computes head-to-head 胜率/负率 (主队视角, 3年内) from the
// against rows, mirroring go_server historyPercentages(againstSummary).
func simHistoryWinLose(match statisticsMatch, rows []statisticsHistoryMatch) (float64, float64, bool) {
	win, lose, all := 0, 0, 0
	for _, row := range rows {
		homeScore, guestScore := row.HomeScore, row.GuestScore
		if row.Home == match.Home && row.Guest == match.Guest {
		} else if row.Home == match.Guest && row.Guest == match.Home {
			homeScore, guestScore = row.GuestScore, row.HomeScore
		} else {
			continue
		}
		all++
		switch {
		case homeScore > guestScore:
			win++
		case homeScore < guestScore:
			lose++
		}
	}
	if all == 0 {
		return 0, 0, false
	}
	return float64(win) / float64(all) * 100, float64(lose) / float64(all) * 100, true
}

// simWeightedGoals ports go_server weightedAveragePointer over history(0.3) and
// recent(0.7) goal averages, normalising by the present weights. 权重必须与
// go_server 的 combinedGoalAverage 保持一致，否则模拟盘会和 H5 对不上。
func simWeightedGoals(history float64, hasHistory bool, recent float64, hasRecent bool) *float64 {
	sum, weight := 0.0, 0.0
	if hasHistory {
		sum += history * 0.3
		weight += 0.3
	}
	if hasRecent {
		sum += recent * 0.7
		weight += 0.7
	}
	if weight <= 0 {
		return nil
	}
	value := sum / weight
	return &value
}
