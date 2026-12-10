package handlers

import "testing"

func TestSportterySingleFlags(t *testing.T) {
	for text, want := range map[string][2]bool{
		"胜平负单关": {true, false},
		"胜平负单关 中立场：乌拉圭-蒙得维的亚":   {true, false},
		"让球胜平负单关":               {false, true},
		"胜平负单关 让球胜平负单关":         {true, true},
		"保级附加赛次回合，首回合0-0 胜平负单关": {true, false},
		"法甲升降级附加赛首回合":           {false, false},
		"":                      {false, false},
	} {
		spf, rq := sportterySingleFlags(text)
		if spf != want[0] || rq != want[1] {
			t.Errorf("%q: got %v/%v want %v", text, spf, rq, want)
		}
	}
}
