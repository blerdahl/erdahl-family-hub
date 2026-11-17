// BrightDoor pantry photo relay.
// POST /v1/pantry-photo with a JPEG body. Returns {"items":[...]} of food only.
// Holds the Gemini key so it never ships in the app. Photos are not stored.
import { DurableObject } from "cloudflare:workers";

const PROMPT = `You are looking at a photo of a pantry, fridge, freezer, cupboard, or groceries.
List ONLY food, drink, and grocery items you can actually see. Ignore everything else
(shelves, containers with unknown contents, appliances, people, pets, furniture, cleaning tools, decorations).
For each item give:
- name: a short everyday grocery name, e.g. "Peanut butter", "Black beans", "Whole milk"
- quantity: optional, e.g. "2 cans", "1 box", "16 oz", only if visible
- brand: optional, only if you can read it on the package
- confidence: 0 to 1, how sure you are it is this item
Combine duplicates into one entry with a quantity. Do not guess at items you cannot see.
If there is no food in the photo, return an empty list.`;

const SCHEMA = {
  type: "OBJECT",
  properties: {
    items: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          name: { type: "STRING" },
          quantity: { type: "STRING" },
          brand: { type: "STRING" },
          confidence: { type: "NUMBER" },
        },
        required: ["name", "confidence"],
      },
    },
  },
  required: ["items"],
};

const INSTALL_ID = /^[A-Za-z0-9-]{16,64}$/;

function json(status, body, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", ...extra },
  });
}

function err(status, code, message, extra) {
  return json(status, { error: { code, message } }, extra);
}

// Free-tier daily quotas reset at midnight Pacific.
function pacificDay(now = new Date()) {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "America/Los_Angeles", year: "numeric", month: "2-digit", day: "2-digit" }).format(now);
}

function toBase64(bytes) {
  let bin = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    bin += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
  }
  return btoa(bin);
}

function cleanItems(raw) {
  if (!raw || !Array.isArray(raw.items)) return [];
  const out = [];
  for (const it of raw.items) {
    if (!it || typeof it.name !== "string") continue;
    const name = it.name.trim().slice(0, 80);
    if (!name) continue;
    let confidence = Number(it.confidence);
    if (!Number.isFinite(confidence)) confidence = 0.5;
    confidence = Math.min(1, Math.max(0, confidence));
    const item = { name, confidence };
    if (typeof it.quantity === "string" && it.quantity.trim()) item.quantity = it.quantity.trim().slice(0, 40);
    if (typeof it.brand === "string" && it.brand.trim()) item.brand = it.brand.trim().slice(0, 60);
    out.push(item);
    if (out.length >= 60) break;
  }
  return out;
}

