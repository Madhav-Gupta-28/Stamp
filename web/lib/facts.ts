/**
 * The things that are true but not readable from the chain today.
 *
 * Transaction hashes, block numbers and the two finished lifecycles: a judge can
 * click every one of these, and none of them can be recovered by a browser on
 * its own, because X Layer's public nodes cap `eth_getLogs` at **100 blocks**
 * and these events are tens of thousands of blocks back. So they are recorded
 * here, transcribed from EVIDENCE.md, which was itself recovered from the
 * series' own logs rather than from notes.
 *
 * Everything that *is* readable live is read live -- see lib/checks.ts. The
 * split between this file and that one is deliberate: this is the archive, that
 * is the audit, and nothing appears in both.
 *
 * **If a number here disagrees with EVIDENCE.md, EVIDENCE.md is right.**
 * `npm run test` pins the ones that are also assertions.
 */

export const CHAIN_ID = 196;
export const BUILT = { from: "2026-11-19", to: "2026-11-23" } as const;
/** Read back from the blocks in EVIDENCE.md section 2, not from memory. */
export const MAINNET_SESSIONS = [
  { date: "20 November 2026", txs: 18 },
  { date: "23 November 2026", txs: 4 },
] as const;

export const SPEND = {
  /**
   * Protocol spend. NOT the same as what left the float, and the difference is stated
   * rather than netted away: 0.025 OKB was sent to a personal wallet on 25 November to
   * buy the wNVDAx that series #4 holds as collateral. That is an asset sitting in a
   * vault, not a cost, so it is excluded here and shown on its own line below.
   */
  // Truncated, not rounded, so the headline is literally findable in the subtraction
  // below. 0.029943 would be the nearer figure and is not a prefix of 0.029942896...,
  // and a headline a reader cannot trace to the arithmetic is the thing this block exists
  // to prevent. test/facts.test.ts enforces it.
  total: "0.029942 OKB",
  usd: "$2.43",
  bem: "0.14 BEM",
  float: "0.1 OKB",
  /** Reconciled against the two wallets' live balances, to the wei. */
  reconciliation: [
    "0.1  -  0.042064942491135418  -  0.002992160678336766  =  0.054942896830527816",
    "         maker, now               taker, now                left the float",
    "",
    "0.054942896830527816  -  0.025000000000000000  =  0.029942896830527816",
    "   left the float            bought collateral          protocol spend",
  ],
  lines: [
    ["Deploy the protocol and run series #1 end to end", "0.000444 OKB"],
    ["Buy 0.1375 BEM", "0.017200 OKB"],
    ["Five tape-outs (circuits #1\u2013#5, 0.0013 each)", "0.006500 OKB"],
    ["Gas, everything else in that session", "0.000197 OKB"],
    ["Series #3: create, mint, approve, open the standing offer", "0.000164 OKB"],
    ["Buy 0.0403 BEM more, for circuit #6", "0.004000 OKB"],
    ["Deploy StampPriceAttestor and attest the first NVDA price", "0.000061 OKB"],
    ["Tape out circuit #6 — the $156.00 NVDA collar", "0.001300 OKB"],
    ["Series #4: create, approve, mint and open on real wNVDAx", "0.000077 OKB"],
    ["Processor (CPU #436)", "0.10 BEM"],
    ["Transistor mints (112, 112, 385, 112)", "0.04 BEM"],
  ] as const,
  /** Not a cost. An asset the vault holds, and the reason the float moved further. */
  collateralBought: "0.025 OKB -> 0.013242 wNVDAx, now escrowed in series #4",
} as const;

/* ---- the oracle problem, measured ------------------------------------------------------- */

/**
 * Why series #4 declares an oracle we operate.
 *
 * Every route to a third-party equity price on X Layer was tried on 2026-11-25 and every
 * one is closed. This is the measurement that justifies `StampPriceAttestor` existing at
 * all, and it is published because the alternative -- an author-run oracle with no
 * explanation -- looks like laziness rather than the only remaining option.
 */
