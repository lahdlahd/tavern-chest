# Tavern Chest

Run a small competition on Gno where the prize money is locked up front, judges score in the open, and winners pay themselves out.

An organiser locks the exact prize pool when they create a competition. Builders submit entries. Judges commit their scores as a hash, then reveal them with a one-line reason, so nobody can copy or react to another judge. The realm evens out harsh and generous judges, ranks the entries, and lets each winner claim their prize. Whatever isn't won or claimed goes back to the organiser. There's no admin, no pause and no withdrawal.

*Tavern Chest is an unofficial community project. It is not made or endorsed by the Gno team.*

## Live

- Realm on Onyx: https://onyx.testnets.gno.land/r/g1f7r7p3z2wd2felzllg8aus4lccetus89jxzrfd/tavernchest/v1
- First competition: `:c/1` on that page
- Demo video: https://youtu.be/NZMnJa4TEcc
- RealmCheck score: (added after deploy)

## Judges: the two-minute path

1. Open the realm page on Onyx. The home page lists every competition, the GNOT locked and paid, and whether the realm holds enough to pay everything it owes.
2. Open a competition (`:c/1`). You see the rubric, the judges, the prize table and the deadlines, then the leaderboard once it's final.
3. Open an entry (`:c/1/e/1`). Each judge's raw score, their offset, the adjusted score and their one-line reason are all there.
4. Open the audit page (`:c/1/audit`). Every prize slot, each part of it, who approved it and every payout, with the solvency check at the top.

No wallet or install is needed to look around. The action links on each page open the call in a wallet.

## Try it with gnokey

Replace `<address>` with the deployer's address and `mykey` with your key name.

Submit an entry to competition 1:

```
gnokey maketx call -pkgpath gno.land/r/<address>/tavernchest -func Submit \
  -args 1 -args "My entry" -args "https://github.com/me/my-entry" -args "" \
  -gas-fee 1000000ugnot -gas-wanted 20000000 \
  -broadcast -chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443 mykey
```

As a judge, make your commitment offline, then commit it before the commit deadline:

```
python3 tools/commit-hash.py --entry 1 --scores 8,7,9 --reason "Clear setup steps, design section is thin" --criteria 3

gnokey maketx call -pkgpath gno.land/r/<address>/tavernchest -func CommitScores \
  -args 1 -args 1 -args <hash> \
  -gas-fee 1000000ugnot -gas-wanted 20000000 \
  -broadcast -chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443 judgekey
```

After the commit deadline, reveal with the same scores, reason and salt:

```
gnokey maketx call -pkgpath gno.land/r/<address>/tavernchest -func RevealScores \
  -args 1 -args 1 -args 8,7,9 -args "Clear setup steps, design section is thin" -args <salt> \
  -gas-fee 1000000ugnot -gas-wanted 20000000 \
  -broadcast -chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443 judgekey
```

Read-only checks, no key needed:

```
gnokey query vm/qeval -remote https://rpc.onyx.testnets.gno.land:443 \
  --data 'gno.land/r/<address>/tavernchest.Solvency()'
gnokey query vm/qeval -remote https://rpc.onyx.testnets.gno.land:443 \
  --data 'gno.land/r/<address>/tavernchest.GetLeaderboard(1)'
```

## How a competition runs

1. **Lock.** The organiser calls `CreateCompetition` with the title, rubric, judges, prize table and four block-height deadlines, and sends exactly the prize total in ugnot. Any other amount or coin is refused. Nothing about the competition can be changed afterwards.
2. **Submit.** Until the submit deadline, anyone who isn't a judge submits one entry: a title, an https repo link and an optional realm path.
3. **Commit.** Until the commit deadline, each judge commits `sha256` of their scores, reason and a secret salt for each entry, or declares a conflict on an entry to recuse.
4. **Reveal.** Until the reveal deadline, judges reveal. The realm rejects any reveal that doesn't match its commitment.
5. **Finalize.** After the reveal deadline anyone can call `Finalize` (claims and reclaims also do it automatically).
6. **Claim.** Winners call `Claim` before the claim deadline. With tranches on, 25% is paid then, 25% at checkpoint 1 and 50% at checkpoint 2, each released once a majority of the judges approve.
7. **Reclaim.** After the claim deadline, the organiser takes back unused prize slots, unclaimed prizes and tranches nobody approved or claimed in time.

### Scoring

