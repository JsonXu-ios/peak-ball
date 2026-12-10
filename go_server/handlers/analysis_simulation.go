package handlers

import (
	"encoding/json"
	"fmt"
	"math"
	"regexp"
	"strconv"

	"go_server/models"
)

// 加权散户心理（2026-11-30 按「普通彩民为什么买这一边」调整，保留原结构：
// 百分点偏移 → 截断 → p^γ 跟风放大），回退见 git 历史。
const (
	// 跟风放大系数（原值）：热门越明显，跟风越不成比例。
	retailHerdingGamma = 1.8
	// 不跟风的人占比：按赔率理性下注、博冷、对冲的资金。最终分布 =
	// (1-r)×跟风分布 + r×赔率起点。让大热门饱和、冷门保留下限。
	retailRationalShare = 0.2
	// 各项不设上限，改为数据检查：初赔→即时赔的隐含概率变化超过此值视为数据异常，
	// 赔率变动一项不计；排名只在两队同属一个联赛积分榜时计入（见 retailComparableRanks）。
	retailOddsMoveAnomaly = 20.0
)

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
	probabilities        [3]float64  // 起点：竞彩即时赔率换算（非竞彩用平均欧赔），百分比
	openingProbabilities *[3]float64 // 同口径初赔换算，用于「赔率变动」
	handicapLine         float64     // 亚盘即时盘（主让为正）
	historyWinPct        float64
	historyLosePct       float64
	historyAvailable     bool
	homeRecentPoints     float64 // 主队近 5 场积分（胜3平1负0）
	homeRecentMatches    float64
	guestRecentPoints    float64
	guestRecentMatches   float64
	homeRank, guestRank  int // 联赛排名，0 = 未知
}

func simulatedRetailDistribution(in retailWeightInputs) [3]float64 {
	home, draw, away := in.probabilities[0], in.probabilities[1], in.probabilities[2]
	if home <= 0 || draw <= 0 || away <= 0 {
		return in.probabilities
	}
	return simulatedRetailSteps(in).result
}

// retailSteps 记录每一步，便于逐场解释。
type retailSteps struct {
	// 赔率变动、排名、近况、交锋、亚盘深度（百分点，正 = 推向主队）
	factors   [5]float64
	side      float64
	drawShift float64
	shifted   [3]float64 // 偏移并截断后
	herded    [3]float64 // 跟风放大后
	result    [3]float64 // 混入不跟风资金后
}

