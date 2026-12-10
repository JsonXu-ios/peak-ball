// Package handlers: statistics_fake.go 是「假球分布」——按用户的定义统计假球，再按
// 日期 / 联赛 / 赔率档 / 球队摊开，看它的波动。
//
// 口径：
//   - 低赔方 = 平均欧赔三项里赔率最低的一项（主胜或客胜；平局最低时也照此处理）。
//   - 假球 = 低赔方没有打出。平局算假球，另一边赢了也算假球。
//   - 赔率预期 = 平均欧赔去水后，低赔方不打出的概率。
//   - 一组比赛的 z = (假球数 − 预期假球数) / √Σq(1−q)，|z| ≥ 2 才算超出随机波动。
//
// 本页只读 moneys / odds_moneys，不落库；赔率取库里现存的最新平均欧赔，缺平均欧赔的
// 比赛分不出低赔方，不计入。
package handlers

import (
	"math"
	"net/http"
	"sort"
	"strconv"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
)

const (
	fakeCacheTTL      = 10 * time.Minute
	fakeLeagueMin     = 40 // 联赛至少这么多场才单列
	fakeTeamMin       = 8  // 球队至少这么多场才进榜
	fakeMemoryWindow  = 10 // 「记忆」检验：用前多少场预测下一场
	fakeClusterZ      = 2.0
	fakeFinishedState = -1
)

// fakeMatch 是一场完赛比赛的假度。
type fakeMatch struct {
	MatchID    string     `json:"match_id"`
	Date       string     `json:"date"`
	MatchTime  string     `json:"match_time"`
	League     string     `json:"league"`
	Home       string     `json:"home"`
	Guest      string     `json:"guest"`
	HomeID     int64      `json:"home_id"`
	GuestID    int64      `json:"guest_id"`
	HomeScore  int        `json:"home_score"`
	GuestScore int        `json:"guest_score"`
	Odds       [3]float64 `json:"odds"`
	Prob       [3]float64 `json:"prob"`
	Result     int        `json:"result"`   // 0 主胜 1 平 2 客胜
	Favorite   int        `json:"favorite"` // 赔率最低的一项
	Fake       float64    `json:"fake"`
	Expected   float64    `json:"expected"`
	Variance   float64    `json:"-"`
	Jingcai    bool       `json:"jingcai"`
}

// fakeGroup 是一组比赛的汇总。
type fakeGroup struct {
	Key      string  `json:"key"`
	Count    int     `json:"count"`
	Fake     float64 `json:"fake"`     // 平均假度
	Expected float64 `json:"expected"` // 平均预期假度
	Excess   float64 `json:"excess"`   // 平均超额
	Z        float64 `json:"z"`
	Upsets   int     `json:"upsets"` // 假球场次（低赔方没打出）
	Draws    int     `json:"draws"`  // 其中平局
	// ExpectedUpsets 是按赔率算本该有的假球场次。
	ExpectedUpsets float64 `json:"expected_upsets"`
}

// fakeDayBand 是某一天、某个低赔档的场次，前端按所选赔率档合并出每天的假球率。
type fakeDayBand struct {
	Date     string  `json:"date"`
	Band     string  `json:"band"`
	Count    int     `json:"count"`
	Upsets   int     `json:"upsets"`
	Draws    int     `json:"draws"`
	Expected float64 `json:"expected"` // 预期假球场次
	Variance float64 `json:"variance"`
}

type fakeTeam struct {
	ID     int64     `json:"id"`
	Name   string    `json:"name"`
	League string    `json:"league"`
	All    fakeGroup `json:"all"`
	Last10 fakeGroup `json:"last10"`
	Last20 fakeGroup `json:"last20"`
	// Recent 是最近 20 场的超额序列（按时间升序），画小图用。
	Recent []float64 `json:"recent"`
}

type fakeMemoryRow struct {
	Label  string  `json:"label"`
	Count  int     `json:"count"`
	Before float64 `json:"before"` // 前 N 场平均超额
	Next   float64 `json:"next"`   // 下一场平均超额
	Z      float64 `json:"z"`
}

