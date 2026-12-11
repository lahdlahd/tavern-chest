package tavernchest

import (
	"chain"
	"chain/banker"
	"chain/runtime"
	"testing"

	"gno.land/p/joel/chest/v0"
	"gno.land/p/nt/avl/v0"
	"gno.land/p/nt/testutils/v0"
)

var (
	organiser = testutils.TestAddress("organiser")
	judgeA    = testutils.TestAddress("judgeA")
	judgeB    = testutils.TestAddress("judgeB")
	judgeC    = testutils.TestAddress("judgeC")
	alice     = testutils.TestAddress("alice")
	bob       = testutils.TestAddress("bob")
	carol     = testutils.TestAddress("carol")
	dave      = testutils.TestAddress("dave")
	mallory   = testutils.TestAddress("mallory")
)

const (
	gnot1 int64 = 1_000_000
	// The Cup's prize table: 15 / 10 / 5 GNOT.
	cupPrizes = "15000000,10000000,5000000"
	cupTotal  = 30 * gnot1
)

// schedule holds the deadlines of the competition under test.
type schedule struct {
	start, submitBy, commitBy, revealBy, claimBy int64
}

// Note: testing.SetRealm only holds in the frame that called it (and the
// calls it makes), so every helper sets the caller right before its call,
// and assertion callbacks take the func(cur realm) form.

// reset clears realm state between tests.
func reset() {
	competitions = avl.NewTree()
	lastID = 0
	totalLocked, totalPaid, totalBack = 0, 0, 0
}

func balance(a address) int64 {
	return banker.NewReadonlyBanker().GetCoins(a).AmountOf(Denom)
}

// lock creates a competition the way a real transaction would: the coins
// arrive in the realm and OriginSend reports them.
func lock(cur realm, prizes string, total int64, window int64) (int, schedule) {
	now := runtime.ChainHeight()
	s := schedule{start: now, submitBy: now + 10, commitBy: now + 20, revealBy: now + 30, claimBy: now + 40}
	testing.SetRealm(testing.NewUserRealm(organiser))
	sent := chain.Coins{{Denom, total}}
	testing.SetOriginSend(sent)
	testing.IssueCoins(selfAddr, sent)
	id := CreateCompetition(cross(cur), "Tavern Chest Cup", "Clarity,Setup,Design", "40,30,30",
		judgeA.String()+","+judgeB.String()+","+judgeC.String(), prizes,
		s.submitBy, s.commitBy, s.revealBy, s.claimBy, window)
	testing.SetOriginSend(nil)
	return id, s
}

func submit(cur realm, id int, who address, title string) int {
	testing.SetRealm(testing.NewUserRealm(who))
	return Submit(cross(cur), id, title, "https://github.com/example/"+title, "")
}

// judge commits now and remembers what to reveal.
type sheet struct {
	judge  address
	entry  int
	scores []int
	reason string
}

func commit(cur realm, id int, sh sheet) {
	testing.SetRealm(testing.NewUserRealm(sh.judge))
	h := chest.CommitHash(sh.entry, sh.scores, sh.reason, "salt-"+sh.judge.String())
	CommitScores(cross(cur), id, sh.entry, h)
}

func reveal(cur realm, id int, sh sheet) {
	testing.SetRealm(testing.NewUserRealm(sh.judge))
	RevealScores(cross(cur), id, sh.entry, csv(sh.scores), sh.reason, "salt-"+sh.judge.String())
}

func csv(v []int) string {
	s := ""
	for i, x := range v {
		if i > 0 {
			s += ","
		}
		s += itoa(x)
	}
	return s
}

func itoa(x int) string {
	if x == 0 {
		return "0"
	}
	s := ""
	for x > 0 {
		s = string(rune('0'+x%10)) + s
		x /= 10
	}
	return s
}

func skipTo(h int64) {
	now := runtime.ChainHeight()
	if h > now {
		testing.SkipHeights(h - now)
	}
}
