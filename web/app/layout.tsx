import type { Metadata, Viewport } from "next";
import Providers from "./providers";
import Nav from "@/components/Nav";
import { FACTORY, LENS, REPO, STAMP_CPU, scanAddr } from "@/lib/chain";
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
          {/* One line. A footer is where somebody goes when they have decided
              they want something specific, so it should be a list of places —
              not a second pitch, and not a place to re-state caveats that the
              pages making the claims already carry. */}
          <footer className="foot">
            <div className="wrap footrow">
              <div>
                <span className="footmark">
                  Stamp<span>.</span>
                </span>
                <span className="footbuilt">Built on X Layer</span>
              </div>
              <nav>
                <a href="/how">How it works</a>
                <a href="/app">Price it</a>
                <a href="/orders">Orders</a>
                <a href="/verify">Verify</a>
                <a href={REPO} target="_blank" rel="noreferrer">
                  GitHub
                </a>
                <a href={`${REPO}/blob/main/verify.sh`} target="_blank" rel="noreferrer">
                  verify.sh
                </a>
                <a href={scanAddr(FACTORY)} target="_blank" rel="noreferrer">
                  Factory
                </a>
                <a href={scanAddr(LENS)} target="_blank" rel="noreferrer">
                  Lens
                </a>
                <a href={scanAddr(STAMP_CPU)} target="_blank" rel="noreferrer">
                  Processor
                </a>
                <span className="ver">v1</span>
              </nav>
            </div>
          </footer>
        </Providers>
      </body>
    </html>
  );
}