export const ORACLE_ROUTES = [
  ["Chainlink Data Streams", "NVDA/USD exists", "$150/month, no free tier"],
  ["Chainlink Data Feeds (push)", "live on X Layer", "crypto and FX only, no equities"],
  ["Chainlink Functions", "a real DON", "no router on X Layer, and no LINK token"],
  ["Pyth contracts", "has NVDA", "not deployed on X Layer at all"],
  ["Pyth Hermes signed updates", "public metadata", "401 unauthorized on the signed endpoint"],
  ["Wormhole core bridge", "would verify a Pyth VAA", "no core bridge on X Layer"],
  ["RedStone gateway", "Equis used it in September", "403 Missing Authentication Token"],
  ["Uniswap v4 TWAP on NVDAx", "a pool exists", "0.311 tokens across every pool"],
] as const;

/* ---- our own silicon -------------------------------------------------------------------- */

export const SILICON = [
  {
    what: "Keep the floor: open() on series #3, 10 sCOLL in",
    detail:
      "the exact call /app builds. 9.95 of each leg minted, 0.05 to the circuit author, " +
      "the offer going 995 -> 1,004.95 legs and the floor staying with the maker",
    tx: "0x69ce86091e92648c0ff2e280c36e60b0eae01e42d165b82ce3b14f4494da4e9c",
  },
  {
    what: "Buy 0.1375 BEM for 0.0172 OKB",
    detail: "Uniswap v3 BEM/WOKB, 1% fee tier",
    tx: "0xa94357520fd9650209d25f7b2458e5c2451c2deb52ceaed817adaac1adba0c47",
  },
  {
    what: "Stamp processor — CPU #436",
    detail: "0xCc42b53B967F341534F285010F4ffF67107B958a",
    tx: "0x89a7bccd4eec0d019a5878b4799d5a0434e5adffb5c031d9f708208088bd3e1f",
  },
  {
    what: "Mint 112 transistors",
    detail: "one per gate of circuit #1, all burned by the tape-out",
    tx: "0xf23f530c8d9677f20e3156b620745c7c9b962698474465cee7b201bd2e47d608",
  },
  {
    what: "Circuit #1 — the reference collar, min(x, 22,000)",
    detail: "24 in / 24 out / 0 latches · 112 gates",
    tx: "0xfdfd9001532fcc624d1623a9cc5a9ed421dc9c025d831faaa80d9a81b578a4a5",
  },
  {
    what: "Mint 385 transistors",
    detail: "all of them in one transaction, for a single 0.01 BEM fee",
    tx: "0x54cdf2dae5c7794871883ac0ec458e022ca85207d03a3a4beba1f366101c000a",
  },
  {
    what: "Circuit #3 — cmp24",
    detail: "48 in / 1 out · 312 gates",
    tx: "0x887cf34e56316cccff90d744134e9067da768ba922b0692b89d3636231f8dad1",
  },
  {
    what: "Circuit #4 — mux24",
    detail: "49 in / 24 out · 73 gates",
    tx: "0x469df7bf1eb2e923133e840ec3aecbe3baec0445f3e53637b8fe9e934e383a48",
  },
  {
    what: "Circuit #5 — min24, REF-composed",
    detail: "48 in / 24 out · 385 gates reported, 0 transistors burned",
    tx: "0xab54a5cbf0b62e6b08194314bec3aca07b30e9eb05ad2ab95c6ac344a419adff",
  },
  {
    what: "Buy 0.0403 BEM more, for circuit #6",
    detail: "Uniswap v3 BEM/WOKB 1% tier, the same route the first purchase used",
    tx: "0x49590b6e1a1c3e4db6f0f8decd816569360d653a8725655d4ade1f75ca1d6420",
  },
  {
    what: "StampPriceAttestor — the NVDA oracle, author-operated and says so",
    detail: "0xeC6799ADF9779Ca3709c372bba507aFaeDAeC4E8",
    tx: "0x079f8943fe48f52f6fc24d46df8fd068f33afc671d5bb3cc2a771df1be7a4f1b",
  },
  {
    what: "First attested NVDA price — $154.59, Yahoo and Nasdaq at 102.6 bps apart",
    detail: "round 1, with keccak256 of both raw responses recorded on chain",
    tx: "0xa7b685936d3fbc4569e2e9a5e3f8e7e22cef5ec8e6650c922ec550615ed1c7a4",
  },
  {
    what: "Circuit #6 — min(x, 15,600), the $156.00 NVDA collar",
    detail: "112 gates, 784 bytes, 0 latches; eval(6, 0x204e00) returns 0xf03c00 on mainnet",
    tx: "0x4f9ea3e214ee21db21ba728b6a53ef57b8a247552d7f3ebd10017cba1e8a5998",
  },
  {
    what: "Series #4 — created on real wNVDAx at the address predict() named",
    detail: "0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad",
    tx: "0xa56c35f9c9fe2c6b318dcb559fdae84cb85ccb21be2fe71ee45f07e2c062460d",
  },
  {
    what: "Series #4 — minted both legs and opened the offer",
    detail: "0.50% author fee taken on a real equity: 66,207,923,298,266 units to ownerOf(6)",
    tx: "0xac0b937cc6635d7c894f0da7edd73e1e79b463b9c3673ad9c9a97ed89039df2b",
  },
] as const;

