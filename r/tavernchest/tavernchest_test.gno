package tavernchest

import (
	"chain"
	"chain/runtime"
	"strings"
	"testing"

	"gno.land/p/joel/chest/v0"
	"gno.land/p/nt/uassert/v0"
)

// scoreAll has every judge commit the same scores for every entry, then
// reveal after the commit deadline.
func scoreAll(cur realm, id int, s schedule, sheets []sheet) {
	for _, sh := range sheets {
		commit(cur, id, sh)
	}
	skipTo(s.commitBy + 1)
	for _, sh := range sheets {
		reveal(cur, id, sh)
	}
}

func same(v int) []int { return []int{v, v, v} }

// A full competition: lock, submit, commit, reveal, finalize, claim and
// reclaim, with balances and solvency checked at each step.
func TestFullCompetition(cur realm, t *testing.T) {
	reset()
	realm0 := balance(selfAddr)
	org0 := balance(organiser)

	id, s := lock(cur, cupPrizes, cupTotal, 0)
	uassert.Equal(t, realm0+cupTotal, balance(selfAddr))
	ok, _, owed := Solvency()
	uassert.True(t, ok)
	uassert.Equal(t, cupTotal, owed)

	submit(cur, id, alice, "alice")
	submit(cur, id, bob, "bob")
	submit(cur, id, carol, "carol")

	sheets := []sheet{}
	for _, j := range []address{judgeA, judgeB, judgeC} {
		sheets = append(sheets,
			sheet{j, 1, same(9), "Clear and complete"},
			sheet{j, 2, same(7), "Good, setup steps miss a flag"},
			sheet{j, 3, same(5), "Thin on design"})
	}
	scoreAll(cur, id, s, sheets)
	uassert.Equal(t, realm0+cupTotal, balance(selfAddr)) // judging moves no money

	skipTo(s.revealBy + 1)
	Finalize(cross(cur), id)
	c := mustGet(id)
	uassert.Equal(t, 1, c.Results[0].Entry)
	uassert.Equal(t, 3, c.Results[2].Entry)

	alice0, bob0 := balance(alice), balance(bob)
	testing.SetRealm(testing.NewUserRealm(alice))
	Claim(cross(cur), id, 1)
	uassert.Equal(t, alice0+15*gnot1, balance(alice))
	uassert.Equal(t, realm0+15*gnot1, balance(selfAddr))

	testing.SetRealm(testing.NewUserRealm(bob))
	Claim(cross(cur), id, 2)
	uassert.Equal(t, bob0+10*gnot1, balance(bob))
	uassert.Equal(t, realm0+5*gnot1, balance(selfAddr))
	ok, bal, owed := Solvency()
	uassert.True(t, ok)
	uassert.Equal(t, 5*gnot1, owed)
	uassert.True(t, bal >= owed)

	// Carol never claims; after the claim deadline her 5 GNOT go back.
	skipTo(s.claimBy + 1)
	testing.SetRealm(testing.NewUserRealm(organiser))
	got := Reclaim(cross(cur), id)
	uassert.Equal(t, 5*gnot1, got)
	uassert.Equal(t, org0+5*gnot1, balance(organiser))
	uassert.Equal(t, realm0, balance(selfAddr))
	uassert.Equal(t, int64(0), c.Owed())
	uassert.Equal(t, 25*gnot1, c.Paid)
	uassert.Equal(t, 5*gnot1, c.Reclaimed)

	// Nothing is left, so a second reclaim fails.
	uassert.AbortsWithMessage(t, cur, "nothing to reclaim right now", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(organiser))
		Reclaim(cross(cur), id)
	})

	// Every page renders.
	for _, p := range []string{"", "guide", "c/1", "c/1/e/1", "c/1/e/3", "c/1/audit", "c/1/j/" + judgeA.String(), "c/9", "c/1/e/9", "nope"} {
		uassert.NotEqual(t, "", Render(p), p)
	}
	uassert.True(t, strings.Contains(Render("c/1/audit"), "reclaim"))
	uassert.True(t, strings.Contains(GetLeaderboard(id), `"rank":1`))
}

