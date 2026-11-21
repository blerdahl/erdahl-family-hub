#!/usr/bin/env python3
"""Build the free BrightDoor legal/support site into site/dist.

Sources: docs/privacy.md and docs/terms.md (the single source of truth),
plus the support/index text below. Deploy (Cloudflare Pages, free plan):
    python3 site/build.py
    npx wrangler pages deploy site/dist --project-name brightdoorapp --branch main
Needs: pip install markdown
"""
import html, pathlib, re, shutil
import markdown

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "site" / "dist"
SUPPORT_EMAIL = "brightdoorapp@gmail.com"

CSS = """
:root{--cream:#F7F2EA;--slate:#3E4A52;--sage:#7B9E7F;--line:#E4DCCF}
@media (prefers-color-scheme:dark){:root{--cream:#1E2428;--slate:#E9E4DA;--line:#3A444A}}
*{box-sizing:border-box}body{margin:0;background:var(--cream);color:var(--slate);
font:17px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif}
main{max-width:760px;margin:0 auto;padding:32px 20px 64px}
header{display:flex;align-items:center;gap:10px;margin-bottom:24px}
header a{color:inherit;text-decoration:none;font:600 26px/1 Georgia,"Times New Roman",serif}
nav{margin-left:auto;display:flex;gap:16px;font-size:15px}nav a{color:var(--sage);font:inherit}
h1{font-family:Georgia,"Times New Roman",serif;font-weight:600;line-height:1.2}
a{color:var(--sage)}table{border-collapse:collapse;width:100%;font-size:15px}
th,td{border:1px solid var(--line);padding:8px;text-align:left;vertical-align:top}
footer{margin-top:48px;font-size:14px;opacity:.75}
"""

def page(title, body_html):
    return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title><style>{CSS}</style></head>
<body><main>
<header><a href="/">BrightDoor</a><nav><a href="/privacy">Privacy</a><a href="/terms">Terms</a><a href="/support">Support</a></nav></header>
{body_html}
<footer>&copy; 2026 Ben Erdahl &middot; <a href="mailto:{SUPPORT_EMAIL}">{SUPPORT_EMAIL}</a></footer>
</main></body></html>
"""

def md_to_html(text):
    # Links between the docs point at the hosted pages instead of .md files.
    text = re.sub(r"\]\((privacy|terms)\.md\)", r"](/\1)", text)
    return markdown.markdown(text, extensions=["tables"])

def write(name, title, body):
    d = OUT if name == "index" else OUT / name
    d.mkdir(parents=True, exist_ok=True)
    (d / "index.html").write_text(page(title, body))

HOME = f"""
<h1>BrightDoor</h1>
<p>A calm family organizer for iPhone and iPad. Groceries and household goods, to-dos,
the week's schedule, and your baby's log, together, in your own iCloud.</p>
<p>BrightDoor is offered by <strong>Ben Erdahl</strong>.
Questions: <a href="mailto:{SUPPORT_EMAIL}">{SUPPORT_EMAIL}</a>.</p>
<h2>Private by design</h2>
<ul>
<li>No BrightDoor accounts, and no company database of your family's information.</li>
<li>Lists, logs, and milestone photos stay in your own iCloud, shared only with people you invite.</li>
<li>The on-device Ask assistant uses Apple Intelligence on your iPhone. Your questions stay on the phone.</li>
<li>The one exception: a pantry photo you choose so the app can identify food is sent through BrightDoor's relay to Google. You can add items by typing or by scanning a barcode instead.</li>
<li>Location is used only for the Home weather card, and only if you allow it.</li>
<li>No ads, no tracking, and no third-party analytics.</li>
</ul>
<p>The full details are in the <a href="/privacy">Privacy Policy</a>.</p>
<h2>BrightDoor Premium (optional)</h2>
<p>Monthly is $7.99, yearly is $49.99 with a 14-day free trial, or $119.99 once for lifetime access.
Everyday logging, lists, the calendar, partner sharing, charts, milestones, and export stay free.
See the <a href="/terms">Terms of Use</a> for subscription details, or <a href="/support">Support</a> if you need help.</p>
"""

SUPPORT = f"""
<h1>BrightDoor support</h1>
<p>BrightDoor is a shared household and baby organizer for iPhone and iPad: groceries and household
goods, pantry, your own lists, chores, a family calendar, and baby logs, synced through your own iCloud.</p>
<p>BrightDoor is offered by <strong>Ben Erdahl</strong>.
Questions, problems, or ideas? Email <a href="mailto:{SUPPORT_EMAIL}">{SUPPORT_EMAIL}</a>.
Please include your iPhone model and what you were trying to do.</p>
<h2>Common questions</h2>
<p><strong>Where is my data?</strong> In your own iCloud account. BrightDoor has no accounts and
doesn't keep your family's data on its own servers. See the <a href="/privacy">Privacy Policy</a>.</p>
<p><strong>Does BrightDoor send anything off my phone?</strong> Lists and logs stay in your iCloud.
Ask runs on the device. Location is sent to Apple only for the Home weather card, if you allow it.
A pantry photo you choose to identify food is sent through BrightDoor's relay to Google, along with
a random install ID used only to limit how many photo checks an install can make in a day.
Barcodes you scan are looked up in the free Open Food Facts database.</p>
<p><strong>How do I delete my data?</strong> In the app, open Settings and tap <em>Delete all my data</em>.</p>
<p><strong>How much is BrightDoor Premium?</strong> $7.99 a month, $49.99 a year with a 14-day free trial,
or $119.99 once for lifetime access. Everyday logging, lists, the calendar, partner sharing, charts,
milestones, and export stay free. Current prices are always shown in the app before you buy
and may vary by region. See the <a href="/terms">Terms of Use</a>.</p>
<p><strong>How do I cancel Premium?</strong> Open iOS Settings, tap your name, then Subscriptions.
Deleting the BrightDoor app does not cancel a subscription.</p>
"""

def main():
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    write("privacy", "BrightDoor Privacy Policy", md_to_html((ROOT / "docs/privacy.md").read_text()))
    write("terms", "BrightDoor Terms of Use", md_to_html((ROOT / "docs/terms.md").read_text()))
    write("support", "BrightDoor Support", SUPPORT)
    write("index", "BrightDoor", HOME)
    print("built", OUT)

if __name__ == "__main__":
    main()
