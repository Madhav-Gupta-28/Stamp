# Stamp — the front end

**The structure, the content and the data are finished. The visual design is not,
and is yours.**

This is a working Next.js app with five routes, every page's content written and
every figure wired to X Layer mainnet. It is deliberately plain. The job it does
is make sure that when you redesign it, nothing has to be *invented* — every
claim, number, table, state and edge case that belongs on these pages is already
on them, so you can cut what is not worth keeping instead of discovering three
days in that a page needs a section nobody wrote.

```sh
cd web
npm install
npm run dev          # http://localhost:3200
npm test             # 48 unit tests
npm run typecheck
npm run verify:reads # drives the whole read layer against live mainnet
```

---

## 1. Who this is for, in the order that matters

Design decisions follow from this, so it comes first.

| | Who | What they need | Where they land |
| --- | --- | --- | --- |
| 1 | **A hackathon judge** | Ten minutes, maybe three. Is this real, did they really use TapeOut, can I check it without installing anything. | `/` then `/verify` |
| 2 | **The X Layer / OKX team** | Did they use our primitive in a way we did not anticipate. | `/` → "What of TapeOut this uses" |
| 3 | **Somebody from a link on X** | What is this in one line, and is there something to press. | `/` hero → the simulator |
| 4 | **A developer** | How does it work, could I write my own payoff. | `/how` → the repo |

Audience 1 dominates. There are **11 paying slots** and the field is maybe
15–30 complete entries, so the page has to survive a sceptical skim by somebody
who has already seen nine other projects today.

## 2. The pages, and the one job each has

Four designed surfaces and one detail template. That is the whole site, and it
should stay that size.

### `/` — Landing
**Job: a stranger understands the claim in eight seconds and presses one thing.**

Ordered as a sceptic's questions: what is this → is it real → why would it work
→ has it happened → what is wrong with it.

1. Hero — the claim, three buttons, chain chip
2. **Live number tiles** — instruments, legs resting, lifecycles, dust, block
3. **The simulator, embedded** (not linked — see §4)
4. "A payoff that cannot read the clock" + figure
5. "Why nobody has to review it" — the security model + envelope figure
6. "It settles against a circuit we have never read" — the differentiator
7. Two lifecycles, with the conservation blocks
8. "Not a split-token vault" + trade figure
9. **What of TapeOut this uses** — six ways, with numbers
10. **What is wrong with it** — four honest limits
11. Close — the cost, and three exits

### `/how` — How it works
**Job: take somebody from "what is a netlist" to being able to read the spec.**

Seven numbered chapters, one figure each, each ending in **checkable links** — a
spec section, a line of source, a `cast` command. Then "six things it does not
have".

This is *not* a docs page. See §3.

### `/app` — The app
**Job: do things.** Two instruments, ordered by how much the visitor must commit.

1. Status header (chain, block, live/unreachable)
2. **Price it yourself** — the simulator, no wallet
3. **Take the live offer** — connect / faucet / approve / take
4. **The lens flatters nothing** — two curves side by side, selectable
5. Instruments — a card per series
6. Component library — circuits 3/4/5, read live
7. Check it yourself — `cast` commands

### `/app/[series]` — One instrument
**Job: everything about one of them.** A detail template, not a new design
language. Identity → curve → three spec tables → the standing-offer or
lifecycle block → `cast` commands.

### `/verify` — Verify
**Job: let a sceptic falsify every claim.** This is the credibility engine and
the reason to believe the rest.

1. **"Try to disprove it"** — the clone-and-run block
2. **13 checks that run in the reader's browser, live** (see §5)
3. The address book
4. Our own silicon, transaction by transaction
5. The two lifecycles, event by event
6. What was tested — and what only mainnet could establish
7. Vulnerabilities found, and what happened to them
8. Known limits — all nine
9. **37 claims this project got wrong** — eight of them shown
10. What it cost, with the subtraction shown
11. What is not done

## 3. What we deliberately do **not** have

Worth as much as the list above.

- **No docs page.** The documentation is `ARCHITECTURE.md` — 300 KB, and it
  renders perfectly on GitHub. A hand-built HTML copy would be a worse version
  of a file that already exists, and would go stale. `/how` is a narrative, not
  documentation; it ends by handing the reader to the real thing.