/* ---- the two finished lifecycles -------------------------------------------------------- */

export type Lifecycle = {
  series: `0x${string}`;
  n: number;
  payoff: string;
  events: readonly { block: number; event: string; tx?: string; note?: string }[];
  settlement: readonly string[];
  /** The one-line claim this lifecycle is evidence for. */
  shows: string;
};

export const LIFECYCLES: readonly Lifecycle[] = [
  {
    n: 1,
    series: "0x752706fF54C93C2Bd699578b31D58c459138a903",
    payoff:
      "Cerebr's circuit 16 — 18 inputs, 9 outputs. A circuit we did not write, cannot " +
      "change and have never reviewed.",
    shows:
      "That the vault will settle against a stranger's silicon. Nothing was whitelisted, " +
      "reviewed or bonded, and no permission was asked for.",
    events: [
      { block: 76_388_226, event: "series created", note: "CREATE2 from the factory" },
      { block: 76_388_237, event: "Minted + Offered", tx: "0x117ac815ff5cb99a2ae2a57d6115ef3184fd13c440fb50ccbb518d9e2261a5f3" },
      { block: 76_388_264, event: "Taken — the taker's own wallet", tx: "0xe20254ca17d209f28057ec44ffbb7f5d9dca296c126302cf1f453906cf441415" },
      { block: 76_389_267, event: "Observed", tx: "0x0b7e1f741adadebcb5433240c282f8e682693747129c0b2343f6b7d38546614c" },
      { block: 76_416_912, event: "Claimed — floor", tx: "0xdb2623c77d37651929607badc1f6d7ef9eea96296cbab7933173964c5af9dc6e" },
      { block: 76_416_930, event: "Claimed — upside", tx: "0xdbec125e557d4c5eeda58c86e35838c80046b5c0fb95e68aa46c328808b4716f" },
    ],
    settlement: [
      "BTC/USD                       $61,876",
      "w             0.001956947162426614      settledByFallback: false",
      "observedDrift              4,399 s",
      "floor      100,000,000 burned ->      195,694 paid",
      "upside     100,000,000 burned ->   99,804,305 paid",
      "                                  -----------",
      "                                   99,999,999  against 100,000,000 deposited",
      "left behind                                1  unit",
    ],
  },
  {
    n: 2,
    series: "0x865a6a7575fA788e4C591904E694a93F605e1cC6",
    payoff:
      "Circuit #2 on our own processor — the $50,000 BTC collar. Compiled here, proved on " +
      "all 16,777,216 inputs, taped out, and byte-identical on chain to the fixture in the repo.",
    shows:
      "That the weight the chain produces is the weight the compiler promised. It matched the " +
      "fork rehearsal to the last digit, before any money moved.",
    events: [
      { block: 76_424_344, event: "series created", note: "CREATE2 from the factory" },
      { block: 76_424_353, event: "Minted + Offered", tx: "0xa8317c9586ca1625ca85210872288375d31d7360beb15baaa63047340ad72725" },
      { block: 76_424_379, event: "Taken — the taker's own wallet", tx: "0x30e56bd3c233619cece9452471fda7aeedb380700380227771f3880b15292df8" },
      { block: 76_424_578, event: "Observed", tx: "0x1325bbfe822caf5b10747fe0a1353f5d5ffda93d143291bfd0e1cbd2b56f1fda" },
      { block: 76_428_197, event: "Claimed — floor", tx: "0x1f4722dba7c78fc647e09f1ae242b58e19860457cc9edbb6ae554e68901dfec4" },
      { block: 76_428_212, event: "Claimed — upside", tx: "0x51c32cd8be60228126cb5dca0f91db520a06cc667e2e4035dd765662274c3c0c" },
    ],
    settlement: [
      "BTC/USD                    $59,425.28   (5,942,528 cents; expo -2)",
      "w             0.841392754060224873      = min(5,000,000, 5,942,528) / 5,942,528",
      "observedDrift                925 s      settledByFallback: false",
      "floor      100,000,000 burned ->   84,139,275 paid",
      "upside     100,000,000 burned ->   15,860,724 paid",
      "                                  -----------",
      "                                   99,999,999  against 100,000,000 deposited",
      "left behind                                1  unit",
    ],
  },
];