func simulatedRetailSteps(in retailWeightInputs) retailSteps {
	base := in.probabilities
	var st retailSteps
	// 1. 赔率变动：普通人看到某方降赔 = 有钱进去，跟着买（看的是竞彩初赔 → 即时赔）。
	if o := in.openingProbabilities; o != nil && o[0] > 0 && o[2] > 0 {
		homeMove, awayMove := base[0]-o[0], base[2]-o[2]
		if math.Abs(homeMove) <= retailOddsMoveAnomaly && math.Abs(awayMove) <= retailOddsMoveAnomaly {
			st.factors[0] = (homeMove - awayMove) * 0.5
		}
	}
	// 2. 排名 / 名气：积分榜靠前的一方更让人放心（调用方只在同一联赛积分榜时传入排名）。
	if in.homeRank > 0 && in.guestRank > 0 {
		st.factors[1] = float64(in.guestRank-in.homeRank) * 0.3
	}
	// 3. 近况：普通人记得的是「近 5 场几胜几平」，用场均积分差（天然在 ±3 内）。
	if in.homeRecentMatches >= 3 && in.guestRecentMatches >= 3 {
		st.factors[2] = (in.homeRecentPoints/in.homeRecentMatches - in.guestRecentPoints/in.guestRecentMatches) * 2
	}
	// 4. 交锋：「历史上 A 克 B」，权重小一些（天然在 ±4 内）。
	if in.historyAvailable {
		st.factors[3] = (in.historyWinPct - in.historyLosePct) * 0.04
	}
	// 5. 亚盘深度：普通人很少看亚盘，只保留小权重。
	st.factors[4] = in.handicapLine * 1.5
	for _, f := range st.factors {
		st.side += f
	}

	// 平局：普通人默认不爱买平；两队「看起来差不多」（赔率接近、排名接近）时买平的人变多。
	st.drawShift = clamp(3-math.Abs(base[0]-base[2])*0.2, -4, 3)
	if in.homeRank > 0 && in.guestRank > 0 && math.Abs(float64(in.homeRank-in.guestRank)) <= 3 {
		st.drawShift++
	}

	home, draw, away := base[0]+st.side, base[1]+st.drawShift, base[2]-st.side
	// 平局的加减由主客按占比分摊，保持三项总量平衡。
	if sideTotal := home + away; sideTotal > 0 {
		home -= st.drawShift * home / sideTotal
		away -= st.drawShift * away / sideTotal
	}
	// 不再截断到 5–85%，只防止偏移过大时出现负数。
	st.shifted = [3]float64{math.Max(home, 0.5), math.Max(draw, 0.5), math.Max(away, 0.5)}

	// 跟风放大
	total := 0.0
	for i, v := range st.shifted {
		st.herded[i] = math.Pow(v, retailHerdingGamma)
		total += st.herded[i]
	}
	baseTotal := base[0] + base[1] + base[2]
	for i := range st.herded {
		st.herded[i] = st.herded[i] / total * 100
		st.result[i] = round2((1-retailRationalShare)*st.herded[i] + retailRationalShare*base[i]/baseTotal*100)
	}
	return st
}

// retailBase 普通人看到的赔率：竞彩即时（及初赔）优先，非竞彩用平均欧赔。
func retailBase(trade sportteryTradeData, averageProbabilities []float64, averageFirst []float64) ([3]float64, *[3]float64) {
	toProbabilities := func(odds []float64) *[3]float64 {
		values := probabilitiesFromOdds(odds)
		if values == nil {
			return nil
		}
		return &[3]float64{values[0], values[1], values[2]}
	}
	parse := func(raw []*string) []float64 {
		if len(raw) < 3 {
			return nil
		}
		values := make([]float64, 3)
		for i := 0; i < 3; i++ {
			if raw[i] == nil {
				return nil
			}
			values[i] = parseFloat(*raw[i])
			if values[i] <= 1 {
				return nil
			}
		}
		return values
	}
	if opening, latest, present := sportteryRecordedPrices(trade.OddsRecord); present {
		if current := toProbabilities(parse(latest)); current != nil {
			return *current, toProbabilities(parse(opening))
		}
	}
	var base [3]float64
	if len(averageProbabilities) >= 3 {
		base = [3]float64{averageProbabilities[0], averageProbabilities[1], averageProbabilities[2]}
	}
	return base, toProbabilities(averageFirst)
}

// retailComparableRanks 只有两队都有本联赛积分榜（leagueSummary 的 home.all / guest.all）时，
// 排名才可比；杯赛、友谊赛、国家队（世界排名）等返回 false。
func retailComparableRanks(history models.HistoryMoney) bool {
	var summary map[string]json.RawMessage
	if json.Unmarshal(history.LeagueSummary, &summary) != nil {
		return false
	}
	hasTable := func(side string) bool {
		var team struct {
			All *struct {
				Rank interface{} `json:"rank"`
			} `json:"all"`
		}
		if json.Unmarshal(summary[side], &team) != nil || team.All == nil || team.All.Rank == nil {
			return false
		}
		return fmt.Sprint(team.All.Rank) != ""
	}
	return hasTable("home") && hasTable("guest")
}

// leagueRank 从「12」「联赛第12」之类的排名文本取数字；取不到返回 0。
func leagueRank(rank string) int {
	number := regexp.MustCompile(`\d+`).FindString(rank)
	value, err := strconv.Atoi(number)
	if err != nil || value <= 0 {
		return 0
	}
	return value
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
