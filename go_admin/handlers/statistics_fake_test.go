package handlers

import (
	"encoding/json"
	"math"
	"os"
	"testing"

	"go_admin/database"
)

func TestFakeScore(t *testing.T) {
	p, ok := fakeProbabilities([]float64{1.5, 4.0, 6.0})
	if !ok || math.Abs(p[0]+p[1]+p[2]-1) > 1e-9 {
		t.Fatalf("probabilities should sum to 1: %v %v", p, ok)
	}
	if _, ok := fakeProbabilities([]float64{1.5, 0, 6.0}); ok {
		t.Fatal("missing odds must not produce probabilities")
	}
	// 低赔方打出不算假；平局和另一边赢都算假。预期 = 低赔方不打出的概率。
	win, expected, variance := fakeScore(p, 0)
	draw, _, _ := fakeScore(p, 1)
	upset, _, _ := fakeScore(p, 2)
	if win != 0 || draw != 1 || upset != 1 {
		t.Fatalf("want 0/1/1, got %v %v %v", win, draw, upset)
	}
	if math.Abs(expected-(1-p[0])) > 1e-9 || math.Abs(variance-expected*(1-expected)) > 1e-9 {
		t.Fatalf("expected/variance: %v %v", expected, variance)
	}
	if fakeResult(2, 1) != 0 || fakeResult(1, 1) != 1 || fakeResult(0, 3) != 2 {
		t.Fatal("result mapping")
	}
	if fakeFavorite(p) != 0 {
		t.Fatal("favorite should be the lowest odds")
	}
}

func fakeTestMatch(id, day string, home, guest int64, result int) *fakeMatch {
	p, _ := fakeProbabilities([]float64{1.5, 4.0, 6.0})
	m := &fakeMatch{MatchID: id, Date: day, MatchTime: day, League: "L", HomeID: home, GuestID: guest,
		Odds: [3]float64{1.5, 4.0, 6.0}, Prob: p, Result: result, Favorite: 0}
	m.Fake, m.Expected, m.Variance = fakeScore(p, result)
	return m
}

func TestFakeSummarizeAndReport(t *testing.T) {
	all := []*fakeMatch{}
	// 第一天全是热门赢，第二天全是冷门：两天的 z 一负一正。
	for i := 0; i < 12; i++ {
		id := string(rune('a' + i))
		all = append(all, fakeTestMatch("1"+id, "2026-01-01", 1, int64(10+i), 0))
		all = append(all, fakeTestMatch("2"+id, "2026-01-02", 1, int64(10+i), 2))
	}
	report := buildFakeReport(30, all)
	if report.Total.Count != 24 || report.Finished != 30 {
		t.Fatalf("counts: %+v", report.Total)
	}
	if len(report.Days) != 2 || report.Days[0].Z >= -2 || report.Days[1].Z <= 2 || report.DaysBeyond != 2 {
		t.Fatalf("days: %+v", report.Days)
	}
	if report.Days[0].Upsets != 0 || report.Days[1].Upsets != 12 {
		t.Fatalf("upsets: %+v", report.Days)
	}
	// 球队 1 打了 24 场，其它队各 2 场（不足进榜门槛）。
	if len(report.Teams) != 1 || report.Teams[0].ID != 1 {
		t.Fatalf("teams: %+v", report.Teams)
	}
	team := report.Teams[0]
	if team.Last10.Count != 10 || team.Last20.Count != 20 || len(team.Recent) != 20 || team.Last10.Z <= 2 {
		t.Fatalf("team windows: %+v", team)
	}
	if len(report.DayBands) != 2 || report.DayBands[0].Upsets != 0 || report.DayBands[1].Upsets != 12 || report.DayBands[1].Draws != 0 {
		t.Fatalf("day bands: %+v", report.DayBands)
	}
	if g := fakeSummarize("d", []*fakeMatch{fakeTestMatch("x", "2026-01-03", 1, 2, 1)}); g.Upsets != 1 || g.Draws != 1 {
		t.Fatalf("a draw is a fake match: %+v", g)
	}
	if len(report.Bands) != 1 || report.Bands[0].Key != "1.50–1.80" {
		t.Fatalf("bands: %+v", report.Bands)
	}
}

// FAKE_DUMP=<输出 json> go test ./handlers/ -run TestFakeDump -count=1
// 连本机数据库算一遍真实数据，只读。
func TestFakeDump(t *testing.T) {
	path := os.Getenv("FAKE_DUMP")
	if path == "" {
		t.Skip("set FAKE_DUMP to run")
	}
	if err := database.Init(); err != nil {
		t.Fatalf("db init: %v", err)
	}
	report, _, err := fakeData(true)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := json.Marshal(report)
	if err := os.WriteFile(path, body, 0o644); err != nil {
		t.Fatal(err)
	}
}
