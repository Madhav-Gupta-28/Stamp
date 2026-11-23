/**
 * The diagrams for /how.
 *
 * Inline SVG, not <img src="….svg">. An SVG loaded through an <img> is its own
 * document: it cannot see this page's CSS custom properties, and `currentColor`
 * inside it resolves to black regardless of the theme. Inline, every figure
 * below picks up `--ink`, `--accent` and the rest, so it is legible in both
 * themes without a second copy of the artwork.
 *
 * They are drawn to show the mechanism rather than to decorate the text. Where a
 * figure carries a number, the number is real and appears elsewhere on the site.
 */

const ink = "var(--ink)";
const muted = "var(--muted)";
const accent = "var(--accent)";
const rule = "var(--rule-2)";
const soft = "var(--accent-soft)";
const good = "var(--good)";
const bad = "var(--crit)";

const mono = { fontFamily: "var(--mono)", fontSize: 11, fill: muted } as const;
const label = { fontFamily: "var(--mono)", fontSize: 12, fill: ink } as const;
const big = { fontFamily: "var(--mono)", fontSize: 14, fill: ink, fontWeight: 600 } as const;

function Box({
  x, y, w, h, fill, stroke,
}: { x: number; y: number; w: number; h: number; fill?: string; stroke?: string }) {
  return (
    <rect x={x} y={y} width={w} height={h} rx={6} fill={fill ?? "none"}
          stroke={stroke ?? rule} strokeWidth={1.2} />
  );
}

function Arrow({ x1, y1, x2, y2, dash }: { x1: number; y1: number; x2: number; y2: number; dash?: boolean }) {
  return (
    <>
      <line x1={x1} y1={y1} x2={x2} y2={y2} stroke={muted} strokeWidth={1.4}
            strokeDasharray={dash ? "4 3" : undefined} />
      <polygon points={`${x2},${y2} ${x2 - 6},${y2 - 3.5} ${x2 - 6},${y2 + 3.5}`} fill={muted} />
    </>
  );
}

/* ── 1. A payoff is a circuit ────────────────────────────────────────────────────────────── */

export function Chip() {
  return (
    <svg viewBox="0 0 860 220" role="img"
         aria-label="A netlist NFT is read by TapeOut's interpreter, which returns one number">
      <Box x={20} y={54} w={190} h={112} fill="var(--card)" />
      <text x={115} y={46} textAnchor="middle" style={mono}>the netlist, an NFT</text>
      <text x={115} y={88} textAnchor="middle" style={big}>784 bytes</text>
      <text x={115} y={110} textAnchor="middle" style={mono}>112 gates</text>
      <text x={115} y={130} textAnchor="middle" style={mono}>24 in · 24 out</text>
      <text x={115} y={150} textAnchor="middle" style={{ ...mono, fill: good }}>0 latches</text>

      <Arrow x1={216} y1={110} x2={290} y2={110} />
      <text x={253} y={100} textAnchor="middle" style={mono}>eval</text>

      <Box x={296} y={54} w={210} h={112} fill={soft} stroke={accent} />
      <text x={401} y={46} textAnchor="middle" style={mono}>TapeOut&rsquo;s interpreter</text>
      <text x={401} y={94} textAnchor="middle" style={big}>no clock</text>
      <text x={401} y={116} textAnchor="middle" style={big}>no caller</text>
      <text x={401} y={138} textAnchor="middle" style={big}>no storage</text>
      <text x={401} y={158} textAnchor="middle" style={{ ...mono, fill: accent }}>owner: 0x0</text>

      <Arrow x1={512} y1={110} x2={586} y2={110} />

      <Box x={592} y={78} w={248} h={64} fill="var(--card)" />
      <text x={716} y={70} textAnchor="middle" style={mono}>one number</text>
      <text x={716} y={118} textAnchor="middle" style={big}>numerator</text>

      <text x={20} y={200} style={mono}>
        A netlist has no opcode that could read the time, see who is asking, or remember anything.
      </text>
      <text x={20} y={214} style={mono}>
        Given the same reading it returns the same number, for everyone, forever.
      </text>
    </svg>
  );
}

/* ── 2. The conservation envelope ────────────────────────────────────────────────────────── */

