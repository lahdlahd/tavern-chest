package chest

import (
	"testing"

	"gno.land/p/nt/uassert/v0"
)

func TestParseRubric(t *testing.T) {
	r, err := ParseRubric("Clarity, Setup steps that work, Explains the Gno design", "40,30,30")
	uassert.NoError(t, err)
	uassert.Equal(t, 3, len(r))
	uassert.Equal(t, "Setup steps that work", r[1].Name)
	uassert.Equal(t, 30, r[2].Weight)

	bad := []struct{ names, weights string }{
		{"", ""},
		{"A,B", "50"},
		{"A,B", "50,40"},
		{"A,B", "60,40,0"},
		{"A,B", "100,0"},
		{"A,A", "50,50"},
		{"A,B", "x,50"},
		{"A,B,C,D,E,F,G", "10,10,10,10,20,20,20"},
		{"A,B", "-10,110"},
	}
	for _, b := range bad {
		_, err := ParseRubric(b.names, b.weights)
		uassert.Error(t, err, b.names+" / "+b.weights)
	}
}

func TestRawScore(t *testing.T) {
	r, _ := ParseRubric("Clarity,Setup,Design", "40,30,30")
	scores, err := r.ParseScores("8,7,9")
	uassert.NoError(t, err)
	// (40*8 + 30*7 + 30*9) / 10 = 80.00
	uassert.Equal(t, int64(8000), r.Raw(scores))
	uassert.Equal(t, int64(10000), r.Raw([]int{10, 10, 10}))
	uassert.Equal(t, int64(0), r.Raw([]int{0, 0, 0}))

	for _, csv := range []string{"8,7", "8,7,9,1", "11,7,9", "-1,7,9", "a,7,9", ""} {
		_, err := r.ParseScores(csv)
		uassert.Error(t, err, csv)
	}
}

// TestNormalizeHandWorked checks Normalize and Rank against a worked example.
//
//	Judge A (harsh):   E1 60.00, E2 40.00            mean 50.00
//	Judge B (lenient): E1 90.00, E2 80.00, E3 70.00  mean 80.00
//	Judge C:           E2 70.00, E3 50.00            mean 60.00
//	M = (50.00 + 80.00 + 60.00) / 3 = 63.33 (rounded down)
//	Offsets: A +13.33, B -16.67, C +3.33
//	Adjusted: A: E1 73.33, E2 53.33
//	          B: E1 73.33, E2 63.33, E3 53.33
//	          C: E2 73.33, E3 53.33
//	E1 = (73.33 + 73.33) / 2          = 73.33
//	E2 = (53.33 + 63.33 + 73.33) / 3  = 63.33
//	E3 = (53.33 + 53.33) / 2          = 53.33
func TestNormalizeHandWorked(t *testing.T) {
	sheets := []Sheet{
		{Judge: "A", Entry: 1, Raw: 6000, First: 6},
		{Judge: "A", Entry: 2, Raw: 4000, First: 4},
		{Judge: "B", Entry: 1, Raw: 9000, First: 9},
		{Judge: "B", Entry: 2, Raw: 8000, First: 8},
		{Judge: "B", Entry: 3, Raw: 7000, First: 7},
		{Judge: "C", Entry: 2, Raw: 7000, First: 7},
		{Judge: "C", Entry: 3, Raw: 5000, First: 5},
	}
	adj, stats, grand := Normalize(sheets)
	uassert.Equal(t, int64(6333), grand)
	uassert.Equal(t, 3, len(stats))
	uassert.Equal(t, int64(5000), stats[0].Mean)
	uassert.Equal(t, int64(1333), stats[0].Offset)
	uassert.Equal(t, int64(-1667), stats[1].Offset)
	uassert.Equal(t, int64(333), stats[2].Offset)
	want := []int64{7333, 5333, 7333, 6333, 5333, 7333, 5333}
	for i := range want {
		uassert.Equal(t, want[i], adj[i])
	}

	res := Rank([]int{1, 2, 3}, sheets, adj)
	uassert.Equal(t, 1, res[0].Entry)
	uassert.Equal(t, int64(7333), res[0].Score)
	uassert.Equal(t, 1, res[0].Rank)
	uassert.Equal(t, 2, res[1].Entry)
	uassert.Equal(t, int64(6333), res[1].Score)
	uassert.Equal(t, 3, res[2].Entry)
	uassert.Equal(t, int64(5333), res[2].Score)
	uassert.Equal(t, 3, res[2].Rank)
	uassert.Equal(t, "73.33", FormatScore(res[0].Score))
}

