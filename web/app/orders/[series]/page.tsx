import { KNOWN_SERIES } from "@/lib/chain";
import SeriesView from "./SeriesView";

/**
 * The route shell for one instrument.
 *
 * `SeriesView` is the page and is a client component -- it reads the address out
 * of the URL with `useParams` and everything else from the chain. This file exists
 * only so the route can also export `generateStaticParams`, which a client
 * component is not allowed to do and which `output: "export"` requires: the DeWEB
 * build has no server, so every instrument page has to exist as a file before
 * anybody asks for one.
 *
 * The list is the series we have names for. A sixth series still appears on
 * /orders, which discovers them from the factory, and still resolves on the Vercel
 * deployment; it is only the prerendered on-chain copy that would not carry its own
 * page until this list grows. That is the honest cost of a site with no server, and
 * it is a smaller cost than the alternative, which is no on-chain copy at all.
 */
export function generateStaticParams() {
  return KNOWN_SERIES.map((k) => ({ series: k.addr }));
}

export default function SeriesPage() {
  return <SeriesView />;
}