export function Envelope() {
  return (
    <svg viewBox="0 0 860 300" role="img"
         aria-label="The vault clamps whatever the circuit returns, so the only thing it can choose is a split">
      <text x={20} y={26} style={mono}>whatever the circuit returns…</text>

      {[
        { v: "a sane number", x: 20 },
        { v: "a huge number", x: 180 },
        { v: "zero", x: 340 },
        { v: "garbage", x: 460 },
      ].map((c) => (
        <g key={c.v}>
          <Box x={c.x} y={38} w={c.v === "garbage" ? 110 : c.v === "zero" ? 100 : 140} h={34} fill="var(--card)" />
          <text x={c.x + 12} y={60} style={label}>{c.v}</text>
        </g>
      ))}

      <Arrow x1={300} y1={88} x2={300} y2={120} />

      <Box x={150} y={126} w={560} h={66} fill={soft} stroke={accent} />
      <text x={430} y={152} textAnchor="middle"
            style={{ fontFamily: "var(--mono)", fontSize: 17, fill: accent, fontWeight: 600 }}>
        w = min(num, den) × 1e18 / den
      </text>
      <text x={430} y={176} textAnchor="middle" style={mono}>
        the vault&rsquo;s arithmetic, outside the circuit
      </text>

      <Arrow x1={300} y1={198} x2={300} y2={228} />

      <Box x={150} y={234} w={270} h={40} fill="var(--card)" stroke={good} />
      <text x={285} y={259} textAnchor="middle" style={{ ...big, fill: good }}>
        0 ≤ w ≤ 1e18, always
      </text>

      <Box x={440} y={234} w={270} h={40} fill="var(--card)" />
      <text x={575} y={259} textAnchor="middle" style={label}>
        floor gets w · amount, upside the rest
      </text>

      <text x={20} y={292} style={mono}>
        So conservation is arithmetic the vault does, not a property the circuit is trusted to have.
      </text>
    </svg>
  );
}

/* ── 3. The interpreter is frozen ────────────────────────────────────────────────────────── */

export function Frozen() {
  return (
    <svg viewBox="0 0 860 240" role="img"
         aria-label="The beacon address is a bytecode immutable and the beacon has no owner">
      <Box x={20} y={70} w={200} h={90} fill="var(--card)" />
      <text x={120} y={62} textAnchor="middle" style={mono}>processor proxy</text>
      <text x={120} y={104} textAnchor="middle" style={label}>CPU #436</text>
      <text x={120} y={128} textAnchor="middle" style={{ ...mono, fill: good }}>beacon is an</text>
      <text x={120} y={144} textAnchor="middle" style={{ ...mono, fill: good }}>immutable, not a slot</text>

      <Arrow x1={226} y1={115} x2={300} y2={115} />

      <Box x={306} y={70} w={210} h={90} fill={soft} stroke={accent} />
      <text x={411} y={62} textAnchor="middle" style={mono}>the circuit beacon</text>
      <text x={411} y={104} textAnchor="middle" style={label}>owner()</text>
      <text x={411} y={132} textAnchor="middle" style={{ ...big, fill: good }}>0x000…000</text>

      <Arrow x1={522} y1={115} x2={596} y2={115} />

      <Box x={602} y={70} w={238} h={90} fill="var(--card)" />
      <text x={721} y={62} textAnchor="middle" style={mono}>the interpreter</text>
      <text x={721} y={110} textAnchor="middle" style={label}>the same one for all</text>
      <text x={721} y={134} textAnchor="middle" style={big}>437 processors</text>

      {/* the thing that cannot happen */}
      <line x1={411} y1={168} x2={411} y2={196} stroke={bad} strokeWidth={1.4} strokeDasharray="4 3" />
      <text x={425} y={190} style={{ ...mono, fill: bad }}>upgradeTo(…) — there is nobody left who could call it</text>

      <text x={20} y={224} style={mono}>
        Renounced on 22 October 2026. TAP-02, TAP-10 and Cerebr&rsquo;s own README still say otherwise.
      </text>
    </svg>
  );
}

/* ── 4. The settlement schedule ──────────────────────────────────────────────────────────── */