type fakeReport struct {
	GeneratedAt string          `json:"generated_at"`
	StartDate   string          `json:"start_date"`
	EndDate     string          `json:"end_date"`
	Finished    int             `json:"finished"` // 完赛场次
	Total       fakeGroup       `json:"total"`    // 有赔率、可计算的场次
	Jingcai     fakeGroup       `json:"jingcai"`
	Days        []fakeGroup     `json:"days"`
	DaysBeyond  int             `json:"days_beyond"` // |z| ≥ 2 的天数
	DayBands    []fakeDayBand   `json:"day_bands"`
	BandOrder   []string        `json:"band_order"`
	Leagues     []fakeGroup     `json:"leagues"`
	Bands       []fakeGroup     `json:"bands"`
	Teams       []fakeTeam      `json:"teams"` // 按近 10 场 z 从高到低
	Memory      []fakeMemoryRow `json:"memory"`
	MemoryNote  string          `json:"memory_note"`
}

// fakeProbabilities 把欧赔去水成概率；赔率不全时 ok=false。
func fakeProbabilities(odds []float64) (p [3]float64, ok bool) {
	if len(odds) < 3 {
		return p, false
	}
	sum := 0.0
	for i := 0; i < 3; i++ {
		if odds[i] <= 1 {
			return p, false
		}
		p[i] = 1 / odds[i]
		sum += p[i]
	}
	for i := range p {
		p[i] /= sum
	}
	return p, true
}

// fakeScore 返回这场是不是假球（低赔方没打出记 1）、赔率预期的假球概率和方差。
func fakeScore(p [3]float64, result int) (fake, expected, variance float64) {
	favorite := fakeFavorite(p)
	expected = 1 - p[favorite]
	if result != favorite {
		fake = 1
	}
	return fake, expected, expected * (1 - expected)
}

func fakeResult(home, guest int) int {
	switch {
	case home > guest:
		return 0
	case home == guest:
		return 1
	}
	return 2
}

func fakeFavorite(p [3]float64) int {
	best := 0
	for i := 1; i < 3; i++ {
		if p[i] > p[best] {
			best = i
		}
	}
	return best
}

func fakeSummarize(key string, matches []*fakeMatch) fakeGroup {
	g := fakeGroup{Key: key, Count: len(matches)}
	if len(matches) == 0 {
		return g
	}
	variance := 0.0
	for _, m := range matches {
		g.Fake += m.Fake
		g.Expected += m.Expected
		variance += m.Variance
		if m.Result != m.Favorite {
			g.Upsets++
			if m.Result == 1 {
				g.Draws++
			}
		}
		g.ExpectedUpsets += 1 - m.Prob[m.Favorite]
	}
	excess := g.Fake - g.Expected
	if variance > 0 {
		g.Z = fakeRound(excess/math.Sqrt(variance), 2)
	}
	n := float64(len(matches))
	g.Fake = fakeRound(g.Fake/n, 4)
	g.Expected = fakeRound(g.Expected/n, 4)
	g.Excess = fakeRound(excess/n, 4)
	g.ExpectedUpsets = fakeRound(g.ExpectedUpsets, 1)
	return g
}

func fakeRound(v float64, digits int) float64 {
	scale := math.Pow(10, float64(digits))
	return math.Round(v*scale) / scale
}

func fakeBand(odds float64) string {
	switch {
	case odds < 1.3:
		return "1.30 以下"
	case odds < 1.5:
		return "1.30–1.50"
	case odds < 1.8:
		return "1.50–1.80"
	case odds < 2.1:
		return "1.80–2.10"
	case odds < 2.5:
		return "2.10–2.50"
	}
	return "2.50 以上"
}

var fakeBandOrder = []string{"1.30 以下", "1.30–1.50", "1.50–1.80", "1.80–2.10", "2.10–2.50", "2.50 以上"}

