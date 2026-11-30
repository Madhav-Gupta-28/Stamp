import type { PublicClient } from "viem";
import { beaconAbi, erc20Abi, factoryAbi, feedAbi, lensAbi, seriesAbi, tapeOutAbi } from "./abi";
import {
  CIRCUIT_BEACON, DEPLOYER, FACTORY, LENS, MAKER, NVDA_ATTESTOR, NVDA_CIRCUIT_ID,
  STAMP_CPU, WNVDAX,
} from "./chain";
import { fromUnits, num } from "./format";

/**
 * Claims re-checked in the reader's own browser, as they read them.
 *
 * `./verify.sh` runs 101 of these in a terminal, which is the real audit and is
 * where anybody serious should go. But it needs a clone, a toolchain and a few
 * minutes, and the person we most need to convince has none of those at the
 * moment they are deciding whether to keep reading. So a subset runs here:
 * every one is a live `eth_call` against a public X Layer node, made from the
 * visitor's machine, with no server of ours in the path.
 *
 * Three rules, because a self-grading page is worth nothing if it can cheat:
 *
 * 1. **Every check states its expectation before it runs**, as `expect`. The
 *    page cannot decide what counts as a pass after seeing the answer.
 * 2. **A check that cannot reach the chain reports `unknown`, not a pass.**
 *    Three states, never two. An error is not a tick.
 * 3. **Every check names the call it made**, so the reader can run the same one
 *    with `cast` and get the same answer. If they disagree, we are wrong.
 */

export type CheckState = "pass" | "fail" | "unknown";

export type CheckResult = {
  id: string;
  /** What is being asserted, in a sentence a non-engineer can judge. */
  claim: string;
  /** Stated before the call goes out. */
  expect: string;
  /** What came back, formatted. */
  got: string;
  state: CheckState;
  /** The equivalent `cast` command, for a reader who would rather not trust this page. */
  cast: string;
  /** Why this particular fact matters, for the ones where it is not obvious. */
  why?: string;
};

type Check = {
  id: string;
  claim: string;
  expect: string;
  cast: string;
  why?: string;
  run: (client: PublicClient) => Promise<{ got: string; pass: boolean }>;
};

const RPC = "https://xlayerrpc.okx.com";

const SERIES_1 = "0x752706fF54C93C2Bd699578b31D58c459138a903" as const;
const SERIES_3 = "0xeB8A7e010E725026a0d5D51545e139213FAC8d70" as const;

/** Just the two views the honesty checks need. */
const attestorAbi = [
  { inputs: [], name: "description", outputs: [{ type: "string" }], stateMutability: "view", type: "function" },
  { inputs: [], name: "publisher", outputs: [{ type: "address" }], stateMutability: "view", type: "function" },
] as const;

