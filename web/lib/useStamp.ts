"use client";

import { useQuery } from "@tanstack/react-query";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { readAllSeries, readLibrary, readOffer, type Series } from "./reads";
import { readCurve } from "./curve";
import { runChecks } from "./checks";
import { MAKER } from "./chain";

/**
 * The hooks every page reads through.
 *
 * `enabled: !!client` on all of them, because wagmi's public client is undefined
 * for the first render on the server and a query that fires then throws inside
 * TanStack rather than anywhere a reader would see it.
 */

export function useSeries() {
  const client = usePublicClient();
  return useQuery({
    queryKey: ["series"],
    enabled: !!client,
    queryFn: () => readAllSeries(client as PublicClient),
  });
}

export function useBlockNumber() {
  const client = usePublicClient();
  return useQuery({
    queryKey: ["block"],
    enabled: !!client,
    // The only figure on the site that is supposed to keep moving.
    refetchInterval: 6_000,
    queryFn: () => (client as PublicClient).getBlockNumber(),
  });
}

/**
 * One curve, its own request.
 *
 * Keyed by address so three curves are three cache entries and three requests.
 * They must not be combined: `aggregate3` runs its calls inside one `eth_call`
 * against one 50,000,000 gas cap, and series #1's curve alone is 45.3 M of it.
 * See lib/curve.ts.
 */
export function useCurve(s: Series | undefined) {
  const client = usePublicClient();
  return useQuery({
    queryKey: ["curve", s?.addr],
    enabled: !!client && !!s && s.sources.length > 0,
    staleTime: 60_000,
    queryFn: () => readCurve(client as PublicClient, s as Series),
  });
}

export function useLibrary() {
  const client = usePublicClient();
  return useQuery({
    queryKey: ["library"],
    enabled: !!client,
    staleTime: 10 * 60_000,
    queryFn: () => readLibrary(client as PublicClient),
  });
}

export function useOffer(series: `0x${string}` | undefined, amount: bigint | null) {
  const client = usePublicClient();
  return useQuery({
    // The amount is part of the key: a quote is the price of one size and
    // nothing else, so a quote for a different size must be a different cache
    // entry rather than a stale hit on this one.
    queryKey: ["offer", series, amount?.toString()],
    enabled: !!client && !!series && !!amount && amount > 0n,
    staleTime: 4_000,
    queryFn: () => readOffer(client as PublicClient, series as `0x${string}`, MAKER, amount as bigint),
  });
}

export function useChecks() {
  const client = usePublicClient();
  return useQuery({
    queryKey: ["checks"],
    enabled: !!client,
    staleTime: 30_000,
    queryFn: () => runChecks(client as PublicClient),
  });
}