// fakeDayBands 按日期 × 低赔档汇总，日期升序、同一天按赔率档从低到高。
func fakeDayBands(matches []*fakeMatch) []fakeDayBand {
	index := map[string]*fakeDayBand{}
	for _, m := range matches {
		band := fakeBand(m.Odds[m.Favorite])
		key := m.Date + "|" + band
		row := index[key]
		if row == nil {
			row = &fakeDayBand{Date: m.Date, Band: band}
			index[key] = row
		}
		row.Count++
		if m.Result != m.Favorite {
			row.Upsets++
			if m.Result == 1 {
				row.Draws++
			}
		}
		q := 1 - m.Prob[m.Favorite]
		row.Expected += q
		row.Variance += q * (1 - q)
	}
	order := map[string]int{}
	for i, band := range fakeBandOrder {
		order[band] = i
	}
	rows := make([]fakeDayBand, 0, len(index))
	for _, row := range index {
		row.Expected, row.Variance = fakeRound(row.Expected, 3), fakeRound(row.Variance, 3)
		rows = append(rows, *row)
	}
	sort.Slice(rows, func(i, j int) bool {
		if rows[i].Date != rows[j].Date {
			return rows[i].Date < rows[j].Date
		}
		return order[rows[i].Band] < order[rows[j].Band]
	})
	return rows
}

func fakeTail(matches []*fakeMatch, n int) []*fakeMatch {
	if len(matches) <= n {
		return matches
	}
	return matches[len(matches)-n:]
}

// fakeTeams 把比赛按球队归组（主客都算），每队按时间升序。
func fakeTeams(matches []*fakeMatch) (map[int64][]*fakeMatch, map[int64]string, map[int64]string) {
	byTeam := map[int64][]*fakeMatch{}
	names, leagues := map[int64]string{}, map[int64]string{}
	for _, m := range matches {
		for _, side := range []struct {
			id   int64
			name string
		}{{m.HomeID, m.Home}, {m.GuestID, m.Guest}} {
			if side.id == 0 {
				continue
			}
			byTeam[side.id] = append(byTeam[side.id], m)
			names[side.id] = side.name
			leagues[side.id] = m.League
		}
	}
	return byTeam, names, leagues
}

// fakeMemory 检验球队有没有「记忆」：把每个队每场比赛之前 window 场的平均超额分成
// 低 / 中 / 高三档，看下一场的超额。赔率准且各场独立时，三档的下一场超额都应接近 0。
func fakeMemory(byTeam map[int64][]*fakeMatch, window int) []fakeMemoryRow {
	type sample struct {
		before float64
		next   *fakeMatch
	}
	var samples []sample
	for _, list := range byTeam {
		for i := window; i < len(list); i++ {
			sum := 0.0
			for _, m := range list[i-window : i] {
				sum += m.Fake - m.Expected
			}
			samples = append(samples, sample{sum / float64(window), list[i]})
		}
	}
	if len(samples) < 30 {
		return nil
	}
	sort.SliceStable(samples, func(i, j int) bool { return samples[i].before < samples[j].before })
	labels := []string{"之前假球少（低三分之一）", "之前居中", "之前假球多（高三分之一）"}
	rows := make([]fakeMemoryRow, 0, 3)
	for part := 0; part < 3; part++ {
		chunk := samples[len(samples)*part/3 : len(samples)*(part+1)/3]
		before, excess, variance := 0.0, 0.0, 0.0
		for _, s := range chunk {
			before += s.before
			excess += s.next.Fake - s.next.Expected
			variance += s.next.Variance
		}
		n := float64(len(chunk))
		row := fakeMemoryRow{Label: labels[part], Count: len(chunk), Before: fakeRound(before/n, 4), Next: fakeRound(excess/n, 4)}
		if variance > 0 {
			row.Z = fakeRound(excess/math.Sqrt(variance), 2)
		}
		rows = append(rows, row)
	}
	return rows
}

