"use client";

import { useState } from "react";
import { WagmiProvider, createConfig, fallback, http } from "wagmi";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { xLayer, RPCS } from "@/lib/chain";

/**
 * Wallets are discovered through EIP-6963, not declared.
 *
 * Importing wagmi's connectors barrel to get `injected()` pulls in the Coinbase
 * account SDK and its optional x402 dependency, which does not resolve and fails
 * the build. Discovery is the better answer anyway: every injected wallet the
 * browser announces turns up, without this file naming a brand.
 *
 * The transport does **not** batch at the JSON-RPC level, and that is deliberate.
 * X Layer's public nodes refuse a batch of more than ten calls and answer a batch
 * without the `id` field, so viem's batching would have to be configured around
 * two limits that stop existing once reads go through Multicall3 instead -- which
 * the chain definition declares, and which `lib/reads.ts` uses for everything.
 * One mechanism, not two.
 */
const config = createConfig({
  chains: [xLayer],
  multiInjectedProviderDiscovery: true,
  // All three endpoints, in order, not just the first. Measured today:
  // xlayerrpc.okx.com answers eth_blockNumber in ~215 ms, rpc.xlayer.tech in
  // ~390-590 ms, xlayer.drpc.org in ~410-740 ms -- so the order is a ranking and
  // the first is genuinely the fastest. What the single transport did not give
  // was a second chance: one operator rate-limiting a visitor, or going down
  // during judging, took the whole site with it, and lib/chain.ts has listed
  // three endpoints for exactly that reason since it was written.
  transports: { [xLayer.id]: fallback(RPCS.map((u) => http(u))) },
  ssr: true,
});

/**
 * Reads are cached for a few seconds.
 *
 * Without this, every navigation back to /app refetches the whole instrument
 * table from cold -- the same second-long wait again for figures that cannot
 * have moved. X Layer produces a block every two seconds or so and none of
 * these values is a price. Six seconds is short enough that "read from the
 * chain as you look at it" stays honest, and an explicit refetch after a
 * transaction ignores it entirely, so the one moment freshness really matters
 * is unaffected.
 */
function makeQueryClient() {
  return new QueryClient({
    defaultOptions: {
      queries: { staleTime: 6_000, gcTime: 5 * 60_000, retry: 1, refetchOnWindowFocus: false },
    },
  });
}

export default function Providers({ children }: { children: React.ReactNode }) {
  // Held in state, not at module scope. A module-level client is created once
  // per server process and would be shared by every request rendering at the
  // same time; in the browser it has to survive re-renders, which useState with
  // an initialiser does and a bare `new QueryClient()` does not.
  const [queryClient] = useState(makeQueryClient);
  return (
    <WagmiProvider config={config}>
      <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
    </WagmiProvider>
  );
}
