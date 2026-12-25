/**
 * Beta invite email for new waitlist signups.
 *
 * SENDING IS OFF. BETA_INVITE_ENABLED stays false until Ben approves the copy
 * and a sending service is set up. While it is false, nothing is sent and each
 * new signup is stored with betaEmail: "off".
 *
 * Sending method this is written for: Cloudflare Email Service, through a
 * Pages binding named EMAIL (env.EMAIL.send). That needs the domain onboarded
 * for Email Sending (adds DNS records) and the Workers Paid plan to email
 * anyone who isn't a verified address on the account.
 */

export const BETA_INVITE_ENABLED = false;

export const TESTFLIGHT_URL = "https://testflight.apple.com/join/JDc8qmgW";
export const BETA_SPOT_LIMIT = 15;
const FROM = { email: "hello@brightdoorapp.com", name: "BrightDoor" };
const REPLY_TO = "brightdoorapp@gmail.com";
const COUNTER_KEY = "meta:beta_invites_sent";

// Sent while beta spots may still be open.
export const INVITE_EMAIL = {
  subject: "You're on the BrightDoor waitlist. Want to try the beta?",
  text: `Hi there,

Thanks for joining the BrightDoor waitlist.

If you'd like to try BrightDoor before it's out, we're letting a few families into the beta. It's for iPhone, and you'll need Apple's free TestFlight app first.

Join the beta: ${TESTFLIGHT_URL}

Beta spots are limited. If the link says the beta is full, no worries. You're still on the waitlist, and we'll email you when there's more to share.

BrightDoor

Don't want these emails? Just reply and we'll take you off the list.
`,
};

// Sent once 15 beta invites have already gone out.
export const WAITLIST_FULL_EMAIL = {
  subject: "You're on the BrightDoor waitlist",
  text: `Hi there,

Thanks for joining the BrightDoor waitlist.

We've already sent out the beta invites, so you're on the waitlist for now. We'll email you when there's more to share, including how to get 50% off your first year.

BrightDoor

Don't want these emails? Just reply and we'll take you off the list.
`,
};

function escapeHtml(s) {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function toHtml(text, withLink) {
  const paragraphs = text.trim().split(/\n\n/).map((p) => {
    let safe = escapeHtml(p).replace(/\n/g, "<br>");
    if (withLink) {
      safe = safe.replace(
        `Join the beta: ${escapeHtml(TESTFLIGHT_URL)}`,
        `<a href="${TESTFLIGHT_URL}" style="display:inline-block;padding:10px 18px;background:#4E7058;color:#fff;border-radius:8px;text-decoration:none;font-weight:600">Join the beta</a>`
      );
    }
    return `<p>${safe}</p>`;
  });
  return `<div style="font-family:-apple-system,Helvetica,Arial,sans-serif;font-size:16px;line-height:1.5;color:#222">${paragraphs.join("")}</div>`;
}

async function invitesSent(env) {
  const raw = await env.WAITLIST.get(COUNTER_KEY);
  const n = parseInt(raw || "0", 10);
  return Number.isFinite(n) ? n : 0;
}

/**
 * Returns a short status string that gets stored on the signup record:
 *   off | invite_sent | waitlist_sent | no_provider | failed
 */
export async function maybeSendBetaEmail(env, email) {
  if (!BETA_INVITE_ENABLED) return "off";
  if (!env.EMAIL || typeof env.EMAIL.send !== "function") return "no_provider";

  try {
    const sent = await invitesSent(env);
    const spotsMayBeOpen = sent < BETA_SPOT_LIMIT;
    const copy = spotsMayBeOpen ? INVITE_EMAIL : WAITLIST_FULL_EMAIL;
    await env.EMAIL.send({
      to: email,
      from: FROM,
      replyTo: REPLY_TO,
      subject: copy.subject,
      text: copy.text,
      html: toHtml(copy.text, spotsMayBeOpen),
    });
    if (spotsMayBeOpen) {
      await env.WAITLIST.put(COUNTER_KEY, String(sent + 1));
    }
    return spotsMayBeOpen ? "invite_sent" : "waitlist_sent";
  } catch (_err) {
    // A failed email must never fail the signup.
    return "failed";
  }
}
