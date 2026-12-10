package handlers

import (
	"encoding/json"
	"testing"
)

func TestVipcMatchKeepsRawListModel(t *testing.T) {
	body := `{"items":[{"date":"2026-11-30","matches":[{"type":"football","model":{"matchId":"498168391","home":"阿森纳","description":"胜平负单关","bdIssue":"26119270","newField":{"a":1}}},{"type":"x","model":null}]}]}`
	var list vipcMatchListResponse
	if err := json.Unmarshal([]byte(body), &list); err != nil {
		t.Fatal(err)
	}
	matches := list.Items[0].Matches
	if matches[0].Model.MatchID != "498168391" || matches[0].Model.Description != "胜平负单关" {
		t.Fatalf("parsed model lost fields: %+v", matches[0].Model)
	}
	var raw map[string]interface{}
	if err := json.Unmarshal(matches[0].Raw, &raw); err != nil {
		t.Fatal(err)
	}
	// 没有单独拆列的字段也要原样保留。
	if raw["bdIssue"] != "26119270" || raw["newField"] == nil {
		t.Fatalf("raw list entry is not preserved: %s", matches[0].Raw)
	}
	if matches[1].Raw != nil || matches[1].Model.MatchID != "" {
		t.Fatalf("null model should stay empty: %+v", matches[1])
	}
}
