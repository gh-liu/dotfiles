/**
 * Loon generic script: inspect exit IP/ASN and Google/OpenAI/Claude reachability
 * for the selected node or policy group.
 *
 * Trigger manually from a node or policy group in Loon (no MITM required).
 *
 * [Script]
 * generic script-path=https://raw.githubusercontent.com/gh-liu/dotfiles/master/run/scripts/loon-node-check.js, tag=NodeCheck, timeout=15, img-url=location.fill.viewfinder.system
 */

"use strict";

const REQUEST_TIMEOUT_MS = 8000;
const USER_AGENT =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15";

function getHeader(headers, name) {
  if (!headers || typeof headers !== "object") return "";
  const target = name.toLowerCase();
  for (const key of Object.keys(headers)) {
    if (key.toLowerCase() === target) {
      return String(headers[key] || "");
    }
  }
  return "";
}

function extractHost(url) {
  const match = String(url || "").match(/^https?:\/\/([^/?#]+)/i);
  return match ? match[1] : "";
}

function classifyGoogle(error, response, data) {
  if (error) return `Error (${error})`;
  const status = response ? response.status : 0;
  const location = getHeader(response && response.headers, "location");
  const body = String(data || "");

  if (status === 429 || /\/sorry\b/i.test(location) || /sorry\.google\.com/i.test(body)) {
    return `CAPTCHA/Sorry (${status})`;
  }
  if (status >= 300 && status < 400 && location) {
    const host = extractHost(location);
    if (host && host !== "www.google.com") {
      return `Redirect -> ${host} (${status})`;
    }
    return `OK (${status})`;
  }
  if (status === 200) return "OK (200)";
  return `HTTP ${status}`;
}

function classifyOpenAI(error, response, data) {
  if (error) return `Error (${error})`;
  const status = response ? response.status : 0;
  const body = String(data || "");

  if (status === 401) return "Allowed (401)";
  if (status === 403) {
    if (/unsupported_country|region|territory/i.test(body)) {
      return "Region blocked (403)";
    }
    return "Blocked/WAF (403)";
  }
  return `HTTP ${status}`;
}

function classifyClaude(error, response, data) {
  if (error) return `Error (${error})`;
  const status = response ? response.status : 0;
  const location = getHeader(response && response.headers, "location");
  const body = String(data || "");

  if (/unavailable/i.test(location) || /app-unavailable/i.test(body)) {
    return `Region blocked (${status})`;
  }
  if (status === 200) return "OK (200)";
  if (status === 403) return "Blocked/CF (403)";
  if (status >= 300 && status < 400 && location) {
    return `Redirect -> ${location} (${status})`;
  }
  return `HTTP ${status}`;
}

function parseGeo(data) {
  if (!data) return null;
  try {
    const obj = typeof data === "string" ? JSON.parse(data) : data;
    const ip = obj.ip || "";
    if (!ip) return null;
    const country = obj.country || obj.country_code || "";
    const region = obj.region || "";
    const city = obj.city || "";
    const location = [country, region, city].filter(Boolean).join(" / ");
    const org =
      obj.org ||
      (obj.asn && obj.asn_organization ? `AS${obj.asn} ${obj.asn_organization}` : obj.asn_organization || "");
    return { ip, location, org };
  } catch (_) {
    return null;
  }
}

function formatReport(target, geo, probes) {
  const lines = [];
  if (geo) {
    lines.push(`IP: ${geo.ip}`);
    if (geo.location) lines.push(`Loc: ${geo.location}`);
    if (geo.org) lines.push(`Org: ${geo.org}`);
  } else {
    lines.push("IP: Lookup failed");
  }
  lines.push(`Google: ${probes.google}`);
  lines.push(`OpenAI: ${probes.openai}`);
  lines.push(`Claude: ${probes.claude}`);

  const title = target ? `NodeCheck: ${target}` : "NodeCheck";
  const content = lines.join("\n");
  return { title, content, message: content };
}

function httpGet(url, node, extra) {
  return new Promise((resolve) => {
    const options = Object.assign(
      {
        url,
        timeout: REQUEST_TIMEOUT_MS,
        headers: { "User-Agent": USER_AGENT },
        "auto-redirect": false,
      },
      extra || {}
    );
    if (node) options.node = node;

    const started = Date.now();
    $httpClient.get(options, (error, response, data) => {
      resolve({
        error: error ? String(error) : null,
        response: response || null,
        data: data || "",
        ms: Date.now() - started,
      });
    });
  });
}

async function fetchGeo(node) {
  const primary = await httpGet("https://ipinfo.io/json", node, { "auto-redirect": true });
  const parsedPrimary = !primary.error ? parseGeo(primary.data) : null;
  if (parsedPrimary) return parsedPrimary;

  const fallback = await httpGet("https://api.ip.sb/geoip", node, { "auto-redirect": true });
  return !fallback.error ? parseGeo(fallback.data) : null;
}

async function main() {
  const env = typeof $environment !== "undefined" && $environment ? $environment : {};
  const params = env.params || {};
  const target = params.node || params.policyGroup || "";

  let finished = false;
  const finish = (result) => {
    if (finished) return;
    finished = true;
    console.log(`${result.title}\n${result.content}`);
    $done(result);
  };

  try {
    const [geo, googleRes, openaiRes, claudeRes] = await Promise.all([
      fetchGeo(target),
      httpGet("https://www.google.com/", target),
      httpGet("https://api.openai.com/v1/models", target),
      httpGet("https://claude.ai/login", target),
    ]);

    const report = formatReport(target, geo, {
      google: `${classifyGoogle(googleRes.error, googleRes.response, googleRes.data)} (${googleRes.ms}ms)`,
      openai: `${classifyOpenAI(openaiRes.error, openaiRes.response, openaiRes.data)} (${openaiRes.ms}ms)`,
      claude: `${classifyClaude(claudeRes.error, claudeRes.response, claudeRes.data)} (${claudeRes.ms}ms)`,
    });
    finish(report);
  } catch (err) {
    const msg = `Unexpected error: ${err && err.message ? err.message : String(err)}`;
    finish({ title: target ? `NodeCheck: ${target}` : "NodeCheck", content: msg, message: msg });
  }
}

if (typeof $httpClient !== "undefined" && typeof $done === "function") {
  main();
} else if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    classifyGoogle,
    classifyOpenAI,
    classifyClaude,
    parseGeo,
    formatReport,
  };
}