func TestLockRejectsWrongCoins(cur realm, t *testing.T) {
	reset()
	msg := "send exactly 30000000ugnot, the prize table total"
	bad := []chain.Coins{
		nil,
		{{Denom, cupTotal - 1}},
		{{Denom, cupTotal + 1}},
		{{"uatom", cupTotal}},
		{{Denom, cupTotal}, {"uatom", 1}},
	}
	for _, coins := range bad {
		now := testingHeight()
		uassert.AbortsWithMessage(t, cur, msg, func(cur realm) {
			testing.SetRealm(testing.NewUserRealm(organiser))
			testing.SetOriginSend(coins)
			CreateCompetition(cross(cur), "Cup", "Clarity,Setup,Design", "40,30,30",
				judgeA.String()+","+judgeB.String(), cupPrizes, now+10, now+20, now+30, now+40, 0)
		})
	}
	uassert.Equal(t, 0, competitions.Size())

	// Bad settings are refused before any coins are looked at.
	now := testingHeight()
	cases := []struct {
		msg                       string
		judges, prizes            string
		sub, com, rev, claim, win int64
	}{
		{"deadlines must be block heights in the future, in order: submission < commit < reveal < claim",
			judgeA.String() + "," + judgeB.String(), cupPrizes, now + 10, now + 10, now + 30, now + 40, 0},
		{"deadlines must be block heights in the future, in order: submission < commit < reveal < claim",
			judgeA.String() + "," + judgeB.String(), cupPrizes, now, now + 20, now + 30, now + 40, 0},
		{"judge listed twice: " + judgeA.String(),
			judgeA.String() + "," + judgeA.String(), cupPrizes, now + 10, now + 20, now + 30, now + 40, 0},
		{"the panel needs 2 to 7 judges",
			judgeA.String(), cupPrizes, now + 10, now + 20, now + 30, now + 40, 0},
		{"prizes must be listed highest first",
			judgeA.String() + "," + judgeB.String(), "5000000,10000000", now + 10, now + 20, now + 30, now + 40, 0},
		{"each prize must be a positive whole number of ugnot",
			judgeA.String() + "," + judgeB.String(), "10000000,0", now + 10, now + 20, now + 30, now + 40, 0},
	}
	for _, tc := range cases {
		uassert.AbortsWithMessage(t, cur, tc.msg, func(cur realm) {
			testing.SetRealm(testing.NewUserRealm(organiser))
			testing.SetOriginSend(chain.Coins{{Denom, cupTotal}})
			CreateCompetition(cross(cur), "Cup", "Clarity,Setup,Design", "40,30,30",
				tc.judges, tc.prizes, tc.sub, tc.com, tc.rev, tc.claim, tc.win)
		})
	}
	testing.SetOriginSend(nil)
}

func TestRevealMustMatchCommit(cur realm, t *testing.T) {
	reset()
	id, s := lock(cur, cupPrizes, cupTotal, 0)
	submit(cur, id, alice, "alice")
	sh := sheet{judgeA, 1, []int{8, 7, 9}, "Solid"}
	commit(cur, id, sh)

	uassert.AbortsWithMessage(t, cur, "reveals open after the commit deadline", func(cur realm) {
		reveal(cur, id, sh)
	})
	skipTo(s.commitBy + 1)

	salt := "salt-" + judgeA.String()
	uassert.AbortsWithMessage(t, cur, "reveal doesn't match the commitment", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(judgeA))
		RevealScores(cross(cur), id, 1, "8,7,8", "Solid", salt)
	})
	uassert.AbortsWithMessage(t, cur, "reveal doesn't match the commitment", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(judgeA))
		RevealScores(cross(cur), id, 1, "8,7,9", "Solid!", salt)
	})
	uassert.AbortsWithMessage(t, cur, "reveal doesn't match the commitment", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(judgeA))
		RevealScores(cross(cur), id, 1, "8,7,9", "Solid", "wrong salt")
	})
	uassert.AbortsWithMessage(t, cur, "no commitment for this entry", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(judgeB))
		RevealScores(cross(cur), id, 1, "8,7,9", "Solid", salt)
	})

	reveal(cur, id, sh)
	uassert.AbortsWithMessage(t, cur, "already revealed", func(cur realm) {
		reveal(cur, id, sh)
	})
	// Commitments are closed once reveals open.
	uassert.AbortsWithMessage(t, cur, "the commit phase is over", func(cur realm) {
		commit(cur, id, sheet{judgeB, 1, same(5), "Late"})
	})
	// Only panel judges can commit.
	uassert.AbortsWithMessage(t, cur, "only a judge on this competition's panel can do this", func(cur realm) {
		commit(cur, id, sheet{mallory, 1, same(5), "Not a judge"})
	})
}