- Each judge scores each criterion from 0 to 10. A raw score is the weighted sum, out of 100 (weights add to 100).
- Each judge's mean `m_j` is taken over the entries they revealed. `M` is the mean of the judge means. A judge's offset is `M - m_j`.
- `adjusted = clamp(raw + offset, 0, 100)`. An entry's score is the average of its adjusted scores.
- An entry needs at least 2 counted judges to be ranked. Recused judges and judges who didn't reveal don't count.
- Ties go to the higher first-criterion average, then to the earlier entry.
- If a prize rank has no ranked entry, that slot goes back to the organiser at reclaim time.

The math is fixed point (two decimals) and lives in `p/chest`, so it can be tested and reused on its own.

## Architecture

```
p/chest/              gno.land/p/<address>/chest/v0      pure scoring: rubric, raw score,
                                                          normalisation, ranking, tranche split,
                                                          commit hash
r/tavernchest/        gno.land/r/<address>/tavernchest   competitions, money, pages
  tavernchest.gno     state and every public function
  render.gno          gnoweb pages
tools/commit-hash.py  offline commitment helper for judges
tests/                end-to-end tests on a real local node
deploy.sh             deploys both packages to Onyx or mainnet under your address
```

Pages: `/` (home), `:c/<id>` (competition), `:c/<id>/e/<n>` (entry), `:c/<id>/j/<address>` (judge scorecard), `:c/<id>/audit` (money trail), `:guide` (how it works).

Read functions for other realms and tools: `GetCompetition(id)`, `GetLeaderboard(id)` and `GetScorecard(id, judge)` return JSON; `Solvency()` returns whether the balance covers everything owed; `CommitHash(entry, scores, reason, salt)` matches the offline helper.

## Security rules

- `CreateCompetition`, `Claim`, `ClaimTranche` and `Reclaim` only accept a direct call from a user's own address. A call routed through another realm or a `maketx run` script is refused, so no contract can lock, claim or reclaim on someone's behalf.
- The exact prize total must be sent in ugnot, as one coin. Anything else is refused.
- Every payout records its new state before coins move. Each prize part can be paid once.
- There's no admin, no pause, no upgrade path and no withdrawal function. Money only leaves through a claim or a reclaim.
- Judges can't submit entries. A recused judge can't commit or reveal for that entry.
- Lists are bounded: at most 64 entries, 7 judges, 6 criteria and 16 prizes per competition, with length limits on every text field.
- User text on the pages is escaped before it's shown.
- `Solvency()` and the audit page let anyone check that the realm holds what it owes.

## Tests

Unit and realm tests (20), run from a Gno workspace that has the examples tree:

```
gno test -v ./p/chest ./r/tavernchest
```

They cover the plan's required cases: a full competition with balances checked at each step, wrong coins at lock, a reveal that doesn't match its commit, a judge who never reveals, a recusal that leaves an entry unranked and moves its prize, tie breaks, double, early, late and non-winner claims, routed calls, and the normalisation matching a hand-worked example. Tranches, submission rules and the commit hash have their own tests.

End-to-end tests (`tests/*.txtar`) start a real in-memory node, deploy with `gnokey maketx addpkg`, lock a pool, check that wrong amounts and `maketx run` scripts are refused, and render the pages. Copy them into `gno.land/pkg/integration/testdata/` of a Gno checkout and run:

```
go test ./gno.land/pkg/integration -run 'TestTestdata/tavernchest_'
```

`sh tests/make-e2e.sh` rebuilds them from the current sources. All of this passes on Gno v1.8.0-rc.1 (what Onyx runs) and v1.8.1.

## Deploy

```
sh deploy.sh <gnokey key name> <your g1 address>
```

The code uses `joel` as a placeholder namespace. The script copies the sources into `build/` with your address in its place, deploys the scoring package, waits for Onyx to enable it, then deploys the realm. Onyx type-checks every new package before enabling it, so each step waits a little. Use `sh deploy.sh --build-only <address>` to only prepare `build/`. If the plain paths are already taken, add a version, for example `sh deploy.sh mykey <address> v1`, to deploy to `p/<address>/chest/v1` and `r/<address>/tavernchest/v1`.

To deploy to gno.land mainnet (`gnoland-1`) instead, set `NETWORK=mainnet`:

```
NETWORK=mainnet sh deploy.sh <gnokey key name> <your g1 address> v1
```

The guide page picks the right `-chainid` and `-remote` for whichever chain the realm runs on.

## Limits

- Judges, rubric, prizes and deadlines can't change after creation. Make a new competition to fix a mistake.
- Deadlines are block heights, not times.
- Testnet GNOT only. No other coins, tokens or NFTs.
- No disputes, no AI judging and no separate frontend.
- A judge who loses their salt can't reveal. Their scores are left out and their scorecard shows it.

## License

MIT. See LICENSE.