/* ---- the standing offer ----------------------------------------------------------------- */

export const STANDING_OFFER = {
  series: "0xeB8A7e010E725026a0d5D51545e139213FAC8d70",
  floorClaim: "0x6fbFAd1e1C9BF1A229EB258D095d4753326e782d",
  upsideClaim: "0x00DE90F1185186143C9426cb07892f793a129046",
  createTx: "0xa157bb007fe568e028a0e5367a290c6d27b8d1d7a6383a364d5b2a0a2f2ea75b",
  openTx: "0xa4d9f1edfc1d93e185715c366c2651c688105e35e9e424bf1701c0d951ea052a",
  observeAt: "1803193377 — 21 February 2027",
  authorFeeBps: 50,
  /** The author fee is visible here and nowhere else: series 1 and 2 set it to zero. */
  fee: [
    "deposited    1,000.000000 sCOLL",
    "legs minted    995.000000           <- the 5.000000 difference went to ownerOf(circuit 2)",
  ],
} as const;

/* ---- what was tested --------------------------------------------------------------------- */

export const TEST_LAYERS = [
  {
    layer: "Exhaustive circuit proof",
    establishes: "the payoff is correct on every input, not on a sample",
    size: "16,777,216 inputs per 24-bit circuit, against TAP-02's reference implementation",
  },
  {
    layer: "Unit tests",
    establishes: "each contract's own rules, including hostile tokens and hostile callers",
    size: "17 files, 171 tests",
  },
  {
    layer: "Fork tests",
    establishes: "the real factory, real feed, real interpreter, real processors",
    size: "20 files, 176 tests, all against X Layer state",
  },
  {
    layer: "Stateful invariants",
    establishes: "10 properties survive arbitrary call sequences",
    size: "re-run for the audit at 2,000 runs × 256 depth — ~358,000 calls, zero reverts",
  },
  {
    layer: "./verify.sh",
    establishes: "every claim in the specification, re-checked against the live chain",
    size: "84 checks, 87 with --full",
  },
  {
    layer: "The front end's own script",
    establishes: "that the page works, not merely that it parses",
    size: "tools/site_check.mjs — 53 checks, including the whole take path against a recording wallet",
  },
  {
    layer: "Mainnet",
    establishes: "that it works where it cannot be mocked",
    size: "2 full lifecycles, 6 circuits, 3 series, 2 wallets",
  },
] as const;

