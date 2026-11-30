/**
 * Headers a page with a Take button ought to be sending.
 *
 * The one that matters is framing. A dapp inside somebody else's iframe is how a
 * signature gets taken from someone who thought they were pressing something
 * else, and nothing in the application can detect it -- only the browser can,
 * and only if it is told. `frame-ancestors` is the modern instruction and
 * `X-Frame-Options` is the one older browsers obey, so both. The single-file
 * site this replaces sent neither, which was measured against the live
 * deployment rather than assumed.
 *
 * `connect-src` is tight here, which it could not be on a page that fetches
 * documents from addresses strangers choose. Every network request this app
 * makes goes to one of three X Layer endpoints named in lib/chain.ts, and an
 * injected wallet's own traffic goes through `window.ethereum` rather than
 * `fetch`, so it is not covered by this and does not need to be. **If a new RPC
 * endpoint is added to lib/chain.ts it must be added here too, or the browser
 * will block it.**
 *
 * Deliberately absent: `script-src`. Next inlines its hydration payload, so a
 * policy here would have to carry `unsafe-inline`, which buys close to nothing
 * over what React's escaping already does. Stated rather than silently omitted.
 */
const RPC_ORIGINS = [
  "https://xlayerrpc.okx.com",
  "https://rpc.xlayer.tech",
  "https://xlayer.drpc.org",
];

const headers = [
  {
    key: "Content-Security-Policy",
    value: [
      "base-uri 'self'",
      "form-action 'self'",
      "frame-ancestors 'none'",
      "object-src 'none'",
      `connect-src 'self' ${RPC_ORIGINS.join(" ")}`,
    ].join("; "),
  },
  { key: "X-Frame-Options", value: "DENY" },
  // Stops a response served as text/plain being sniffed into something executable.
  { key: "X-Content-Type-Options", value: "nosniff" },
  // The explorer gets the origin, never the path -- which series someone was
  // reading is not theirs to collect.
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  // Nothing here is a camera, a microphone or a payment sheet.
  {
    key: "Permissions-Policy",
    value: "accelerometer=(), camera=(), geolocation=(), gyroscope=(), microphone=(), payment=(), usb=()",
  },
];

/**
 * `DEWEB=1 next build` produces a static export in `out/` for publishing into the
 * circuit's DeWEB container (TAP-10). It is the same application, not a second one:
 * the only differences are that nothing can be server-rendered, so the dynamic
 * instrument route is prerendered for the series that exist, and that `headers` and
 * `redirects` are dropped because a static host has no server to apply them. The
 * gateway sends its own security headers; see ARCHITECTURE.md section 3.13.
 */
const DEWEB = process.env.DEWEB === "1";

/** @type {import('next').NextConfig} */
export default {
  reactStrictMode: true,
  poweredByHeader: false,
  ...(DEWEB
    ? {
        output: "export",
        // A fresh build id on every build renames `_next/static/<id>/…` and is embedded
        // in every page, so rebuilding identical source churned 25 of 53 files and would
        // have cost a republish each time. Chunk filenames already carry content hashes,
        // which is what actually busts caches, so the id is pinned and a rebuild of
        // unchanged source now produces byte-identical output. Vercel keeps the default.
        generateBuildId: () => "stamp",
        // Every asset is referenced relative to the page, so the export works under
        // any origin -- a gateway subdomain, a native tape:// origin, or a file://
        // copy somebody saved. An absolute /_next/... would only work at a root.
        trailingSlash: true,
        images: { unoptimized: true },
      }
    : {}),
  // A static export has no server, so these are skipped for the DeWEB build.
  ...(DEWEB
    ? {}
    : {
        async headers() {
          return [{ source: "/:path*", headers }];
        },
      }),
  // /verify became /proof: a verb named an action the reader was meant to perform
  // rather than the thing the page is, and it collided with `./verify.sh`, the
  // actual verifier. Links to /verify and /verify#oracle were already published, in
  // the README and in a Chainlink thread, so the old path redirects instead of
  // 404ing. A fragment survives a redirect, so #oracle still lands.
  ...(DEWEB
    ? {}
    : {
        async redirects() {
          return [{ source: "/verify", destination: "/proof", permanent: true }];
        },
      }),
};
