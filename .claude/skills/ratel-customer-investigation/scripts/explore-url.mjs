#!/usr/bin/env node
// Builds Explore links of app.ratel.sh from a JSON spec. Prints one "name<TAB>url" line for each link.
//
// Usage:
//   node explore-url.mjs spec.json            print the links
//   node explore-url.mjs --decode "<url>"     print the panels JSON of a link (to check a link)
//
// Spec:
//   {
//     "project": "<project uuid>",
//     "links": {
//       "01-cutoff": {
//         "from": "2026-11-23T00:00:00.000Z",      exact instants (UTC, with Z), or whole days "2026-11-23"
//         "to":   "2026-11-30T00:00:00.000Z",      with whole days, "to" is the last day (inclusive)
//         "filters": { "facetModel": ["m"] },      optional: filter-bar parameters of the page
//         "panels": [
//           { "title": "Runs cut at 45 s", "rql": "select count(*) as runs from traces", "chart": "table" }
//         ]
//       }
//     }
//   }
//
// Format (source: ratel-ai/ratel web/src/lib/views/explore/state.ts):
//   panels = "2." + base64url(raw DEFLATE(JSON of [{title, chart, query}])), where query has no "version".
//   When the query string is longer than 3,000 characters, panels=hash and the value goes in the fragment.
import { readFileSync } from "node:fs";
import { deflateRawSync, inflateRawSync } from "node:zlib";

const BASE = "https://app.ratel.sh";
const MAX_SEARCH_CHARS = 3_000;
const MAX_PANELS = 4;
const METRIC_CHARTS = ["line", "bar", "number", "table", "sql"];
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const INSTANT = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/;

main(process.argv.slice(2));

function main(args) {
  if (args[0] === "--decode") return console.log(JSON.stringify(decode(args[1]), null, 2));
  if (!args[0]) fail("Give the path of a spec file, or --decode <url>.");
  const spec = JSON.parse(readFileSync(args[0], "utf8"));
  if (!spec.project) fail("The spec has no project.");
  for (const [name, link] of Object.entries(spec.links ?? {}))
    console.log(`${name}\t${exploreUrl(spec.project, link)}`);
}

/** One Explore link: its panels, its time range and its filters. */
export function exploreUrl(project, { from, to, filters = {}, panels }) {
  if (!Array.isArray(panels) || panels.length < 1 || panels.length > MAX_PANELS)
    fail(`A link has 1 to ${MAX_PANELS} panels.`);
  const params = new URLSearchParams();
  for (const [name, values] of Object.entries(filters))
    for (const value of [].concat(values)) params.append(name, value);
  params.set("range", rangeKind(from, to));
  params.set("from", from);
  params.set("to", to);
  const value = encodePanels(panels.map(panel));
  params.set("panels", value);
  const path = `${BASE}/project/${encodeURIComponent(project)}/explore`;
  if (`?${params}`.length <= MAX_SEARCH_CHARS) return `${path}?${params}`;
  params.set("panels", "hash");
  return `${path}?${params}#${value}`;
}

function panel({ title = "", rql, chart = "table" }) {
  if (!rql?.trim()) fail(`The panel "${title}" has no RQL text.`);
  if (!METRIC_CHARTS.includes(chart)) fail(`The chart "${chart}" is not one of ${METRIC_CHARTS}.`);
  return { ...(title ? { title } : {}), chart, query: { kind: "sql", text: rql.trim(), rqlVersion: 1 } };
}

function encodePanels(panels) {
  return `2.${deflateRawSync(Buffer.from(JSON.stringify(panels)), { level: 9 }).toString("base64url")}`;
}

function decode(url) {
  const address = new URL(url);
  const raw = address.searchParams.get("panels");
  const value = raw === "hash" ? address.hash.slice(1) : raw;
  if (!value) fail("The link has no panels.");
  const body = Buffer.from(value.slice(2), "base64url");
  const json = value.startsWith("2.") ? inflateRawSync(body) : body;
  return {
    range: address.searchParams.get("range"),
    from: address.searchParams.get("from"),
    to: address.searchParams.get("to"),
    panels: JSON.parse(json.toString("utf8")),
  };
}

function rangeKind(from, to) {
  if (INSTANT.test(from) && INSTANT.test(to)) return "exact";
  if (DAY.test(from) && DAY.test(to)) return "custom";
  fail(`"from" and "to" must both be UTC instants (…Z) or both be days (YYYY-MM-DD): ${from}, ${to}`);
}

function fail(message) {
  console.error(message);
  process.exit(1);
}