/** Findings only mainnet could produce. The best answer to "why not just a testnet?". */
export type MainnetFinding = { finding: string; why: string; anchor?: string };

export const ONLY_MAINNET: readonly MainnetFinding[] = [
  {
    finding: "Every fork test chose an observation schedule mainnet cannot choose",
    why:
      "They warp beside a round they already know about. On mainnet the newest round was " +
      "73 minutes old and observe reverted OutsideWindow. The series needed window = 1 day.",
    anchor: "1629-every-fork-test-chose-an-observation-schedule-mainnet-cannot-choose",
  },
  {
    finding: "The interpreter computes what the compiler claims",
    why:
      "The fork proof is against TAP-02's reference implementation, which is not the deployed " +
      "evaluator. Circuit #1 answers correctly at all 11 probes on X Layer's own frozen interpreter.",
  },
  {
    finding: "createCPU returns the transistor token, not the processor",
    why: "Only visible against the real factory. Taking the return value for the processor is silent and wrong.",
  },
  {
    finding: "A composed circuit burns 0 transistors while circuitInfo reports 385",
    why: "The economic claim of the component library, measurable only where transistors are real.",
  },
  {
    finding: "The netlist on chain is byte-identical to the fixture in the repo",
    why: "Closes the chain of custody from source to settlement.",
  },
];

/* ---- vulnerabilities ---------------------------------------------------------------------- */

export const VULNS = [
  {
    severity: "Medium",
    what: "Author-fee DoS",
    detail:
      "A blocklisting collateral plus a frozen circuit-NFT holder bricked every deposit on a " +
      "series, permanently.",
    fix: "_tryPay reports a failed fee instead of reverting the deposit",
    pin: "test/unit/AuthorFee.t.sol · §16.25",
  },
  {
    severity: "Medium",
    what: "Collapsible observation path",
    detail:
      "Overlapping windows let one feed round answer several points of a declared path, so a " +
      "four-point barrier could be settled with one sample.",
    fix: "registration rule 4c: same-feed instants must be more than 2 × window apart",
    pin: "test/fork/BarrierPath.t.sol · §16.26",
  },
  {
    severity: "Medium",
    what: "Sideways-walk on challenge",
    detail:
      "A settler could improve one point of a path while worsening another, resetting the " +
      "challenge window forever and freezing all claims.",
    fix: "observedDrift is the max over sources, which a challenge must strictly reduce",
    pin: "test/unit/Drift.t.sol",
  },
  {
    severity: "Low",
    what: "Lens/vault arithmetic mismatch",
    detail: "Plain * where the vault uses Math.mulDiv, so the lens could refuse a trade the vault would accept.",
    fix: "Math.mulDiv in all three places",
    pin: "§16.28",
  },
  {
    severity: "Low",
    what: "A-1 challenge griefing",
    detail:
      "Repeated legitimate challenges hold claims shut about 25 days — 599 challenges, " +
      "598 extra hours, measured.",
    fix: "accepted and bounded: the attack costs one transaction per hour sustained, and anyone owed money ends it in one",
    pin: "test/unit/ChallengeGrief.t.sol",
  },
  {
    severity: "Low",
    what: "A-2 opener dependency",
    detail:
      "A reverting, empty-returning or dirty-returning container opener blocked every new " +
      "series, permanently, for a metadata field.",
    fix: "_containerOf staticcalls and decodes strictly. Live exposure nil — the real opener is 2,604 bytes, not a proxy, no owner",
    pin: "test/unit/OpenerDependency.t.sol",
  },
] as const;

/* ---- limits ------------------------------------------------------------------------------- */