func TestNormalizeClamps(t *testing.T) {
	sheets := []Sheet{
		{Judge: "A", Entry: 1, Raw: 10000},
		{Judge: "A", Entry: 2, Raw: 0},
		{Judge: "B", Entry: 1, Raw: 10000},
		{Judge: "B", Entry: 2, Raw: 10000},
	}
	adj, _, grand := Normalize(sheets)
	// means 50.00 and 100.00, M = 75.00
	uassert.Equal(t, int64(7500), grand)
	uassert.Equal(t, int64(10000), adj[0]) // 100 + 25 clamped to 100
	uassert.Equal(t, int64(2500), adj[1])
	uassert.Equal(t, int64(7500), adj[2])
	uassert.Equal(t, int64(7500), adj[3])
}

func TestRankUnrankedAndTies(t *testing.T) {
	// Every judge gives the same raw score, so normalisation changes nothing
	// and all ranked entries tie on score.
	sheets := []Sheet{
		{Judge: "A", Entry: 1, Raw: 7000, First: 6},
		{Judge: "B", Entry: 1, Raw: 7000, First: 6},
		{Judge: "A", Entry: 2, Raw: 7000, First: 8},
		{Judge: "B", Entry: 2, Raw: 7000, First: 8},
		{Judge: "A", Entry: 3, Raw: 7000, First: 6},
		{Judge: "B", Entry: 3, Raw: 7000, First: 6},
		{Judge: "A", Entry: 4, Raw: 7000, First: 10}, // only one judge
	}
	adj, _, _ := Normalize(sheets)
	res := Rank([]int{1, 2, 3, 4, 5}, sheets, adj)
	// Entry 2 wins the first-criterion tie-break; 1 beats 3 on submission order.
	uassert.Equal(t, 2, res[0].Entry)
	uassert.Equal(t, 1, res[1].Entry)
	uassert.Equal(t, 3, res[2].Entry)
	uassert.Equal(t, 3, res[2].Rank)
	// Entry 4 has one judge, entry 5 none: both unranked, in entry order.
	uassert.Equal(t, 4, res[3].Entry)
	uassert.False(t, res[3].Ranked)
	uassert.Equal(t, 0, res[3].Rank)
	uassert.Equal(t, 5, res[4].Entry)
	uassert.False(t, res[4].Ranked)
}

func TestSplit(t *testing.T) {
	up, c1, c2 := Split(15_000_000, true)
	uassert.Equal(t, int64(3_750_000), up)
	uassert.Equal(t, int64(3_750_000), c1)
	uassert.Equal(t, int64(7_500_000), c2)

	up, c1, c2 = Split(7, true)
	uassert.Equal(t, int64(7), up+c1+c2)

	up, c1, c2 = Split(5_000_000, false)
	uassert.Equal(t, int64(5_000_000), up)
	uassert.Equal(t, int64(0), c1+c2)
}

func TestCommitHash(t *testing.T) {
	// Reference value computed outside Gno with Python's hashlib.
	got := CommitHash(3, []int{8, 7, 9}, "Clear README, good", "salt123")
	uassert.Equal(t, "094a563e478ac57fbc027c04bb0925815bfb59a55c8734c10d052277d8f3089d", got)
	uassert.NotEqual(t, got, CommitHash(3, []int{8, 7, 9}, "Clear README, good", "salt124"))
	uassert.NotEqual(t, got, CommitHash(4, []int{8, 7, 9}, "Clear README, good", "salt123"))
	uassert.NotEqual(t, got, CommitHash(3, []int{8, 7, 8}, "Clear README, good", "salt123"))
}

func TestFormatScore(t *testing.T) {
	uassert.Equal(t, "0.00", FormatScore(0))
	uassert.Equal(t, "100.00", FormatScore(10000))
	uassert.Equal(t, "7.05", FormatScore(705))
	uassert.Equal(t, "-16.67", FormatScore(-1667))
}