// A judge who commits but never reveals is dropped, the miss shows on the
// scorecard, and the ranking still holds on the other judges.
func TestJudgeMissesReveal(cur realm, t *testing.T) {
	reset()
	id, s := lock(cur, cupPrizes, cupTotal, 0)
	submit(cur, id, alice, "alice")
	submit(cur, id, bob, "bob")

	for _, e := range []int{1, 2} {
		commit(cur, id, sheet{judgeC, e, same(10), "Would have scored high"})
	}
	scoreAll(cur, id, s, []sheet{
		{judgeA, 1, same(6), "Fine"},
		{judgeA, 2, same(8), "Better"},
		{judgeB, 1, same(5), "Fine"},
		{judgeB, 2, same(9), "Better"},
	})
	skipTo(s.revealBy + 1)
	Finalize(cross(cur), id)

	c := mustGet(id)
	uassert.Equal(t, 2, c.Results[0].Entry)
	uassert.Equal(t, 2, c.Results[0].Judges)
	uassert.True(t, c.Results[1].Ranked)
	uassert.Equal(t, 2, len(c.Stats)) // judge C never revealed
	uassert.True(t, strings.Contains(GetScorecard(id, judgeC), `"status":"missed"`))
	uassert.True(t, strings.Contains(Render("c/1/j/"+judgeC.String()), "**Missed reveals:** 2"))
	// Rank 3 has no eligible entry, so its 5 GNOT are reclaimable.
	uassert.Equal(t, 0, c.Slots[2].Entry)
	uassert.Equal(t, 5*gnot1, c.Slots[2].Parts[0])
}

// Recusal leaves an entry with one judge: it goes unranked, and the prize
// slot goes to the next eligible entry.
func TestRecusalUnranksEntry(cur realm, t *testing.T) {
	reset()
	id, s := lock(cur, cupPrizes, cupTotal, 0)
	submit(cur, id, alice, "alice") // the strongest entry, but only one judge can count
	submit(cur, id, bob, "bob")
	submit(cur, id, carol, "carol")

	testing.SetRealm(testing.NewUserRealm(judgeB))
	DeclareConflict(cross(cur), id, 1)
	testing.SetRealm(testing.NewUserRealm(judgeC))
	DeclareConflict(cross(cur), id, 1)

	uassert.AbortsWithMessage(t, cur, "you recused yourself from this entry", func(cur realm) {
		commit(cur, id, sheet{judgeB, 1, same(10), "Not allowed"})
	})
	uassert.AbortsWithMessage(t, cur, "already recused from this entry", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(judgeB))
		DeclareConflict(cross(cur), id, 1)
	})

	sheets := []sheet{{judgeA, 1, same(10), "Excellent"}}
	for _, j := range []address{judgeA, judgeB, judgeC} {
		sheets = append(sheets, sheet{j, 2, same(6), "Okay"}, sheet{j, 3, same(8), "Good"})
	}
	scoreAll(cur, id, s, sheets)
	skipTo(s.revealBy + 1)
	Finalize(cross(cur), id)

	c := mustGet(id)
	uassert.Equal(t, 3, c.Slots[0].Entry) // carol takes rank 1
	uassert.Equal(t, carol, c.Slots[0].Winner)
	uassert.Equal(t, 2, c.Slots[1].Entry) // bob takes rank 2
	uassert.Equal(t, 0, c.Slots[2].Entry) // rank 3 unused
	for _, r := range c.Results {
		if r.Entry == 1 {
			uassert.False(t, r.Ranked)
			uassert.Equal(t, 1, r.Judges)
		}
	}
	uassert.True(t, strings.Contains(Render("c/1/e/1"), "recused"))

	// Alice can't claim a prize she didn't win.
	uassert.AbortsWithMessage(t, cur, "only the winner can claim this prize", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(alice))
		Claim(cross(cur), id, 1)
	})
}

