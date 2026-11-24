import type { Metadata, Viewport } from "next";
import Providers from "./providers";
import Nav from "@/components/Nav";
import { CIRCUIT_BEACON, FACTORY, LENS, REPO, STAMP_CPU, scanAddr } from "@/lib/chain";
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

// Paints the mobile browser chrome the same warm paper as the page, so the
// viewport does not end in a strip of the OS's own white. `colorScheme` is
// declared for the same reason globals.css pins it: this palette is light-only.
export const viewport: Viewport = {
  themeColor: "#f2f0ea",
  colorScheme: "light",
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
              <div className="footmain">
                <div>
                  <span className="footmark">
                    Stamp<span>.</span>
                  </span>
                  <p className="footline">
                    Split a deposit into a floor and the upside. The split is decided by a
                    taped-out logic circuit, so neither side can change the terms.
                  </p>
                  <p className="footline" style={{ marginTop: 10, fontSize: 13.5 }}>
                    Live on X Layer mainnet · chain 196
                  </p>
                </div>

                <div className="footcols">
                  <div>
                    <span className="k">The site</span>
                    <a href="/">Home</a>
                    <a href="/how">How it works</a>
                    <a href="/app">Price it</a>
                    <a href="/verify">Verify</a>
                  </div>
                  <div>
                    <span className="k">The code</span>
                    <a href={REPO} target="_blank" rel="noreferrer">
                      GitHub
                    </a>
                    <a href={`${REPO}/blob/main/ARCHITECTURE.md`} target="_blank" rel="noreferrer">
                      Specification
                    </a>
                    <a href={`${REPO}/blob/main/AUDIT.md`} target="_blank" rel="noreferrer">
                      Audit
                    </a>
                    <a href={`${REPO}/blob/main/verify.sh`} target="_blank" rel="noreferrer">
                      ./verify.sh
                    </a>
                  </div>
                  <div>
                    <span className="k">On chain</span>
                    <a href={scanAddr(FACTORY)} target="_blank" rel="noreferrer">
                      Factory
                    </a>
                    <a href={scanAddr(LENS)} target="_blank" rel="noreferrer">
                      Lens
                    </a>
                    <a href={scanAddr(STAMP_CPU)} target="_blank" rel="noreferrer">
                      Our processor
                    </a>
                    <a href={scanAddr(CIRCUIT_BEACON)} target="_blank" rel="noreferrer">
                      The beacon
                    </a>
                  </div>
                </div>
              </div>

              <div className="footbase">
                <p>
                  <strong>No backend.</strong> Every figure on this site is an{" "}
                  <span className="mono">eth_call</span> made from your own browser against a
                  public node. The only transactions it can build are the ones you press a button
                  for, and it never sees a key.
                </p>
                <p>
                  <strong>Stated rather than hidden.</strong> The collateral and quote assets on
                  every series are openly mintable stand-ins, because WBTC has roughly $126 of
                  liquidity on this chain.
                </p>
              </div>
            </div>
          </footer>
        </Providers>
      </body>
    </html>
  );
}