async function callGemini(env, model, b64) {
  const body = {
    contents: [{ parts: [{ inline_data: { mime_type: "image/jpeg", data: b64 } }, { text: PROMPT }] }],
    generationConfig: {
      responseMimeType: "application/json",
      responseSchema: SCHEMA,
      temperature: 0.1,
      thinkingConfig: { thinkingLevel: "minimal" },
    },
  };
  const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
    method: "POST",
    headers: { "content-type": "application/json", "x-goog-api-key": env.GEMINI_API_KEY },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(45000),
  });
  if (!res.ok) return { ok: false, status: res.status };
  const data = await res.json();
  const text = data?.candidates?.[0]?.content?.parts?.find((p) => typeof p.text === "string")?.text;
  if (!text) return { ok: true, items: [] };
  try {
    return { ok: true, items: cleanItems(JSON.parse(text)) };
  } catch {
    return { ok: false, status: 502 };
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/health") return json(200, { ok: true });
    if (url.pathname !== "/v1/pantry-photo") return err(404, "not_found", "Not found.");
    if (request.method !== "POST") return err(405, "method_not_allowed", "Use POST.", { allow: "POST" });
    if (request.headers.get("x-brightdoor-app") !== env.APP_HEADER_VALUE) return err(403, "forbidden", "This service only works from the BrightDoor app.");
    const installId = request.headers.get("x-brightdoor-install") || "";
    if (!INSTALL_ID.test(installId)) return err(400, "bad_install_id", "Missing app install id.");
    const ctype = (request.headers.get("content-type") || "").toLowerCase();
    if (!ctype.startsWith("image/jpeg")) return err(415, "unsupported_type", "Send the photo as a JPEG.");
    const maxBytes = Number(env.MAX_IMAGE_BYTES) || 1572864;
    const declared = Number(request.headers.get("content-length") || "0");
    if (declared > maxBytes) return err(413, "too_large", "That photo is too large. Try again with a smaller photo.");
    const bytes = new Uint8Array(await request.arrayBuffer());
    if (bytes.length > maxBytes) return err(413, "too_large", "That photo is too large. Try again with a smaller photo.");
    if (bytes.length < 100 || bytes[0] !== 0xff || bytes[1] !== 0xd8) return err(400, "bad_image", "That photo couldn't be read.");

    const quota = env.QUOTA.get(env.QUOTA.idFromName("global"));
    const day = pacificDay();
    const models = [env.PRIMARY_MODEL, env.FALLBACK_MODEL].filter(Boolean);
    const reserve = await quota.reserve({
      day,
      user: installId,
      models,
      userLimit: Number(env.PER_USER_DAILY_LIMIT) || 20,
      modelDayCap: Number(env.PER_MODEL_DAILY_CAP) || 400,
      modelMinuteCap: Number(env.PER_MODEL_MINUTE_CAP) || 8,
    });
    if (!reserve.ok) {
      if (reserve.reason === "user_limit") return err(429, "daily_limit", `You've used today's ${reserve.limit} photo checks. Try again tomorrow.`, { "retry-after": "3600" });
      if (reserve.reason === "busy") return err(503, "busy", "Photo checking is busy right now. Try again in a minute.", { "retry-after": "60" });
      return err(503, "daily_cap", "Photo checking is full for today. Try again tomorrow.", { "retry-after": "3600" });
    }

    const b64 = toBase64(bytes);
    // Try the reserved model, then the other one if Google says it's busy.
    const order = [reserve.model, ...models.filter((m) => m !== reserve.model)];
    let last = 0;
    for (let i = 0; i < order.length; i++) {
      const model = order[i];
      if (i > 0) {
        const extra = await quota.reserveModel({ day, model, modelDayCap: Number(env.PER_MODEL_DAILY_CAP) || 400, modelMinuteCap: Number(env.PER_MODEL_MINUTE_CAP) || 8 });
        if (!extra.ok) continue;
      }
      let r;
      try {
        r = await callGemini(env, model, b64);
      } catch {
        r = { ok: false, status: 504 };
      }
      if (r.ok) return json(200, { items: r.items, remainingToday: reserve.remaining });
      last = r.status;
      if (r.status !== 429 && r.status < 500) break;
    }
    // Didn't work: give the user their photo check back.
    await quota.release({ day, user: installId });
    if (last === 429) return err(503, "busy", "Photo checking is busy right now. Try again in a minute.", { "retry-after": "60" });
    return err(502, "upstream_error", "Couldn't identify this photo right now. Try again later.");
  },
};

export class QuotaCounter extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec("CREATE TABLE IF NOT EXISTS counts (k TEXT PRIMARY KEY, day TEXT NOT NULL, n INTEGER NOT NULL)");
    this.sql.exec("CREATE TABLE IF NOT EXISTS hits (model TEXT NOT NULL, t INTEGER NOT NULL)");
  }

  get(k) {
    const row = this.sql.exec("SELECT n FROM counts WHERE k = ?", k).toArray()[0];
    return row ? row.n : 0;
  }

  bump(k, day, delta) {
    this.sql.exec("INSERT INTO counts (k, day, n) VALUES (?, ?, ?) ON CONFLICT(k) DO UPDATE SET n = MAX(0, n + ?)", k, day, Math.max(0, delta), delta);
  }

  prune(day) {
    this.sql.exec("DELETE FROM counts WHERE day <> ?", day);
    this.sql.exec("DELETE FROM hits WHERE t < ?", Date.now() - 60000);
  }

  modelFree(day, model, dayCap, minuteCap) {
    if (this.get(`m:${day}:${model}`) >= dayCap) return "day";
    const recent = this.sql.exec("SELECT COUNT(*) AS c FROM hits WHERE model = ? AND t >= ?", model, Date.now() - 60000).toArray()[0].c;
    if (recent >= minuteCap) return "minute";
    return null;
  }

  takeModel(day, model) {
    this.bump(`m:${day}:${model}`, day, 1);
    this.sql.exec("INSERT INTO hits (model, t) VALUES (?, ?)", model, Date.now());
  }

  reserve({ day, user, models, userLimit, modelDayCap, modelMinuteCap }) {
    this.prune(day);
    const uk = `u:${day}:${user}`;
    const used = this.get(uk);
    if (used >= userLimit) return { ok: false, reason: "user_limit", limit: userLimit };
    let sawMinute = false;
    for (const model of models) {
      const block = this.modelFree(day, model, modelDayCap, modelMinuteCap);
      if (!block) {
        this.takeModel(day, model);
        this.bump(uk, day, 1);
        return { ok: true, model, remaining: userLimit - used - 1 };
      }
      if (block === "minute") sawMinute = true;
    }
    return { ok: false, reason: sawMinute ? "busy" : "daily_cap" };
  }

  reserveModel({ day, model, modelDayCap, modelMinuteCap }) {
    if (this.modelFree(day, model, modelDayCap, modelMinuteCap)) return { ok: false };
    this.takeModel(day, model);
    return { ok: true };
  }

  release({ day, user }) {
    this.bump(`u:${day}:${user}`, day, -1);
    return { ok: true };
  }
}