// Ties go to the higher first-criterion score, then to the earlier entry.
func TestTieBreaks(cur realm, t *testing.T) {
	reset()
	id, s := lock(cur, cupPrizes, cupTotal, 0)
	submit(cur, id, alice, "alice")
	submit(cur, id, bob, "bob")
	submit(cur, id, carol, "carol")
	// 40*6 + 30*8 + 30*6 = 660 = 40*9 + 30*5 + 30*5, so all three tie at 66.00.
	sheets := []sheet{}
	for _, j := range []address{judgeA, judgeB} {
		sheets = append(sheets,
			sheet{j, 1, []int{6, 8, 6}, "Even"},
			sheet{j, 2, []int{9, 5, 5}, "Clear but thin"},
			sheet{j, 3, []int{6, 8, 6}, "Even"})
	}
	scoreAll(cur, id, s, sheets)
	skipTo(s.revealBy + 1)
	Finalize(cross(cur), id)

	c := mustGet(id)
	for _, r := range c.Results {
		uassert.Equal(t, int64(6600), r.Score)
	}
	uassert.Equal(t, 2, c.Slots[0].Entry) // higher first criterion
	uassert.Equal(t, 1, c.Slots[1].Entry) // submitted before carol
	uassert.Equal(t, 3, c.Slots[2].Entry)
}

// Double, early, late and non-winner claims all fail.
func TestClaimRules(cur realm, t *testing.T) {
	reset()
	id, s := lock(cur, cupPrizes, cupTotal, 0)
	submit(cur, id, alice, "alice")
	submit(cur, id, bob, "bob")
	scoreAll(cur, id, s, []sheet{
		{judgeA, 1, same(9), "Top"}, {judgeB, 1, same(9), "Top"},
		{judgeA, 2, same(6), "Fine"}, {judgeB, 2, same(6), "Fine"},
	})

	uassert.AbortsWithMessage(t, cur, "claims open after the reveal deadline", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(alice))
		Claim(cross(cur), id, 1)
	})
	skipTo(s.revealBy + 1)

	// Claim finalizes on the way if nobody has yet.
	testing.SetRealm(testing.NewUserRealm(alice))
	Claim(cross(cur), id, 1)
	uassert.True(t, mustGet(id).Finalized)

	uassert.AbortsWithMessage(t, cur, "nothing to claim here: already paid, reclaimed or empty", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(alice))
		Claim(cross(cur), id, 1)
	})
	uassert.AbortsWithMessage(t, cur, "only the winner can claim this prize", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(mallory))
		Claim(cross(cur), id, 2)
	})
	uassert.AbortsWithMessage(t, cur, "only the winner can claim this prize", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(bob))
		Claim(cross(cur), id, 3) // rank 3 has no winner
	})
	uassert.AbortsWithMessage(t, cur, "no prize at that rank", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(bob))
		Claim(cross(cur), id, 4)
	})
	uassert.AbortsWithMessage(t, cur, "already finalized", func(cur realm) {
		Finalize(cross(cur), id)
	})
	uassert.AbortsWithMessage(t, cur, "reclaim opens after the claim deadline", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(organiser))
		Reclaim(cross(cur), id)
	})

	skipTo(s.claimBy + 1)
	uassert.AbortsWithMessage(t, cur, "the claim window is over", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(bob))
		Claim(cross(cur), id, 2)
	})
	uassert.AbortsWithMessage(t, cur, "only the organiser can reclaim", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(mallory))
		Reclaim(cross(cur), id)
	})
	// Bob's unclaimed 10 GNOT and the unused 5 GNOT go back together.
	testing.SetRealm(testing.NewUserRealm(organiser))
	uassert.Equal(t, 15*gnot1, Reclaim(cross(cur), id))
}

