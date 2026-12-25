/**
 * POST /api/waitlist
 * Stores a waitlist email in the WAITLIST KV namespace on the free plan.
 * No third-party services or trackers.
 *
 * Records where the signup came from (tiktok, instagram, x, or website):
 * utm_source, then ?src=, then the page the visitor arrived from (referrer).
 *
 * New signups can get a beta invite email. That is switched off in
 * ../_lib/beta-email.js until Ben approves the copy.
 */

import { maybeSendBetaEmail } from "../_lib/beta-email.js";

const EMAIL_RE = /^[A-Z0-9._%+'!-]+@[A-Z0-9.-]+\.[A-Z]{2,}$/i;
const MAX_EMAIL = 254;
const RATE_LIMIT = 5;
const RATE_WINDOW_SEC = 3600;

const ALLOWED_HOSTS = new Set([
  "brightdoorapp.com",
  "www.brightdoorapp.com",
  "brightdoorapp.pages.dev",
]);

function isAllowedHost(hostname) {
  if (!hostname) return false;
  if (ALLOWED_HOSTS.has(hostname)) return true;
  return hostname.endsWith(".brightdoorapp.pages.dev");
}

function corsHeaders(request) {
  const origin = request.headers.get("Origin");
  const headers = {
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type",
    "Access-Control-Max-Age": "86400",
  };
  if (origin) {
    try {
      const host = new URL(origin).hostname;
      if (isAllowedHost(host)) headers["Access-Control-Allow-Origin"] = origin;
    } catch (_err) {
      // ignore malformed Origin
    }
  }
  return headers;
}

function json(request, body, status) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...corsHeaders(request),
    },
  });
}

function normalizeEmail(raw) {
  return String(raw || "").trim().toLowerCase();
}

function validEmail(email) {
  return email.length > 3 && email.length <= MAX_EMAIL && EMAIL_RE.test(email) && !email.includes("..");
}

async function readBody(request) {
  const ctype = request.headers.get("Content-Type") || "";
  if (ctype.includes("application/json")) {
    const data = await request.json();
    return {
      email: data.email,
      website: data.website || data.company || "",
      utm_source: data.utm_source || "",
      src: data.src || "",
      referrer: data.referrer || "",
    };
  }
  if (ctype.includes("application/x-www-form-urlencoded") || ctype.includes("multipart/form-data")) {
    const form = await request.formData();
    return {
      email: form.get("email"),
      website: form.get("website") || form.get("company") || "",
      utm_source: form.get("utm_source") || "",
      src: form.get("src") || "",
      referrer: form.get("referrer") || "",
    };
  }
  try {
    const data = await request.json();
    return { email: data.email, website: data.website || "", utm_source: "", src: "", referrer: "" };
  } catch (_err) {
    return { email: "", website: "", utm_source: "", src: "", referrer: "" };
  }
}


const SOURCE_ALIASES = {
  tiktok: "tiktok",
  tt: "tiktok",
  "tiktok.com": "tiktok",
  instagram: "instagram",
  ig: "instagram",
  insta: "instagram",
  "instagram.com": "instagram",
  x: "x",
  twitter: "x",
  "x.com": "x",
  "twitter.com": "x",
};

function cleanTag(value) {
  return String(value || "").trim().toLowerCase().slice(0, 100);
}

function sourceFromTag(value) {
  const tag = cleanTag(value);
  if (!tag) return "";
  if (SOURCE_ALIASES[tag]) return SOURCE_ALIASES[tag];
  if (tag.includes("tiktok")) return "tiktok";
  if (tag.includes("instagram")) return "instagram";
  return "";
}

function hostOf(url) {
  try {
    return new URL(String(url)).hostname.toLowerCase().replace(/^www\./, "");
  } catch (_err) {
    return "";
  }
}

function sourceFromReferrer(referrer) {
  const host = hostOf(referrer);
  if (!host) return "";
  if (host === "tiktok.com" || host.endsWith(".tiktok.com")) return "tiktok";
  if (host === "instagram.com" || host.endsWith(".instagram.com")) return "instagram";
  if (
    host === "x.com" || host.endsWith(".x.com") ||
    host === "twitter.com" || host.endsWith(".twitter.com") ||
    host === "t.co"
  ) return "x";
  return "";
}