- **No "how to use" page.** Instructions belong on the buttons. The desk's three
  steps are numbered *in their own labels*. A separate page explaining a
  three-button flow is a page nobody reads about a thing nobody needed.
- **No blog, no roadmap, no team page.** There is no team, and a roadmap is a
  promise — this project's entire pitch is that it only claims what is already
  on chain.
- **No tabs for the instruments.** The old page used them; cards that link to a
  real URL are better, because a judge can be *sent* to series #3.
- **No token, no waitlist, no email capture.** Nothing to collect.

## 4. Four things that are load-bearing — please keep them

Restyle freely. These are the ones where changing the behaviour breaks an
argument the project is making.

1. **The simulator stays on the landing page.** The single most persuasive asset
   here is a reader typing a number and watching TapeOut's interpreter answer. A
   link to it converts a fraction of what an embed does, and this is the one
   thing no competing entry can copy in a day.
2. **An em dash means "not read", and is never a zero.** Every read can fail and
   every failure renders as `—`. A solvency flag or a leg count that fails closed
   to `0` is a *false statement*. There is a `<Dim />` component for this; please
   do not style it to look like a value.
3. **Every number is monospaced and tabular.** `font-variant-numeric:
   tabular-nums`, so a figure that updates does not make the row jump. The whole
   argument is that these numbers are measured — they should look measured.
4. **Colour is never the only signal.** `.good` and `.bad` always carry a word
   too. About one man in twelve cannot distinguish the two hues.

## 5. The verify page's live checks

`lib/checks.ts`. Thirteen assertions, each a real `eth_call` from the visitor's
browser with no backend in the path. Three rules make it worth anything:

- **Each states its expectation before it runs.** The page cannot decide what
  counts as a pass after seeing the answer.
- **Three states, never two.** A check that cannot reach a node is `no answer`,
  not a tick. An unreachable endpoint is not evidence about the protocol.
- **Each hands over the `cast` command that made it.** The button says *"Don't
  trust this page — run it yourself."* If the two disagree, we are wrong.

Adding one is about fifteen lines in `CHECKS`. `npm run verify:reads` runs the
same thirteen in CI, so they cannot rot silently.

## 6. The design system

`app/globals.css`, ~340 lines, **written to be replaced**. Every colour is a
token on `:root`, redefined for dark mode. A hex code in a component is a bug.

```
layout      .wrap .band .grid .beside .row .tiles
type        .claim .lede .eyebrow .note .mono .num .k .v .dim .good .bad
components  .panel .spec .chip .btn .tab .bar .log .readout .checks .vrow
surfaces    .figure .curvebox .wide .err
```

- `.band` is a horizontal slab with a rule under it. Every page is a stack of
  them. `.band.tight` for less padding, `.band.open` for no bottom rule.
- `.wide` wraps any table that will not fit a phone, so it scrolls rather than
  reflowing into nonsense.
- Dark mode is handled under both `@media (prefers-color-scheme: dark)` (guarded
  with `:root:not([data-theme="light"])`) and `:root[data-theme="dark"]`. There
  is no theme toggle yet; the hooks for one are there.

