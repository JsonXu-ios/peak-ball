package handlers

import "testing"

func TestStatisticsAsianHeatCrystalPalace(t *testing.T) {
	p := statisticsProbabilities(map[string]interface{}{"avg_odds": `{"odds":["2.04","3.77","3.21"]}`})
	row := map[string]interface{}{"asia_data": `{"asia":[{"companyId":3,"odds":["1","1"]},{"companyId":8,"firstPankou":"平手/半球","pankou":"半球/一球","odds":["1.25","0.63"]}]}`}
	quote, ok := statisticsAsianHeat(p, row)
	if !ok || quote.home != 48.61 || quote.line != 0.75 || quote.homePrice != 2.25 || quote.awayPrice != 1.63 {
		t.Fatalf("unexpected Crystal Palace quote: %+v, valid=%v", quote, ok)
	}
	row["bet365_asia"] = `{"firstPankou":"0.25","pankou":"0.75","odds":["1.25",null]}`
	if _, ok := statisticsAsianHeat(p, row); ok {
		t.Fatal("partial preferred quote must not mix prices from another row")
	}
}
