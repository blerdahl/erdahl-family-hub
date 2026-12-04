/**
 * POST /api/waitlist
 * Stores a waitlist email in the WAITLIST KV namespace on the free plan.
 * No third-party services or trackers.
 */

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
    return { email: data.email, website: data.website || data.company || "" };
  }
  if (ctype.includes("application/x-www-form-urlencoded") || ctype.includes("multipart/form-data")) {
    const form = await request.formData();
    return { email: form.get("email"), website: form.get("website") || form.get("company") || "" };
  }
  try {
    const data = await request.json();
    return { email: data.email, website: data.website || "" };
  } catch (_err) {
    return { email: "", website: "" };
  }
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
      { ok: true, message: "You're on the list. We'll email you when BrightDoor is on the App Store." },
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
      { ok: true, message: "You're already on the list. We'll email you when BrightDoor is on the App Store." },
      200
    );
  }

  const record = {
    email,
    createdAt: new Date().toISOString(),
    source: "brightdoorapp.com",
  };
  await env.WAITLIST.put(key, JSON.stringify(record));
  return json(
    request,
    { ok: true, message: "You're on the list. We'll email you when BrightDoor is on the App Store." },
    200
  );
}

export async function onRequestGet() {
  return new Response("Method not allowed", { status: 405, headers: { Allow: "POST, OPTIONS" } });
}