export function Schedule() {
  const y = 110;
  return (
    <svg viewBox="0 0 860 240" role="img"
         aria-label="The observation instant, its window, the challenge period and the fallback">
      <line x1={40} y1={y} x2={820} y2={y} stroke={ink} strokeWidth={1.2} />

      {/* the window */}
      <rect x={250} y={y - 26} width={160} height={52} rx={4} fill={soft} />
      <line x1={330} y1={y - 36} x2={330} y2={y + 36} stroke={accent} strokeWidth={2} />
      <text x={330} y={y - 44} textAnchor="middle" style={{ ...label, fill: accent }}>observeAt</text>
      <text x={330} y={y + 52} textAnchor="middle" style={mono}>± window — a two-sided bound</text>

      {/* who acts */}
      <circle cx={300} cy={y} r={4} fill={ink} />
      <text x={300} y={y - 12} textAnchor="middle" style={mono}>a round</text>

      <text x={60} y={y - 14} style={mono}>anyone may settle</text>
      <text x={60} y={y + 20} style={mono}>nobody has to</text>

      {/* challenge */}
      <rect x={410} y={y - 16} width={180} height={32} rx={4} fill="var(--card)" stroke={rule} />
      <text x={500} y={y + 5} textAnchor="middle" style={label}>challenge</text>
      <text x={500} y={y + 46} textAnchor="middle" style={mono}>a closer reading wins</text>

      {/* fallback */}
      <rect x={640} y={y - 16} width={180} height={32} rx={4} fill="var(--card)" stroke={rule} />
      <text x={730} y={y + 5} textAnchor="middle" style={label}>fallback</text>
      <text x={730} y={y + 46} textAnchor="middle" style={mono}>a weight named in the terms</text>

      <text x={40} y={196} style={mono}>
        No keeper, and nothing watching a price. The dates are terms, so settling is something
      </text>
      <text x={40} y={212} style={mono}>
        anybody can do once — and if nobody ever does, the fallback weight was agreed in advance.
      </text>
    </svg>
  );
}

/* ── 5. A barrier needs no latch ─────────────────────────────────────────────────────────── */

export function Barrier() {
  const pts = [
    { t: 90, p: 62871 },
    { t: 290, p: 63210 },
    { t: 490, p: 62891 },
    { t: 690, p: 62532 },
  ];
  const lo = 62300;
  const hi = 63400;
  const py = (p: number) => 170 - ((p - lo) / (hi - lo)) * 110;
  const bar = 63100;

  return (
    <svg viewBox="0 0 860 250" role="img"
         aria-label="Four named instants on a real BTC path, with a barrier between two of them">
      <line x1={40} y1={180} x2={820} y2={180} stroke={ink} strokeWidth={1.2} />

      {/* the barrier */}
      <line x1={40} y1={py(bar)} x2={820} y2={py(bar)} stroke={bad} strokeWidth={1.4} strokeDasharray="5 4" />
      <text x={820} y={py(bar) - 7} textAnchor="end" style={{ ...mono, fill: bad }}>barrier B</text>

      <polyline points={pts.map((q) => `${q.t},${py(q.p)}`).join(" ")} fill="none"
                stroke={accent} strokeWidth={1.6} strokeDasharray="3 3" />

      {pts.map((q, i) => (
        <g key={i}>
          <line x1={q.t} y1={py(q.p)} x2={q.t} y2={180} stroke={rule} strokeWidth={1} />
          <circle cx={q.t} cy={py(q.p)} r={5} fill={q.p > bar ? bad : accent} />
          <text x={q.t} y={py(q.p) - 13} textAnchor="middle" style={mono}>
            ${q.p.toLocaleString("en-US")}
          </text>
          <text x={q.t} y={198} textAnchor="middle" style={mono}>t{i + 1}</text>
        </g>
      ))}

      <text x={40} y={34} style={mono}>
        &ldquo;Has the price ever touched B?&rdquo; looks like a question only something watching could answer.
      </text>
      <text x={40} y={226} style={mono}>
        But the instants are <tspan style={{ fill: ink, fontWeight: 600 }}>terms</tspan>. Over four
        named moments it is a pure function of four readings — so the circuit is
      </text>
      <text x={40} y={242} style={mono}>
        combinational, one transaction settles it, and no keeper is needed. This is a real path:
        t2 knocked it out.
      </text>
    </svg>
  );
}

