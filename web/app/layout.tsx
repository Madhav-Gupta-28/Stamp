import type { Metadata, Viewport } from "next";
import Providers from "./providers";
import Nav from "@/components/Nav";
import { FACTORY, LENS, REPO, RPCS, STAMP_CPU, scanAddr } from "@/lib/chain";
import "./globals.css";

export const metadata: Metadata = {
  // The title and the social card are the first sentence anybody reads -- in a
  // browser tab, in a Discord unfurl, in the submission form. They used to lead
  // with "payoffs as taped-out logic circuits", which is the proof rather than
  // the product: it tells a reader how we know the payoff is honest before they
  // have been told what the payoff is for. Measured against the field it is also
  // the one claim that is not ours -- roughly twenty TapeOut entries say some
  // version of "a money rule, frozen as a circuit, nobody can change it". What
  // no other entry says is that a tokenised share has exactly two uses and here
  // is a third. So the third option leads, the instrument follows, and the chip
  // arrives last as the mechanism that makes the line unmovable.
  title: "Stamp — hold a tokenised share, sell it, or split it",
  description:
    "A tokenised share can only be held or sold. Stamp is the third option: split one into a " +
    "floor that protects you and the upside that bets, keep the half you want and sell the " +
    "other. Nothing is borrowed, so nothing can be liquidated. Live on X Layer mainnet.",
  openGraph: {
    title: "Stamp — hold it, sell it, or split it",
    description:
      "One tokenised share becomes two: keep the floor, sell the upside. No borrowing, so " +
      "nothing to liquidate — and the line is set by a chip anyone can tape out and earn from. " +
      "Live on X Layer mainnet.",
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
      <head>
        {/* The first thing this page does after hydrating is read the chain, and
            that read pays a DNS lookup and a TLS handshake to an origin the
            browser has never seen. Warming the connection while the JavaScript is
            still parsing takes that off the critical path; it is the one request
            every page makes and the only one whose host is known in advance.
            RPCS[0] only -- the fallbacks are for an outage, and preconnecting to
            all three would open two sockets that are never used. */}
        <link rel="preconnect" href={new URL(RPCS[0]).origin} crossOrigin="" />
        <link rel="dns-prefetch" href={new URL(RPCS[0]).origin} />
      </head>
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
              </div>
              {/* Only the places this page cannot take you itself. The nav at the
                  top already holds every page on the site, so repeating it here
                  was a second copy of a menu the reader has not left. */}
              <nav>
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
                {/* The copy of this site that lives on X Layer itself, in circuit #2's
                    ERC-6551 container. It belongs in the footer rather than in a pitch:
                    the point of it is that it keeps working when this deployment does
                    not, which is a fact to be able to check rather than a thing to say. */}
                <a href="https://2-2-436.tapekit.org/" target="_blank" rel="noreferrer">
                  On chain ↗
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
