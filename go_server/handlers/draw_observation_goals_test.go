package handlers

import (
	"encoding/json"
	"reflect"
	"testing"
)

// 球数指标必须和前台分析的结果逐项相同，并且不改动入选模型的输入。
func TestDrawObservationGoalIndicatorsCopyThePlatformDecision(t *testing.T) {
	match, history, odds, pankou := drawObservationDisplayFixture()
	response := buildAnalysisFromData(match, history, odds, pankou, sportteryTradeFromJSON(odds.SportteryTrade))
	attachAnalysisWeights(&response)
	platform := buildPlatformDecision(&response)
	got := buildDrawObservationFrontend(match, history, odds, pankou)
	if got.goals == nil {
		t.Fatal("goal indicators are missing")
	}
	want := &drawObservationGoalIndicators{
		Tendency: response.QiuPrediction, HistoryAverage: response.HistoryGoalAverage, RecentAverage: response.RecentGoalAverage, CombinedAverage: response.CombinedGoalAverage,
		TeamTotals: response.QiuShuAll, TeamAverages: response.LiangDuiQiuShu, Pressure: response.QiushuAI,
		Bands: platform.Goals, ZeroGoalAdvice: platform.ZeroGoalAdvice, BalanceSignal: platform.GoalBalanceSignal, BalanceRows: platform.GoalBalanceAlertRows,
		Bookmaker: platform.Bookmaker, Platform: platform.Platform, Evil: platform.EvilCult,
	}
	if !reflect.DeepEqual(got.goals, want) {
		t.Fatalf("goal indicators differ from the shared calculation: got=%+v want=%+v", got.goals, want)
	}
	if len(got.goals.TeamTotals) != 6 || len(got.goals.TeamAverages) != 6 || len(got.goals.Pressure) != 2 || len(got.goals.Evil.Scores.Steps) == 0 {
		t.Fatalf("goal indicator shapes changed: %+v", got.goals)
	}
	raw, err := json.Marshal(drawObservationItem{GoalIndicators: got.goals})
	if err != nil {
		t.Fatal(err)
	}
	var row map[string]json.RawMessage
	var decoded map[string]json.RawMessage
	if json.Unmarshal(raw, &row) != nil || json.Unmarshal(row["goalIndicators"], &decoded) != nil {
		t.Fatal("row did not serialize")
	}
	for _, key := range []string{"tendency", "historyAverage", "recentAverage", "combinedAverage", "teamTotals", "teamAverages", "pressure", "bands", "balanceSignal", "balanceRows", "bookmaker", "platform", "evil"} {
		if _, present := decoded[key]; !present {
			t.Fatalf("goalIndicators.%s is missing from the row", key)
		}
	}
	with := drawObservationModelFrontend(match, history, odds, pankou)
	if with.modelInput == nil || with.goals == nil {
		t.Fatal("model input or goal indicators were dropped")
	}
}