// A call routed through another realm can't lock, claim or reclaim. The
// maketx run case is covered by filetests/z_run_claim_filetest.gno.
func TestRoutedCallsCantMoveMoney(cur realm, t *testing.T) {
	reset()
	id, s := lock(cur, cupPrizes, cupTotal, 0)
	submit(cur, id, alice, "alice")
	scoreAll(cur, id, s, []sheet{{judgeA, 1, same(9), "Top"}, {judgeB, 1, same(9), "Top"}})
	skipTo(s.revealBy + 1)
	Finalize(cross(cur), id)

	msg := "call this function directly from your address"
	proxies := []string{"gno.land/r/mallory/proxy", "gno.land/r/joel/tavernchest_lookalike"}
	for _, p := range proxies {
		uassert.AbortsWithMessage(t, cur, msg, func(cur realm) {
			testing.SetRealm(testing.NewCodeRealm(p))
			Claim(cross(cur), id, 1)
		}, p)
		uassert.AbortsWithMessage(t, cur, msg, func(cur realm) {
			testing.SetRealm(testing.NewCodeRealm(p))
			testing.SetOriginSend(chain.Coins{{Denom, cupTotal}})
			now := testingHeight()
			CreateCompetition(cross(cur), "Cup", "Clarity,Setup,Design", "40,30,30",
				judgeA.String()+","+judgeB.String(), cupPrizes, now+10, now+20, now+30, now+40, 0)
		}, p)
	}
	testing.SetOriginSend(nil)

	// The real winner, calling directly, still can.
	testing.SetRealm(testing.NewUserRealm(alice))
	Claim(cross(cur), id, 1)

	skipTo(s.claimBy + 1)
	for _, p := range proxies {
		uassert.AbortsWithMessage(t, cur, msg, func(cur realm) {
			testing.SetRealm(testing.NewCodeRealm(p))
			Reclaim(cross(cur), id)
		}, p)
	}
}

func TestSubmissionRules(cur realm, t *testing.T) {
	reset()
	id, s := lock(cur, cupPrizes, cupTotal, 0)
	uassert.AbortsWithMessage(t, cur, "judges can't submit entries", func(cur realm) {
		submit(cur, id, judgeA, "judge")
	})
	submit(cur, id, alice, "alice")
	uassert.AbortsWithMessage(t, cur, "this address already has an entry", func(cur realm) {
		submit(cur, id, alice, "again")
	})
	uassert.AbortsWithMessage(t, cur, "repo must be an https:// link with no spaces", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(bob))
		Submit(cross(cur), id, "bob", "javascript:alert(1)", "")
	})
	uassert.AbortsWithMessage(t, cur, "realmPath must start with gno.land/ and have no spaces", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(bob))
		Submit(cross(cur), id, "bob", "https://github.com/bob/x", "r/bob/x")
	})
	uassert.AbortsWithMessage(t, cur, "title must be one line of 1 to 80 characters", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(bob))
		Submit(cross(cur), id, "two\nlines", "https://github.com/bob/x", "")
	})
	skipTo(s.submitBy + 1)
	uassert.AbortsWithMessage(t, cur, "submissions are closed", func(cur realm) {
		submit(cur, id, bob, "late")
	})
	uassert.AbortsWithMessage(t, cur, "no such competition", func(cur realm) {
		submit(cur, 99, bob, "nowhere")
	})
}

// The realm's normalisation matches the hand-worked example in the scoring
// package's tests.
func TestRealmNormalisationMatchesHandWorked(cur realm, t *testing.T) {
	reset()
	id, s := lock(cur, cupPrizes, cupTotal, 0)
	submit(cur, id, alice, "e1")
	submit(cur, id, bob, "e2")
	submit(cur, id, carol, "e3")
	// same(n) gives a raw score of n*10: same(6) is 60.00.
	scoreAll(cur, id, s, []sheet{
		{judgeA, 1, same(6), "a"}, {judgeA, 2, same(4), "a"},
		{judgeB, 1, same(9), "b"}, {judgeB, 2, same(8), "b"}, {judgeB, 3, same(7), "b"},
		{judgeC, 2, same(7), "c"}, {judgeC, 3, same(5), "c"},
	})
	skipTo(s.revealBy + 1)
	Finalize(cross(cur), id)
	c := mustGet(id)
	uassert.Equal(t, int64(6333), c.Grand)
	uassert.Equal(t, int64(1333), c.offsetOf(judgeA))
	uassert.Equal(t, int64(-1667), c.offsetOf(judgeB))
	uassert.Equal(t, int64(333), c.offsetOf(judgeC))
	want := []struct {
		entry int
		score int64
	}{{1, 7333}, {2, 6333}, {3, 5333}}
	for i, w := range want {
		uassert.Equal(t, w.entry, c.Results[i].Entry)
		uassert.Equal(t, w.score, c.Results[i].Score)
	}
	uassert.True(t, strings.Contains(Render("c/1/e/2"), "63.33"))
	_ = chest.Scale
}

