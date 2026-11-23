import type { Metadata } from "next";
import Providers from "./providers";
import Nav from "@/components/Nav";
import { REPO } from "@/lib/chain";
import "./globals.css";

export const metadata: Metadata = {
  title: "Stamp — payoffs as taped-out logic circuits on X Layer",
  description:
    "An open instrument set: anyone can publish a payoff as a chip, and a vault settles against " +
    "it without reviewing it. Neither side can change the terms, because the interpreter that " +
    "runs them has no owner. Live on X Layer mainnet.",
  openGraph: {
    title: "Stamp — payoffs as taped-out logic circuits",
    description:
      "The payoff is a chip. A vault settles against it without reviewing it. Live on X Layer mainnet.",
    type: "website",
  },
  // The avatar and header live in brand/. Point at whichever the design lands on.
  icons: { icon: "/icon.svg" },
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>
        <Providers>
          <Nav />
          <main>{children}</main>
          <footer className="foot">
            <div className="wrap">
              <p style={{ margin: 0, maxWidth: "76ch" }}>
                <strong style={{ color: "var(--ink)" }}>Stamp</strong> · X Layer mainnet, chain
                196. Every figure on this site is an <span className="mono">eth_call</span> made
                from your own browser against a public node — there is no backend, and nothing
                is stored that could disagree with the chain. The only transactions it can build
                are the ones you press a button for, and it never sees a key.
              </p>
              <p className="note" style={{ marginTop: 12 }}>
                The collateral and quote assets on every series are{" "}
                <strong>openly mintable stand-ins</strong>, because WBTC has roughly $126 of
                liquidity on this chain. Stated plainly rather than hidden.
              </p>
              <nav>
                <a href="/how">How it works</a>
                <a href="/app">Price it</a>
                <a href="/verify">Verify</a>
                <a href={REPO} target="_blank" rel="noreferrer">GitHub</a>
                <a href={`${REPO}/blob/master/ARCHITECTURE.md`} target="_blank" rel="noreferrer">
                  Specification
                </a>
              </nav>
            </div>
          </footer>
        </Providers>
      </body>
    </html>
  );
}