/* ── 6. Two people, not a pool ───────────────────────────────────────────────────────────── */

export function Trade() {
  return (
    <svg viewBox="0 0 860 230" role="img"
         aria-label="A maker deposits and names a price; a taker pays it; each holds the leg they chose">
      <Box x={20} y={60} w={200} h={100} fill="var(--card)" />
      <text x={120} y={52} textAnchor="middle" style={mono}>the maker</text>
      <text x={120} y={92} textAnchor="middle" style={label}>deposits collateral</text>
      <text x={120} y={114} textAnchor="middle" style={label}>names an ask</text>
      <text x={120} y={140} textAnchor="middle" style={{ ...mono, fill: accent }}>keeps the floor</text>

      <Arrow x1={226} y1={110} x2={316} y2={110} />
      <text x={271} y={100} textAnchor="middle" style={mono}>open</text>

      <Box x={322} y={46} w={216} h={128} fill={soft} stroke={accent} />
      <text x={430} y={38} textAnchor="middle" style={mono}>the vault</text>
      <text x={430} y={80} textAnchor="middle" style={label}>one deposit</text>
      <text x={430} y={104} textAnchor="middle" style={big}>two claims</text>
      <text x={430} y={128} textAnchor="middle" style={mono}>split by the circuit</text>
      <text x={430} y={152} textAnchor="middle" style={{ ...mono, fill: accent }}>no pool · no AMM</text>

      <Arrow x1={638} y1={110} x2={548} y2={110} />
      <text x={593} y={100} textAnchor="middle" style={mono}>take</text>

      <Box x={644} y={60} w={196} h={100} fill="var(--card)" />
      <text x={742} y={52} textAnchor="middle" style={mono}>the taker</text>
      <text x={742} y={92} textAnchor="middle" style={label}>pays the ask</text>
      <text x={742} y={114} textAnchor="middle" style={label}>reads the terms first</text>
      <text x={742} y={140} textAnchor="middle" style={{ ...mono, fill: accent }}>keeps the upside</text>

      <text x={20} y={212} style={mono}>
        Two people who disagree about a price — not a liquidity assumption. There is 0.311 NVDAx
        across every Uniswap v4 pool on this chain; we measured it.
      </text>
    </svg>
  );
}

/* ── 7. The author gets paid ─────────────────────────────────────────────────────────────── */

export function Fee() {
  return (
    <svg viewBox="0 0 860 200" role="img"
         aria-label="A deposit pays a capped author fee to whoever holds the circuit's NFT">
      <Box x={20} y={52} w={190} h={76} fill="var(--card)" />
      <text x={115} y={44} textAnchor="middle" style={mono}>a deposit</text>
      <text x={115} y={94} textAnchor="middle" style={big}>1,000.000000</text>

      <Arrow x1={216} y1={90} x2={296} y2={90} />

      <Box x={302} y={52} w={210} h={76} fill={soft} stroke={accent} />
      <text x={407} y={44} textAnchor="middle" style={mono}>authorFeeBps ≤ 50</text>
      <text x={407} y={86} textAnchor="middle" style={big}>0.50% ceiling</text>
      <text x={407} y={110} textAnchor="middle" style={{ ...mono, fill: accent }}>in the terms digest</text>

      <Arrow x1={518} y1={74} x2={598} y2={56} />
      <Arrow x1={518} y1={106} x2={598} y2={124} />

      <Box x={604} y={30} w={236} h={48} fill="var(--card)" />
      <text x={722} y={60} textAnchor="middle" style={label}>995.000000 minted as legs</text>

      <Box x={604} y={100} w={236} h={48} fill="var(--card)" stroke={good} />
      <text x={722} y={122} textAnchor="middle" style={{ ...label, fill: good }}>5.000000 to the author</text>
      <text x={722} y={140} textAnchor="middle" style={mono}>ownerOf(circuitId)</text>

      <text x={20} y={178} style={mono}>
        Not discretionary, not upgradeable, not ours to redirect — it is in the terms, so it is in
        the series&rsquo; address. Stamp itself takes nothing.
      </text>
      <text x={20} y={194} style={mono}>
        Running on mainnet right now. On this series we hold circuit 2, so the fee returns to us;
        stated plainly.
      </text>
    </svg>
  );
}