**Brand assets** are in `../brand/`: `stamp-mark.svg`, `stamp-badge.svg` (navy
field, for GitHub's dark theme), `favicon.svg`, `x-avatar.png` (400×400),
`x-header.png` (1500×500). The favicon is copied to `app/icon.svg` — if the mark
changes, copy it again.

## 7. The data layer

`lib/`. You should rarely need to touch this, but three things in it constrain
what the UI can do.

### Reads go through Multicall3 — one request, not forty

X Layer has Multicall3 at the canonical address (measured, not assumed). A whole
page load is **one `eth_call`**: 4 requests total for three instruments, and
that count is constant in the number of instruments.

This matters because the single-file page this replaces could not do it — with
no build step it hand-rolled JSON-RPC batching, and X Layer refuses a batch of
more than ten calls *and* answers batches without the `id` field. Both problems
stop existing inside one `eth_call`.

### **Never put a payoff curve in a multicall**

The one hard rule. `payoffCurve` runs the interpreter once per point, and
`aggregate3` executes its calls inside a single `eth_call` against a single
50,000,000 gas cap. Measured:

```
series #1 (Cerebr's circuit 16)   33 pts   45,351,354 gas   <- 91% of the cap
                                  41 pts   56,326,917       refused
series #2 / #3 (our 112-gate collar)
                                  33 pts    9,805,515
```

Three curves together are ~65 M and would fail *as a unit*, including the two
that are cheap. So each curve is its own request, the point count is a **budget
rather than a constant**, and a refusal is retried at half the points — a
coarser curve is a true picture of the payoff, an empty panel is not. You will
see series #1 draw at 17 points and say so; that is working, not broken.

`npm run verify:reads` re-measures this against mainnet and fails if a budget in
`lib/curve.ts` has gone stale.

### The event history cannot be read in a browser

X Layer caps `eth_getLogs` at **100 blocks** and the lifecycle events are tens of
thousands of blocks back. So transaction hashes live in `lib/facts.ts`,
transcribed from `EVIDENCE.md`, and the page says so rather than implying they
were read live. Everything that *can* be read live, is.

| File | What it is |
| --- | --- |
| `lib/chain.ts` | chain def, every address, explorer links |
| `lib/abi.ts` | **generated** — `npm run abi` from the forge artifacts. Never edit. |
| `lib/format.ts` | exact decimal maths, locale-independent grouping |
| `lib/reads.ts` | the multicall read layer |
| `lib/curve.ts` | the curve, and the gas budget above |
| `lib/facts.ts` | the archive: hashes, lifecycles, limits, corrections |
| `lib/checks.ts` | the thirteen live assertions |
| `lib/useStamp.ts` | the hooks every page reads through |

## 8. The money path — read this before touching `Desk.tsx`

Four defects lived in the old page's take path, all invisible to a syntax check,
all found by driving its own JavaScript with a wallet that **records calldata
instead of signing it**. They are written up in `ARCHITECTURE.md` §16.36. The
component is shaped the way it is because of them:

1. **A stale quote built a doomed transaction.** When a refresh failed the old
   page still signed — the amount for 500 legs at the price of one. The offer is
   now read *directly, not from any cache*, in the click handler, immediately
   before signing, and silence means nothing is signed.
2. **`BigInt()` on a typed leg count** accepted `0x2` and `0b11` and leaked V8's
   internal error text onto the page. Use `toCount`, which takes plain digits or
   returns `null`.
3. **A shared guard restored the button's caption**, turning "Connected" back
   into "Connect a wallet". Captions are derived from state; nothing writes one
   from a `finally`.
4. **`toLocaleString()` on money.** In de-DE it renders 1,234,567.89 as
   `1.234.567.890000`. Everything goes through `fromUnits`.

`maxCost` is always the exact quoted cost, never a blank cheque. Note that this
is *why* defect 1 survived review — the worst case was a revert rather than an
overpayment, so the bug never announced itself. **Capping the damage is not the
same as refusing to act.**

`test/format.test.ts` pins all four. If you change the leg-count input, run it.

## 9. Security

`next.config.mjs` sends CSP, `X-Frame-Options: DENY`, `nosniff`,
`Referrer-Policy` and `Permissions-Policy`. The framing headers are the ones that
matter: a dapp inside somebody else's iframe is how a signature gets taken from
someone who thought they were pressing something else, and only the browser can
stop it. *(The single-file site was serving none of these — measured against the
live deployment.)*

**`connect-src` is tight.** If you add an RPC endpoint to `lib/chain.ts`, add it
to `next.config.mjs` too or the browser will block it.

## 10. What is still open

- **No loading skeletons.** Panels render with em dashes and fill in. Fine
  functionally, slightly abrupt visually.
- **No theme toggle**, though the CSS supports `data-theme`.
- **No mobile nav collapse** — the links wrap to a second row under 860px. Works,
  not elegant.
- **`/app/[series]` is server-rendered on demand** rather than statically
  generated, because the instrument list is discovered from the chain.
- **The old page is still what is deployed** at stamp-xlayer.vercel.app. This app
  is a separate Vercel project until it has been reviewed; swapping is a
  deployment change, not a code change.
- Open-graph images are not set — `app/layout.tsx` has the metadata block ready.