export const LIMITS = [
  {
    limit: "The collateral on every live series is an openly mintable stand-in",
    detail:
      "WBTC has about $126 of liquidity across every Uniswap v4 pool on X Layer, and there is " +
      "0.311 NVDAx in all of them. We measured that ourselves and wrote it down rather than " +
      "hiding it. A real position would move the market.",
    status: "inherent to the chain today; sCOLL and sQUOTE are labelled as stand-ins everywhere",
  },
  {
    limit: "A mis-declared exponent settles plausibly rather than failing loudly",
    detail:
      "And the lens cannot catch it, because it sweeps the already-scaled value. The protection " +
      "is disclosure — expo is in the terms digest, hence in the series' address — not detection.",
    status: "§16.31; the fix is named and not done",
  },
  {
    limit: "A tight observation window is a bet that the feed publishes in a particular hour",
    detail:
      "Measured gaps between BTC/USD rounds run from minutes to three hours, which is what makes " +
      "a four-point barrier hard to settle in practice.",
    status: "§16.29; the real fix is the Data Streams path",
  },
  {
    limit: "StampSeries has 153 bytes of growth before SeriesDeployer exceeds EIP-170",
    detail: "The tightest contract in the repository, by a wide margin.",
    status: "watched: verify.sh prints the margin and make sizes fails the build",
  },
  {
    limit: "Latched (sequential) circuits are refused at registration",
    detail:
      "A design boundary rather than a gap: a latch buys only unbounded history, which needs " +
      "something watching the price, which is a keeper.",
    status: "deliberate — §4.5 exists to refuse one",
  },
  {
    limit: "The deployed factory is one commit behind src/",
    detail:
      "It predates A-2's fix, and verify.sh does not compare deployed bytecode to source. Not " +
      "redeployed, because the live opener's code is fixed and cannot begin reverting.",
    status: "stated in DEPLOYMENTS.md",
  },
  {
    limit: "TapeSend cannot be used on X Layer by its own specification",
    detail:
      "The DeWEB hub's implementation slot holds 0xf6b86f44…9261; TAP-10 lists " +
      "0xdCC57797…F9C6 as Current, and §13.8 says a client MUST NOT send when the hub " +
      "is not accepted. We implemented the whole path and stopped at the gate the spec sets.",
    status: "§3.23, §16.34 — not ours to fix",
  },
  {
    limit: "The DeWEB term sheet is built and not published",
    detail:
      "tools/termsheet.py publish prints three ready-to-sign commands and the rendered page's " +
      "digest already matches the chain's termsDigest. Opening the container costs 0.08 OKB and " +
      "the maker holds 0.0725.",
    status: "blocked on about 0.01 OKB, nothing else",
  },
  {
    limit: "Claims can be held shut about 25 days by repeated legitimate challenges",
    detail:
      "Each challenge that names a genuinely closer reading resets the challenge window, so a " +
      "determined party can keep claims frozen: 599 challenges bought 598 extra hours, measured. " +
      "Accepted rather than fixed, because it is bounded on both sides \u2014 the attack costs one " +
      "transaction every hour, sustained, and anyone owed money ends it in exactly one.",
    status: "accepted and bounded \u2014 pinned by test/unit/ChallengeGrief.t.sol",
  },
] as const;

/* ---- what is not done --------------------------------------------------------------------- */

export const NOT_DONE = [
  "The demo video.",
  "The TAP-02 / TAP-10 pull request — the beacon-renouncement finding is worth upstreaming.",
  "A session with real collateral, which this chain cannot currently supply.",
] as const;

/* ---- corrections -------------------------------------------------------------------------- */

/**
 * Claims this project got wrong, and how each was caught.
 *
 * This is on the site rather than buried in the specification on purpose. A
 * reader deciding whether to believe twenty claims has no way to check them all,
 * so what they are really deciding is whether the people making them would say
 * so when one turned out to be false. The full list, with the reasoning and the
 * measurements, is ARCHITECTURE.md §16 — 37 entries. These are the ones a
 * stranger can judge without reading the spec first.
 */