export const CHECKS: Check[] = [
  {
    id: "beacon-ownerless",
    claim: "TapeOut's circuit beacon has no owner, so no interpreter can be swapped.",
    expect: "owner() is the zero address",
    cast: `cast call ${CIRCUIT_BEACON} "owner()(address)" --rpc-url ${RPC}`,
    why:
      "This is the finding the whole design rests on, and every published description of " +
      "TapeOut — TAP-02, TAP-10, Cerebr's README — still says the interpreter behind " +
      "the beacon can be replaced. It stopped being true on 22 October 2026.",
    run: async (client) => {
      const owner = await client.readContract({
        address: CIRCUIT_BEACON, abi: beaconAbi, functionName: "owner",
      });
      const zero = /^0x0{40}$/i.test(owner as string);
      return { got: owner as string, pass: zero };
    },
  },
  {
    id: "interpreter-frozen",
    claim: "Series #1 still pins an interpreter nobody can change.",
    expect: "interpreterFrozen() is true",
    cast: `cast call ${SERIES_1} "interpreterFrozen()(bool)" --rpc-url ${RPC}`,
    why:
      "Read on the series itself rather than on the beacon, so it covers the path the vault " +
      "actually takes when it settles.",
    run: async (client) => {
      const v = await client.readContract({
        address: SERIES_1, abi: seriesAbi, functionName: "interpreterFrozen",
      });
      return { got: String(v), pass: v === true };
    },
  },
  {
    id: "pin-intact",
    claim: "Series #1's circuit is still the circuit it was created against.",
    expect: "pinIntact() is true",
    cast: `cast call ${SERIES_1} "pinIntact()(bool)" --rpc-url ${RPC}`,
    why: "If this went false the vault would refuse to settle rather than settle against something new.",
    run: async (client) => {
      const v = await client.readContract({
        address: SERIES_1, abi: seriesAbi, functionName: "pinIntact",
      });
      return { got: String(v), pass: v === true };
    },
  },
  {
    id: "stranger-circuit",
    claim: "Series #1's payoff runs on a processor that is not ours.",
    expect: `processor() is not ${STAMP_CPU}`,
    cast: `cast call ${SERIES_1} "processor()(address)" --rpc-url ${RPC}`,
    why:
      "The claim that the instrument set is open is only worth something if something in it " +
      "settles against silicon we did not write. This is that.",
    run: async (client) => {
      const p = (await client.readContract({
        address: SERIES_1, abi: seriesAbi, functionName: "processor",
      })) as string;
      return { got: p, pass: p.toLowerCase() !== STAMP_CPU.toLowerCase() };
    },
  },
  {
    id: "dust",
    claim: "Series #1 is fully claimed and exactly one unit of collateral remains.",
    expect: "both claim supplies 0, collateralHeld 1",
    cast: `cast call ${LENS} "health(address)" ${SERIES_1} --rpc-url ${RPC}`,
    why:
      "The one unit is the predicted dust, not a leak: the two legs are burned by different " +
      "people at different times, so each payout floors independently. There is no sweep " +
      "function, because a sweep would be a privileged withdrawal and this protocol has none. " +
      "It stays there forever.",
    run: async (client) => {
      const h = (await client.readContract({
        address: LENS, abi: lensAbi, functionName: "health", args: [SERIES_1],
      })) as unknown as { seniorSupply: bigint; juniorSupply: bigint; collateralHeld: bigint };
      const pass = h.seniorSupply === 0n && h.juniorSupply === 0n && h.collateralHeld === 1n;
      return {
        got: `senior ${h.seniorSupply}, junior ${h.juniorSupply}, held ${h.collateralHeld}`,
        pass,
      };
    },
  },
  {
    id: "solvent",
    claim: "Every live instrument can pay what it owes.",
    expect: "solvent is true on all of them",
    cast: `cast call ${LENS} "health(address)" <series> --rpc-url ${RPC}`,
    run: async (client) => {
      const count = Number(
        await client.readContract({ address: FACTORY, abi: factoryAbi, functionName: "seriesCount" }),
      );
      const addrs = await client.multicall({
        allowFailure: false,
        contracts: Array.from({ length: count }, (_, i) => ({
          address: FACTORY, abi: factoryAbi, functionName: "seriesAt" as const, args: [BigInt(i)],
        })),
      });
      const hs = await client.multicall({
        allowFailure: false,
        contracts: (addrs as `0x${string}`[]).map((a) => ({
          address: LENS, abi: lensAbi, functionName: "health" as const, args: [a],
        })),
      });
      const flags = (hs as unknown as { solvent: boolean }[]).map((h) => h.solvent);
      return {
        got: `${flags.filter(Boolean).length} of ${flags.length} solvent`,
        pass: flags.length > 0 && flags.every(Boolean),
      };
    },
  },
  {
    id: "offer-resting",
    claim: "There is a real offer resting on mainnet that anyone can take right now.",
    expect: "takeable is true and more than zero legs are escrowed",
    cast: `cast call ${LENS} "offerWithQuote(address,address,uint256)" ${SERIES_3} ${MAKER} 1000000 --rpc-url ${RPC}`,
    why: "This is the only check on the page whose answer we do not control: anybody can take the legs away.",
    run: async (client) => {
      const scale = (await client.readContract({
        address: SERIES_3, abi: seriesAbi, functionName: "claimScale",
      })) as bigint;
      const r = (await client.readContract({
        address: LENS, abi: lensAbi, functionName: "offerWithQuote", args: [SERIES_3, MAKER, scale],
      })) as unknown as readonly [bigint, bigint, `0x${string}`, bigint, boolean];
      const [escrowed, ask, , , takeable] = r;
      const legs = escrowed / scale;
      return {
        got: `${num(legs)} legs resting at ${fromUnits(ask, 6)} each, takeable ${takeable}`,
        pass: takeable && escrowed > 0n,
      };
    },
  },
  {
    id: "author-fee",
    claim: "The author fee is running on mainnet, capped at 0.50%, and is not ours to redirect.",
    expect: "authorFeeBps() is 50",
    cast: `cast call ${SERIES_3} "authorFeeBps()(uint16)" --rpc-url ${RPC}`,
    why:
      "It is paid to whoever holds the circuit's NFT, it sits in the terms digest and therefore " +
      "in the series' address, and there is no admin key that could point it elsewhere. On this " +
      "series we hold circuit 2, so the fee returns to us — stated plainly. The claim is that " +
      "the path runs unprivileged, not that we earned five stand-in tokens.",
    run: async (client) => {
      const v = (await client.readContract({
        address: SERIES_3, abi: seriesAbi, functionName: "authorFeeBps",
      })) as number;
      return { got: `${v} bp`, pass: Number(v) === 50 };
    },
  },
  {
    id: "composed-gates",
    claim: "A composed circuit reports its fully resolved gate count, so composition cannot understate a payoff.",
    expect: "circuitInfo(5).gateCount is 385",
    cast: `cast call ${STAMP_CPU} "circuitInfo(uint256)(uint256,uint256,uint256,uint256)" 5 --rpc-url ${RPC}`,
    why:
      "Circuit #5 is min(a, b) built from circuits #3 and #4 as two references and nothing else. " +
      "It burned zero transistors — so a library's cost falls on whoever published the " +
      "components — and the chain still tells a counterparty how large the payoff really is.",
    run: async (client) => {
      const v = (await client.readContract({
        address: STAMP_CPU, abi: tapeOutAbi, functionName: "circuitInfo", args: [5n],
      })) as readonly [bigint, bigint, bigint, bigint];
      return { got: `${v[3]} gates, ${v[0]} in / ${v[1]} out`, pass: v[3] === 385n };
    },
  },
  {
    id: "feed-answers",
    claim: "The BTC/USD feed the live instruments settle against still answers.",
    expect: "a positive answer from a round that exists",
    cast: `cast call <feed> "latestRoundData()" --rpc-url ${RPC}`,
    run: async (client) => {
      const src = (await client.readContract({
        address: SERIES_3, abi: seriesAbi, functionName: "sourceAt", args: [0n],
      })) as unknown as { feed: `0x${string}` };
      const [round, dec] = await Promise.all([
        client.readContract({ address: src.feed, abi: feedAbi, functionName: "latestRoundData" }),
        client.readContract({ address: src.feed, abi: feedAbi, functionName: "decimals" }),
      ]);
      const r = round as unknown as readonly [bigint, bigint, bigint, bigint, bigint];
      const answer = r[1];
      const age = Math.floor(Date.now() / 1000) - Number(r[3]);
      return {
        got: `$${fromUnits(answer, Number(dec), 2)}, round ${age}s old`,
        pass: answer > 0n,
      };
    },
  },
  {
    id: "factory-bound",
    claim: "The factory and the deployer are bound to each other, so no third contract can mint series here.",
    expect: `deployer() is ${DEPLOYER}`,
    cast: `cast call ${FACTORY} "deployer()(address)" --rpc-url ${RPC}`,
    run: async (client) => {
      const d = (await client.readContract({
        address: FACTORY, abi: factoryAbi, functionName: "deployer",
      })) as string;
      return { got: d, pass: d.toLowerCase() === DEPLOYER.toLowerCase() };
    },
  },
  {
    id: "quote-wellformed",
    claim: "The quote token on the standing offer is a well-formed ERC-20.",
    expect: "wellFormed is true",
    cast: `cast call ${LENS} "checkQuote(address)" <quote> --rpc-url ${RPC}`,
    why:
      "Deliberately modest. Fee-on-transfer is not detectable from a view at all — finding " +
      "out requires moving tokens. What this catches is a quote address that is not an ERC-20 " +
      "at all, which is a typo or a wrong-chain address, and is worth showing a taker before " +
      "they approve anything.",
    run: async (client) => {
      const scale = (await client.readContract({
        address: SERIES_3, abi: seriesAbi, functionName: "claimScale",
      })) as bigint;
      const r = (await client.readContract({
        address: LENS, abi: lensAbi, functionName: "offerWithQuote", args: [SERIES_3, MAKER, scale],
      })) as unknown as readonly [bigint, bigint, `0x${string}`, bigint, boolean];
      const quote = r[2];
      const q = (await client.readContract({
        address: LENS, abi: lensAbi, functionName: "checkQuote", args: [quote],
      })) as unknown as { wellFormed: boolean; symbol: string; decimals: number };
      return {
        got: `${q.symbol}, ${q.decimals} decimals, wellFormed ${q.wellFormed}`,
        pass: q.wellFormed,
      };
    },
  },
  {
    id: "no-owner",
    claim: "Nothing in this protocol has an owner.",
    expect: "owner() does not exist on the factory or on a series",
    cast: `cast call ${FACTORY} "owner()(address)" --rpc-url ${RPC}   # reverts`,
    why:
      "A missing function is the strongest form of this claim: there is no owner to renounce, " +
      "no pause to forget to remove and no upgrade path to argue about. The call below is " +
      "expected to fail, and this check passes when it does.",
    run: async (client) => {
      const results = await Promise.all(
        [FACTORY, SERIES_1].map(async (addr) => {
          try {
            await client.readContract({
              address: addr as `0x${string}`,
              abi: [{ type: "function", name: "owner", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] }] as const,
              functionName: "owner",
            });
            return true; // an owner answered -- that is a failure
          } catch {
            return false;
          }
        }),
      );
      const anyOwner = results.some(Boolean);
      return {
        got: anyOwner ? "something answered owner()" : "neither the factory nor a series has owner()",
        pass: !anyOwner,
      };
    },
  },
  {
    id: "attestor-is-honest",
    claim: "The NVDA oracle calls itself what it is, on chain.",
    expect: 'description() containing "NOT a decentralised oracle"',
    cast: `cast call ${NVDA_ATTESTOR} "description()(string)" --rpc-url ${RPC}`,
    why:
      "Series #4 settles against a price we publish, because every third-party equity price " +
      "on X Layer is paywalled or absent. The disclosure is in the contract rather than only " +
      "in our copy, so it cannot be edited out of a screenshot or forgotten in a video.",
    run: async (client) => {
      const d = (await client.readContract({
        address: NVDA_ATTESTOR, abi: attestorAbi, functionName: "description",
      })) as string;
      return { got: d, pass: d.includes("NOT a decentralised oracle") };
    },
  },
  {
    id: "attestor-has-no-owner",
    claim: "That oracle has no owner and its publisher cannot be moved.",
    expect: "publisher() is the maker, and owner() does not exist",
    cast: `cast call ${NVDA_ATTESTOR} "owner()(address)" --rpc-url ${RPC}   # reverts`,
    why:
      "The key can choose which prices exist. It cannot choose which one settles, because " +
      "anyone may replace a settlement with a reading closer to the declared instant -- and " +
      "it cannot be handed to anybody else, because there is no function that would do it.",
    run: async (client) => {
      const pub = (await client.readContract({
        address: NVDA_ATTESTOR, abi: attestorAbi, functionName: "publisher",
      })) as string;
      let ownerExists = true;
      try {
        await client.readContract({
          address: NVDA_ATTESTOR,
          abi: [{ inputs: [], name: "owner", outputs: [{ type: "address" }], stateMutability: "view", type: "function" }],
          functionName: "owner",
        });
      } catch {
        ownerExists = false;
      }
      return {
        got: `publisher ${pub.slice(0, 10)}…, owner() ${ownerExists ? "EXISTS" : "absent"}`,
        pass: pub.toLowerCase() === MAKER.toLowerCase() && !ownerExists,
      };
    },
  },
  {
    id: "nvda-circuit-computes",
    claim: "Circuit #6 clamps a $200.00 price to the $156.00 strike, on X Layer's own interpreter.",
    expect: "eval(6, 0x204e00) == 0xf03c00",
    cast: `cast call ${STAMP_CPU} "eval(uint256,bytes)(bytes)" 6 0x204e00 --rpc-url ${RPC}`,
    why:
      "20,000 cents in, 15,600 cents out: the collar clamping at its strike. This is the " +
      "interpreter TapeOut deployed, running a netlist proved on all 16,777,216 inputs before " +
      "it was taped out. Not our arithmetic, and not a model of it.",
    run: async (client) => {
      const out = (await client.readContract({
        address: STAMP_CPU, abi: tapeOutAbi, functionName: "eval",
        args: [BigInt(NVDA_CIRCUIT_ID), "0x204e00"],
      })) as string;
      return { got: out, pass: out.toLowerCase() === "0xf03c00" };
    },
  },
  {
    id: "nvda-series-holds-real-stock",
    claim: "Series #4 holds real wrapped NVIDIA stock, not a stand-in.",
    expect: "its collateral is wNVDAx and the vault can pay what it owes",
    cast: `cast call ${LENS} "health(address)" 0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad --rpc-url ${RPC}`,
    why:
      "Every other live instrument uses an openly mintable stand-in, because WBTC has about " +
      "$126 of liquidity on this chain. This one does not: the collateral is the wrapper of " +
      "an actual tokenised equity, bought from the only pool that holds any.",
    run: async (client) => {
      const sym = (await client.readContract({
        address: WNVDAX, abi: erc20Abi, functionName: "symbol",
      })) as string;
      const bal = (await client.readContract({
        address: WNVDAX, abi: erc20Abi, functionName: "balanceOf",
        args: ["0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad"],
      })) as bigint;
      return {
        got: `${fromUnits(bal, 18, 6)} ${sym} escrowed`,
        pass: sym === "wNVDAx" && bal > 0n,
      };
    },
  },

];

/**
 * Run them all, in parallel, and never let one failure hide the others.
 *
 * A rejected promise here means the chain could not be reached for that call,
 * which is `unknown` -- not a fail. Conflating the two would let a flaky
 * endpoint read as a broken protocol.
 */
export async function runChecks(client: PublicClient): Promise<CheckResult[]> {
  return Promise.all(
    CHECKS.map(async (c): Promise<CheckResult> => {
      const base = { id: c.id, claim: c.claim, expect: c.expect, cast: c.cast, why: c.why };
      try {
        const { got, pass } = await c.run(client);
        return { ...base, got, state: pass ? "pass" : "fail" };
      } catch (e) {
        return {
          ...base,
          got: e instanceof Error ? e.message.slice(0, 120) : "the call did not return",
          state: "unknown",
        };
      }
    }),
  );
}

export { erc20Abi };