func buildFakeReport(finished int, matches []*fakeMatch) fakeReport {
	sort.SliceStable(matches, func(i, j int) bool {
		if matches[i].MatchTime != matches[j].MatchTime {
			return matches[i].MatchTime < matches[j].MatchTime
		}
		return matches[i].MatchID < matches[j].MatchID
	})
	report := fakeReport{
		GeneratedAt: time.Now().Format("2006-01-02 15:04:05"),
		Finished:    finished,
		Total:       fakeSummarize("全部", matches),
		Days:        []fakeGroup{}, Leagues: []fakeGroup{}, Bands: []fakeGroup{},
		Teams: []fakeTeam{}, Memory: []fakeMemoryRow{},
	}
	if len(matches) == 0 {
		return report
	}
	report.StartDate, report.EndDate = matches[0].Date, matches[len(matches)-1].Date

	byDay, byLeague, byBand := map[string][]*fakeMatch{}, map[string][]*fakeMatch{}, map[string][]*fakeMatch{}
	var jingcai []*fakeMatch
	for _, m := range matches {
		byDay[m.Date] = append(byDay[m.Date], m)
		byLeague[m.League] = append(byLeague[m.League], m)
		band := fakeBand(m.Odds[m.Favorite])
		byBand[band] = append(byBand[band], m)
		if m.Jingcai {
			jingcai = append(jingcai, m)
		}
	}
	report.Jingcai = fakeSummarize("竞彩", jingcai)
	report.BandOrder = fakeBandOrder
	report.DayBands = fakeDayBands(matches)

	for day, list := range byDay {
		g := fakeSummarize(day, list)
		if math.Abs(g.Z) >= fakeClusterZ {
			report.DaysBeyond++
		}
		report.Days = append(report.Days, g)
	}
	sort.Slice(report.Days, func(i, j int) bool { return report.Days[i].Key < report.Days[j].Key })

	for league, list := range byLeague {
		if league != "" && len(list) >= fakeLeagueMin {
			report.Leagues = append(report.Leagues, fakeSummarize(league, list))
		}
	}
	sort.Slice(report.Leagues, func(i, j int) bool { return report.Leagues[i].Z > report.Leagues[j].Z })

	for _, band := range fakeBandOrder {
		if list := byBand[band]; len(list) > 0 {
			report.Bands = append(report.Bands, fakeSummarize(band, list))
		}
	}

	byTeam, names, leagues := fakeTeams(matches)
	teams := make([]fakeTeam, 0, len(byTeam))
	for id, list := range byTeam {
		if len(list) < fakeTeamMin {
			continue
		}
		team := fakeTeam{
			ID: id, Name: names[id], League: leagues[id],
			All:    fakeSummarize("全部", list),
			Last10: fakeSummarize("近10场", fakeTail(list, 10)),
			Last20: fakeSummarize("近20场", fakeTail(list, 20)),
		}
		for _, m := range fakeTail(list, 20) {
			team.Recent = append(team.Recent, fakeRound(m.Fake-m.Expected, 3))
		}
		teams = append(teams, team)
	}
	sort.Slice(teams, func(i, j int) bool {
		if teams[i].Last10.Z != teams[j].Last10.Z {
			return teams[i].Last10.Z > teams[j].Last10.Z
		}
		return teams[i].ID < teams[j].ID
	})
	report.Teams = teams

	if rows := fakeMemory(byTeam, fakeMemoryWindow); rows != nil {
		report.Memory = rows
	}
	report.MemoryNote = "每个队每场比赛之前 " + strconv.Itoa(fakeMemoryWindow) + " 场的假球数（减去赔率预期）分三档，看下一场。三档的下一场超额都接近 0（|z| < 2）就说明球队没有记忆。"
	return report
}

// ---------- 取数与缓存 ----------

type fakeMoneyRow struct {
	MatchID     string
	Date        time.Time
	MatchTime   *time.Time
	League      string
	Home        string
	Guest       string
	HomeTeamID  int64
	GuestTeamID int64
	HomeScore   int
	GuestScore  int
	JingcaiID   string
}

var fakeCache struct {
	sync.Mutex
	at      time.Time
	matches []*fakeMatch
	report  fakeReport
}