export const CORRECTIONS = [
  {
    claim: "TapeOut's processors are upgradeable, so a netlist's meaning is not permanent.",
    verdict: "Wrong since 22 October 2026 — and still the published position everywhere.",
    how:
      "Both circuit beacons had their ownership renounced in one deliberate transaction, and " +
      "the beacon address inside every processor proxy is a bytecode immutable rather than a " +
      "storage slot. TAP-02, TAP-10 and Cerebr's own README all still say otherwise.",
    anchor: "166-tapeouts-processors-are-upgradeable-so-a-netlists-meaning-is-not-permanent-wrong-since-22-october-2026-and-still-the-published-position-everywhere",
  },
  {
    claim: "BEM cannot be bought on X Layer.",
    verdict: "Wrong, and both measurements that said so were the same broken measurement.",
    how:
      "X Layer's RPCs cap eth_getLogs at 100 blocks and the error was being discarded as a " +
      "zero. BEM trades in a Uniswap v3 pool holding 2,734 BEM against 227 WOKB — 130 swaps " +
      "in 3,000 blocks. Two measurements agreeing is not corroboration when they share a failure mode.",
    anchor: "1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement",
  },
  {
    claim: "The lens will expose a mis-declared exponent.",
    verdict: "Wrong, it cannot, and that is worth knowing.",
    how:
      "The lens sweeps the already-scaled value, so a wrong expo produces a curve that looks " +
      "entirely reasonable. The protection is that expo sits in the terms digest and therefore " +
      "in the series' address — disclosure, not detection. Listed as a limit rather than fixed.",
    anchor: "1631-the-lens-will-expose-a-mis-declared-exponent-wrong-it-cannot-and-that-is-worth-knowing",
  },
  {
    claim: "The junior payout is the remainder, so fill rounding does not compound.",
    verdict: "Wrong twice, and the wrong version was sitting in src/.",
    how:
      "The two legs are burned by different people at different times, so neither payout can be " +
      "the other's remainder and both floor independently. That is where the one unit of dust " +
      "comes from — it is the predicted bound, not a leak.",
    anchor: "1627-the-junior-payout-is-the-remainder-and-fill-rounding-does-not-compound-wrong-twice",
  },
  {
    claim: "The barrier needs nLatch = 1.",
    verdict: "Wrong, and it was hiding a worse problem.",
    how:
      "An instrument's observation dates are terms, and over a finite set of named moments " +
      '"has the price ever touched B" is a pure function of the readings at those moments. The ' +
      "barrier is combinational. Chasing the latch surfaced the collapsible-path bug above.",
    anchor: "1624-the-barrier-needs-nlatch--1-wrong-and-it-was-hiding-a-worse-problem",
  },
  {
    claim: "First commit 2026-11-14.",
    verdict: "Wrong, and it was in the line judges were most likely to check.",
    how:
      "The repository's first commit is 2026-11-19. The 11-14 was carried over from a previous " +
      "project, then translated into Chinese and carried a second time. git log --reverse is the " +
      "first command anybody runs when auditing originality.",
    anchor: "1635-first-commit-2026-11-14-wrong-and-it-was-in-the-line-judges-were-most-likely-to-check",
  },
  {
    claim: "The page that moves money was correct because it parsed.",
    verdict: "Four defects a syntax check could not see.",
    how:
      "A stale quote built a doomed transaction; BigInt() on a typed leg count accepted 0x2 and " +
      "leaked V8's internal error text; a guard clobbered the Connected label; and " +
      "toLocaleString made a money readout depend on the reader's locale. Found by driving the " +
      "page's own JavaScript with a wallet that records calldata instead of signing it.",
    anchor: "1636-the-page-that-moved-money-had-four-defects-a-syntax-check-could-not-see",
  },
  {
    claim: "A notification tool is harmless if it only reports.",
    verdict: "It would have told a stranger their instrument had settled when it had not.",
    how:
      "tapesend.py built the settlement text for an open series. It was harmless only because " +
      "TAP-10 §13.8 refused the send for an unrelated reason — an accident doing the " +
      "work of a check. A refusal that comes from somebody else's gate is not a correctness argument.",
    anchor: "1637-a-tool-that-would-have-told-a-stranger-their-instrument-had-settled-when-it-had-not",
  },
] as const;

/** How many corrections ARCHITECTURE.md §16 actually holds. */
export const CORRECTION_COUNT = 37;