// Tranches: 25% upfront, then two checkpoints that each need a majority of
// the judge panel. An unapproved tranche goes back after its window.
func TestTranches(cur realm, t *testing.T) {
	reset()
	const window = 10
	id, s := lock(cur, "16000000", 16*gnot1, window)
	submit(cur, id, alice, "alice")
	scoreAll(cur, id, s, []sheet{{judgeA, 1, same(9), "Top"}, {judgeB, 1, same(9), "Top"}})
	skipTo(s.revealBy + 1)
	Finalize(cross(cur), id)

	a0 := balance(alice)
	testing.SetRealm(testing.NewUserRealm(alice))
	Claim(cross(cur), id, 1)
	uassert.Equal(t, a0+4*gnot1, balance(alice)) // 25% upfront

	uassert.AbortsWithMessage(t, cur, "checkpoint 1 is open from block 164 to block 173", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(judgeA))
		ApproveTranche(cross(cur), id, 1, 1)
	})

	skipTo(s.claimBy + 1) // checkpoint 1 opens
	testing.SetRealm(testing.NewUserRealm(judgeA))
	ApproveTranche(cross(cur), id, 1, 1)
	uassert.AbortsWithMessage(t, cur, "already approved", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(judgeA))
		ApproveTranche(cross(cur), id, 1, 1)
	})
	uassert.AbortsWithMessage(t, cur, "a majority of judges hasn't approved this checkpoint yet", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(alice))
		ClaimTranche(cross(cur), id, 1, 1)
	})
	testing.SetRealm(testing.NewUserRealm(judgeB))
	ApproveTranche(cross(cur), id, 1, 1)
	uassert.AbortsWithMessage(t, cur, "only the winner can claim this prize", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(mallory))
		ClaimTranche(cross(cur), id, 1, 1)
	})
	testing.SetRealm(testing.NewUserRealm(alice))
	ClaimTranche(cross(cur), id, 1, 1)
	uassert.Equal(t, a0+8*gnot1, balance(alice))

	// Nothing more for the organiser yet: checkpoint 2 is still ahead.
	uassert.AbortsWithMessage(t, cur, "nothing to reclaim right now", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(organiser))
		Reclaim(cross(cur), id)
	})

	// Checkpoint 2 passes with no approvals, so its 8 GNOT go back.
	skipTo(s.claimBy + 2*window + 1)
	uassert.AbortsContains(t, cur, "checkpoint 2 is open from block", func(cur realm) {
		testing.SetRealm(testing.NewUserRealm(alice))
		ClaimTranche(cross(cur), id, 1, 2)
	})
	o0 := balance(organiser)
	testing.SetRealm(testing.NewUserRealm(organiser))
	uassert.Equal(t, 8*gnot1, Reclaim(cross(cur), id))
	uassert.Equal(t, o0+8*gnot1, balance(organiser))
	c := mustGet(id)
	uassert.Equal(t, int64(0), c.Owed())
	uassert.True(t, strings.Contains(Render("c/1/audit"), "reclaimed"))
}

// Commit hashes from the realm's helper match the scoring package.
func TestCommitHashHelper(cur realm, t *testing.T) {
	uassert.Equal(t, chest.CommitHash(3, []int{8, 7, 9}, "Clear README, good", "salt123"),
		CommitHash(3, "8,7,9", "Clear README, good", "salt123"))
}

func testingHeight() int64 {
	return runtime.ChainHeight()
}
