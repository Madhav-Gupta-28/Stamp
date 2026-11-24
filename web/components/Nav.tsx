"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useAccount, useConnect, useDisconnect, useSwitchChain } from "wagmi";
import { xLayer } from "@/lib/chain";
import { short } from "@/lib/format";

const links = [
  { href: "/how", label: "How it works" },
  { href: "/app", label: "Price it" },
  { href: "/orders", label: "Orders" },
  { href: "/verify", label: "Verify" },
];

export default function Nav() {
  const path = usePathname();
  const { address, isConnected, chainId } = useAccount();
  const { connect, connectors, isPending } = useConnect();
  const { disconnect } = useDisconnect();
  const { switchChain } = useSwitchChain();

  /*
    `useAccount().chainId`, not `useChainId()`. The latter reports the chain the
    *config* declares, and this config declares one -- so on a wallet sitting on
    some other network it answers 196, this button never appears, and the
    mismatch surfaces as an unexplained signing failure instead.
  */
  const wrongChain = isConnected && chainId !== undefined && chainId !== xLayer.id;

  return (
    <header className="top">
      <div className="wrap bar3">
        <Link href="/" className="mark">
          Stamp<span>.</span>
        </Link>
        <nav className="links">
          {links.map((l) => (
            <Link
              key={l.href}
              href={l.href}
              className={path === l.href || path.startsWith(l.href + "/") ? "on" : ""}
            >
              {l.label}
            </Link>
          ))}
        </nav>
        <div>
          {wrongChain ? (
            <button className="btn sm" onClick={() => switchChain({ chainId: xLayer.id })}>
              Switch to X Layer
            </button>
          ) : isConnected ? (
            <button className="btn ghost sm mono" onClick={() => disconnect()} title={address}>
              {short(address ?? "")}
            </button>
          ) : (
            <button
              className="btn ghost sm"
              disabled={isPending || connectors.length === 0}
              onClick={() => connectors[0] && connect({ connector: connectors[0] })}
            >
              {connectors.length === 0
                ? "No wallet found"
                : isPending
                  ? "Connecting…"
                  : "Connect"}
            </button>
          )}
        </div>
      </div>
    </header>
  );
}