// The page that posted the form. Its query string still has ?src= / ?utm_source=
// even if the browser script didn't send them.
function pageParams(request) {
  const ref = request.headers.get("Referer") || "";
  try {
    const url = new URL(ref);
    if (!isAllowedHost(url.hostname)) return { utm_source: "", src: "" };
    return {
      utm_source: url.searchParams.get("utm_source") || "",
      src: url.searchParams.get("src") || "",
    };
  } catch (_err) {
    return { utm_source: "", src: "" };
  }
}

function classifySource(request, body) {
  const page = pageParams(request);
  const utm = cleanTag(body.utm_source) || cleanTag(page.utm_source);
  const src = cleanTag(body.src) || cleanTag(page.src);
  let referrer = String(body.referrer || "").trim().slice(0, 500);
  // Ignore a referrer that is our own site (moving between our pages).
  if (referrer && isAllowedHost(hostOf(referrer))) referrer = "";

  let source = sourceFromTag(utm);
  let via = source ? "utm_source" : "";
  if (!source) {
    source = sourceFromTag(src);
    if (source) via = "src";
  }
  if (!source) {
    source = sourceFromReferrer(referrer);
    if (source) via = "referrer";
  }
  if (!source) {
    source = "website";
    via = utm || src ? "other_tag" : referrer ? "other_referrer" : "direct";
  }
  return {
    source,
    sourceVia: via,
    sourceTag: utm || src || "",
    referrer,
  };
}

function clientIp(request) {
  return request.headers.get("CF-Connecting-IP") || "unknown";
}

export async function onRequestOptions(context) {
  return new Response(null, { status: 204, headers: corsHeaders(context.request) });
}

export async function onRequestPost(context) {
  const { request, env } = context;
  const host = new URL(request.url).hostname;
  const origin = request.headers.get("Origin");
  if (origin) {
    try {
      if (!isAllowedHost(new URL(origin).hostname)) {
        return json(request, { ok: false, error: "Forbidden." }, 403);
      }
    } catch (_err) {
      return json(request, { ok: false, error: "Forbidden." }, 403);
    }
  } else if (!isAllowedHost(host)) {
    return json(request, { ok: false, error: "Forbidden." }, 403);
  }

  if (!env.WAITLIST) {
    return json(
      request,
      { ok: false, error: "Something went wrong. Please try again, or email brightdoorapp@gmail.com." },
      500
    );
  }

  let body;
  try {
    body = await readBody(request);
  } catch (_err) {
    return json(request, { ok: false, error: "Please enter a valid email address." }, 400);
  }

  // Honeypot: pretend success so bots go away quietly.
  if (String(body.website || "").trim()) {
    return json(
      request,
      { ok: true, message: "You're on the list. Your 50% off is saved for you." },
      200
    );
  }

  const email = normalizeEmail(body.email);
  if (!validEmail(email)) {
    return json(request, { ok: false, error: "Please enter a valid email address." }, 400);
  }

  const ip = clientIp(request);
  const rateKey = "rate:" + ip;
  const now = Date.now();
  try {
    const rec = await env.WAITLIST.get(rateKey, { type: "json" });
    const active = rec && typeof rec.reset === "number" && rec.reset > now;
    const count = active ? rec.count : 0;
    if (count >= RATE_LIMIT) {
      return json(request, { ok: false, error: "Please wait a bit before trying again." }, 429);
    }
    await env.WAITLIST.put(
      rateKey,
      JSON.stringify({
        count: count + 1,
        reset: active ? rec.reset : now + RATE_WINDOW_SEC * 1000,
      }),
      { expirationTtl: RATE_WINDOW_SEC }
    );
  } catch (_err) {
    // If rate-limit storage fails, still try to accept the signup.
  }

  const key = "email:" + email;
  const existing = await env.WAITLIST.get(key);
  if (existing) {
    return json(
      request,
      { ok: true, message: "You're already on the list. Your 50% off is saved for you." },
      200
    );
  }

  const attribution = classifySource(request, body);
  const record = {
    email,
    createdAt: new Date().toISOString(),
    source: attribution.source,
    sourceVia: attribution.sourceVia,
    sourceTag: attribution.sourceTag,
    referrer: attribution.referrer,
  };
  record.betaEmail = await maybeSendBetaEmail(env, email);
  await env.WAITLIST.put(key, JSON.stringify(record));
  return json(
    request,
    { ok: true, message: "You're on the list. Your 50% off is saved for you." },
    200
  );
}

export async function onRequestGet() {
  return new Response("Method not allowed", { status: 405, headers: { Allow: "POST, OPTIONS" } });
}
