package handlers

import "testing"

func TestCrawlerResultOnlyKeepsOnlyResultColumns(t *testing.T) {
	record := map[string]interface{}{
		"match_id": "1", "scores": "2:1", "home_score": 2, "guest_score": 1,
		"status": -1, "match_state": -1, "time": "", "display_state": "完场",
		"home_rank": "3", "guest_rank": "9", "description": "胜平负单关",
		"raw_list": "{}", "jingcai_id": "周三001", "home": "甲", "league": "乙",
		"match_time": "2026-12-02T20:15:00Z", "date": "2026-12-03", "home_logo": "/x",
	}
	kept := crawlerResultOnly(record)
	if len(kept) != 8 || kept["match_id"] != "1" || kept["scores"] != "2:1" || kept["display_state"] != "完场" {
		t.Fatalf("result columns lost: %+v", kept)
	}
	for _, column := range []string{"home_rank", "guest_rank", "description", "raw_list", "jingcai_id", "home", "league", "match_time", "date", "home_logo"} {
		if _, ok := kept[column]; ok {
			t.Fatalf("%s must not be rewritten once the match has started", column)
		}
	}
}

func TestCrawlerFetchPolicy(t *testing.T) {
	cases := []struct{ force, started, frozen, overwrite bool }{
		{false, false, false, false}, // 未开始：缺了就拉，已有的跳过
		{true, false, false, true},   // 未开始 + 强制：重拉覆盖
		{false, true, true, false},   // 已开赛/完赛：不拉，缺了也不补
		{true, true, false, false},   // 已开赛/完赛 + 强制：只补缺失，不覆盖
	}
	for _, c := range cases {
		frozen, overwrite := crawlerFetchPolicy(c.force, c.started)
		if frozen != c.frozen || overwrite != c.overwrite {
			t.Fatalf("force=%v started=%v: got frozen=%v overwrite=%v", c.force, c.started, frozen, overwrite)
		}
	}
}