func loadFakeMatches() (int, []*fakeMatch, error) {
	var rows []fakeMoneyRow
	if err := statisticsDB().Table("moneys").
		Select("match_id, date, match_time, league, home, guest, home_team_id, guest_team_id, home_score, guest_score, jingcai_id").
		Where("status = ?", fakeFinishedState).Find(&rows).Error; err != nil {
		return 0, nil, err
	}
	ids := make([]string, 0, len(rows))
	for _, row := range rows {
		ids = append(ids, row.MatchID)
	}
	odds := loadStatisticsRows("odds_moneys", "match_id, avg_odds, data", ids)
	matches := make([]*fakeMatch, 0, len(rows))
	for _, row := range rows {
		oddsRow, ok := odds[row.MatchID]
		if !ok {
			continue
		}
		average := pickAvgOdds(oddsRow)
		p, ok := fakeProbabilities(average)
		if !ok {
			continue
		}
		m := &fakeMatch{
			MatchID: row.MatchID, Date: row.Date.Format("2006-01-02"), League: row.League,
			Home: row.Home, Guest: row.Guest, HomeID: row.HomeTeamID, GuestID: row.GuestTeamID,
			HomeScore: row.HomeScore, GuestScore: row.GuestScore,
			Odds: [3]float64{average[0], average[1], average[2]}, Prob: p,
			Result: fakeResult(row.HomeScore, row.GuestScore), Favorite: fakeFavorite(p),
			Jingcai: row.JingcaiID != "",
		}
		if row.MatchTime != nil {
			m.MatchTime = row.MatchTime.Format("2006-01-02 15:04")
		} else {
			m.MatchTime = m.Date
		}
		m.Fake, m.Expected, m.Variance = fakeScore(p, m.Result)
		for i := range m.Prob {
			m.Prob[i] = fakeRound(m.Prob[i], 4)
		}
		m.Fake, m.Expected = fakeRound(m.Fake, 4), fakeRound(m.Expected, 4)
		matches = append(matches, m)
	}
	return len(rows), matches, nil
}

func fakeData(refresh bool) (fakeReport, []*fakeMatch, error) {
	fakeCache.Lock()
	defer fakeCache.Unlock()
	if !refresh && fakeCache.matches != nil && time.Since(fakeCache.at) < fakeCacheTTL {
		return fakeCache.report, fakeCache.matches, nil
	}
	finished, matches, err := loadFakeMatches()
	if err != nil {
		return fakeReport{}, nil, err
	}
	fakeCache.report = buildFakeReport(finished, matches)
	fakeCache.matches, fakeCache.at = matches, time.Now()
	return fakeCache.report, fakeCache.matches, nil
}

// GetFakeStatistics 返回假度分布总览：按日期、联赛、赔率档、球队。
func GetFakeStatistics(c *gin.Context) {
	report, _, err := fakeData(c.Query("refresh") == "1")
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": err.Error()})
		return
	}
	c.JSON(http.StatusOK, report)
}

// GetFakeTeamStatistics 返回一个队的逐场假度；带 opponent 时只留两队交锋。
func GetFakeTeamStatistics(c *gin.Context) {
	team, err := strconv.ParseInt(c.Query("team"), 10, 64)
	if err != nil || team == 0 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "缺少球队 id"})
		return
	}
	opponent, _ := strconv.ParseInt(c.Query("opponent"), 10, 64)
	_, matches, err := fakeData(false)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": err.Error()})
		return
	}
	list := []*fakeMatch{}
	for _, m := range matches {
		if m.HomeID != team && m.GuestID != team {
			continue
		}
		if opponent != 0 && m.HomeID != opponent && m.GuestID != opponent {
			continue
		}
		list = append(list, m)
	}
	c.JSON(http.StatusOK, gin.H{
		"team":    team,
		"summary": fakeSummarize("全部", list),
		"last10":  fakeSummarize("近10场", fakeTail(list, 10)),
		"last20":  fakeSummarize("近20场", fakeTail(list, 20)),
		"matches": list,
	})
}

// GetFakeDayStatistics 返回某一天的逐场假度。
func GetFakeDayStatistics(c *gin.Context) {
	day := c.Query("date")
	_, matches, err := fakeData(false)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": err.Error()})
		return
	}
	list := []*fakeMatch{}
	for _, m := range matches {
		if m.Date == day {
			list = append(list, m)
		}
	}
	sort.SliceStable(list, func(i, j int) bool { return list[i].Fake > list[j].Fake })
	c.JSON(http.StatusOK, gin.H{"date": day, "summary": fakeSummarize(day, list), "matches": list})
}
