#!/usr/bin/env python3
"""Build the BrightDoor marketing, legal, and support site into site/dist.

Sources:
  - site/src/home.html, site/src/styles.css, site/src/app.js
  - site/assets/*
  - docs/privacy.md and docs/terms.md (single source of truth, text kept intact)

Deploy (Cloudflare Pages, free plan):
    python3 site/build.py
    cd site && npx wrangler pages deploy dist --project-name brightdoorapp --branch main
Needs: pip install markdown. The waitlist function and KV binding live in
site/functions and site/wrangler.toml, so deploy from the site/ directory.
"""
import hashlib
import html
import pathlib
import re
import shutil
import markdown

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE_SRC = ROOT / "site" / "src"
ASSETS_SRC = ROOT / "site" / "assets"
OUT = ROOT / "site" / "dist"
SUPPORT_EMAIL = "brightdoorapp@gmail.com"
BASE_URL = "https://brightdoorapp.com"


def nav_html(active: str) -> str:
    def current(name: str) -> str:
        return ' aria-current="page"' if active == name else ""

    return f"""
<header class="site-header">
  <div class="container nav-inner">
    <a class="brand-mark" href="/">
      <img src="/assets/app-icon.png" alt="BrightDoor icon" width="36" height="36">
      <span class="brand-wordmark">BrightDoor</span>
    </a>
    <nav class="nav-links" aria-label="Primary">
      <a href="/#features">Features</a>
      <a href="/#ecosystem">Watch &amp; Widgets</a>
      <a href="/#pricing">Pricing</a>
      <a href="/#waitlist">Waitlist</a>
      <a href="/privacy"{current("privacy")}>Privacy</a>
      <a href="/terms"{current("terms")}>Terms</a>
      <a href="/support"{current("support")}>Support</a>
    </nav>
    <div class="nav-actions">
      <button id="theme-toggle" class="theme-toggle" type="button" aria-label="Switch theme" title="Switch theme">
        <svg class="icon-moon" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>
        <svg class="icon-sun" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" style="display:none;" aria-hidden="true"><circle cx="12" cy="12" r="5"/><line x1="12" y1="1" x2="12" y2="3"/><line x1="12" y1="21" x2="12" y2="23"/><line x1="4.22" y1="4.22" x2="5.64" y2="5.64"/><line x1="18.36" y1="18.36" x2="19.78" y2="19.78"/><line x1="1" y1="12" x2="3" y2="12"/><line x1="21" y1="12" x2="23" y2="12"/><line x1="4.22" y1="19.78" x2="5.64" y2="18.36"/><line x1="18.36" y1="5.64" x2="19.78" y2="4.22"/></svg>
      </button>
      <a class="nav-pill" href="/#waitlist">Join the waitlist</a>
      <button id="nav-menu-btn" class="nav-menu-btn" type="button" aria-label="Toggle menu" aria-expanded="false" aria-controls="mobile-drawer">
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><line x1="4" y1="7" x2="20" y2="7"/><line x1="4" y1="12" x2="20" y2="12"/><line x1="4" y1="17" x2="20" y2="17"/></svg>
      </button>
    </div>
  </div>
  <div id="mobile-drawer" class="mobile-drawer">
    <a href="/#features">Features</a>
    <a href="/#ecosystem">Watch &amp; Widgets</a>
    <a href="/#pricing">Pricing</a>
    <a href="/#waitlist">Waitlist</a>
    <a href="/privacy">Privacy Policy</a>
    <a href="/terms">Terms of Use</a>
    <a href="/support">Support</a>
  </div>
</header>
"""


FOOTER_HTML = f"""
<footer class="site-footer">
  <div class="container">
    <div class="footer-inner">
      <a class="brand-mark" href="/">
        <img src="/assets/app-icon.png" alt="" width="30" height="30">
        <span class="brand-wordmark" style="font-size:18px;">BrightDoor</span>
      </a>
      <div class="footer-links">
        <a href="/#features">Features</a>
        <a href="/#pricing">Pricing</a>
        <a href="/#waitlist">Waitlist</a>
        <a href="/privacy">Privacy</a>
        <a href="/terms">Terms</a>
        <a href="/support">Support</a>
        <a href="mailto:{SUPPORT_EMAIL}">{SUPPORT_EMAIL}</a>
      </div>
    </div>
    <p class="footer-legal">
      &copy; 2026 JBJ Technologies LLC. BrightDoor is a product of JBJ Technologies LLC. iPhone, iPad, Apple Watch, iCloud, Apple Reminders, Apple Calendar, Apple Intelligence, and Siri are trademarks of Apple Inc.
    </p>
    <p class="footer-legal footer-contact">
      Questions? Email <a href="mailto:{SUPPORT_EMAIL}">{SUPPORT_EMAIL}</a> &middot; Chicago, Illinois
    </p>
  </div>
</footer>
"""


def render_page(
    *,
    title: str,
    description: str,
    canonical_path: str,
    active_nav: str,
    body_html: str,
    css_hash: str,
    js_hash: str,
) -> str:
    canonical = f"{BASE_URL}{canonical_path}"
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title>
<meta name="description" content="{html.escape(description)}">
<meta name="theme-color" content="#F7F1E8" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#1C1F1B" media="(prefers-color-scheme: dark)">
<link rel="canonical" href="{html.escape(canonical)}">
<link rel="icon" type="image/svg+xml" href="/assets/favicon.svg">
<link rel="icon" type="image/png" sizes="64x64" href="/assets/favicon.png">
<link rel="apple-touch-icon" sizes="180x180" href="/assets/apple-touch-icon.png">
<meta property="og:type" content="website">
<meta property="og:site_name" content="BrightDoor">
<meta property="og:title" content="{html.escape(title)}">
<meta property="og:description" content="{html.escape(description)}">
<meta property="og:url" content="{html.escape(canonical)}">
<meta property="og:image" content="{BASE_URL}/assets/og-image.png">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="{html.escape(title)}">
<meta name="twitter:description" content="{html.escape(description)}">
<meta name="twitter:image" content="{BASE_URL}/assets/og-image.png">
<link rel="stylesheet" href="/assets/styles.css?v={css_hash}">
</head>
<body>
{nav_html(active_nav)}
<main>
{body_html}
</main>
{FOOTER_HTML}
<script src="/assets/app.js?v={js_hash}" defer></script>
</body>
</html>
"""


def md_to_html(text: str) -> str:
    text = re.sub(r"\]\((privacy|terms)\.md\)", r"](/\1)", text)
    return markdown.markdown(text, extensions=["tables"])


def doc_shell(inner_html: str) -> str:
    return f'<div class="doc-wrap"><div class="container"><article class="doc-shell">{inner_html}</article></div></div>'


SUPPORT_HTML = doc_shell(f"""
<h1>BrightDoor Support</h1>
<p>BrightDoor is a shared household and baby organizer for iPhone, iPad, and Apple Watch: groceries and household goods, pantry, your own lists, chores, a family calendar, baby logs, and on-device Ask &mdash; synced through your own iCloud.</p>
<p>BrightDoor is a product of <strong>JBJ Technologies LLC</strong>, Chicago, Illinois. Coming soon to the App Store.</p>

<div class="support-grid">
  <div class="support-tile">
    <h3>Email Support</h3>
    <p>Questions, bugs, or feedback? Email <a href="mailto:{SUPPORT_EMAIL}">{SUPPORT_EMAIL}</a>. Please include your iPhone model and what you were trying to do.</p>
  </div>
  <div class="support-tile">
    <h3>Privacy &amp; Terms</h3>
    <p>Read how BrightDoor stores data in your own iCloud in our <a href="/privacy">Privacy Policy</a> and <a href="/terms">Terms of Use</a>.</p>
  </div>
</div>

<h2>Common questions</h2>
<p><strong>Where is my data?</strong> In your own iCloud account. BrightDoor has no accounts and doesn&rsquo;t keep your family&rsquo;s data on its own servers. See the <a href="/privacy">Privacy Policy</a>.</p>
<p><strong>Does BrightDoor send anything off my phone?</strong> Lists and logs stay in your iCloud. Ask runs on the device using Apple Intelligence. Location is sent to Apple only for the Home weather card, if you allow it. A pantry photo you choose to identify food is sent through BrightDoor&rsquo;s relay to Google, along with a random install ID used only to limit how many photo checks an install can make in a day. Barcodes you scan are looked up in the free Open Food Facts database.</p>
<p><strong>How do I export or delete my data?</strong> In the app, open Settings and tap <em>Export my data</em> for a JSON file, or tap <em>Delete all my data</em> to remove BrightDoor&rsquo;s CloudKit, Reminders, and Calendar data.</p>
<p><strong>How much is BrightDoor Premium?</strong> $49.99 a year with a 14-day free trial, $7.99 a month, or $119.99 once for lifetime access. Everyday logging, lists, the full calendar, partner sharing, charts, milestones, and export stay free. Current prices are always shown in the app before you buy and may vary by region. See the <a href="/terms">Terms of Use</a>.</p>
<p><strong>How do I cancel Premium?</strong> Open iOS Settings, tap your name, then Subscriptions. Deleting the BrightDoor app does not cancel a subscription.</p>
""")


def write_route(name: str, html_text: str) -> None:
    d = OUT if name == "index" else OUT / name
    d.mkdir(parents=True, exist_ok=True)
    (d / "index.html").write_text(html_text, encoding="utf-8")


def main() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)

    out_assets = OUT / "assets"
    shutil.copytree(ASSETS_SRC, out_assets)

    css_text = (SITE_SRC / "styles.css").read_text(encoding="utf-8")
    js_text = (SITE_SRC / "app.js").read_text(encoding="utf-8")
    (out_assets / "styles.css").write_text(css_text, encoding="utf-8")
    (out_assets / "app.js").write_text(js_text, encoding="utf-8")

    css_hash = hashlib.sha256(css_text.encode()).hexdigest()[:8]
    js_hash = hashlib.sha256(js_text.encode()).hexdigest()[:8]

    home_body = (SITE_SRC / "home.html").read_text(encoding="utf-8")
    privacy_body = doc_shell(md_to_html((ROOT / "docs/privacy.md").read_text(encoding="utf-8")))
    terms_body = doc_shell(md_to_html((ROOT / "docs/terms.md").read_text(encoding="utf-8")))

    write_route(
        "index",
        render_page(
            title="BrightDoor — Calm Household & Baby Organizer for iPhone",
            description="Groceries and household goods, to-dos, shared calendar, baby logs, widgets, Apple Watch, and on-device Ask — synced privately in your own iCloud.",
            canonical_path="/",
            active_nav="home",
            body_html=home_body,
            css_hash=css_hash,
            js_hash=js_hash,
        ),
    )
    write_route(
        "privacy",
        render_page(
            title="BrightDoor Privacy Policy",
            description="How BrightDoor keeps your family's lists, calendar, and baby logs in your own iCloud with no accounts and no tracking.",
            canonical_path="/privacy",
            active_nav="privacy",
            body_html=privacy_body,
            css_hash=css_hash,
            js_hash=js_hash,
        ),
    )
    write_route(
        "terms",
        render_page(
            title="BrightDoor Terms of Use",
            description="Terms of Use and BrightDoor Premium subscription details for BrightDoor.",
            canonical_path="/terms",
            active_nav="terms",
            body_html=terms_body,
            css_hash=css_hash,
            js_hash=js_hash,
        ),
    )
    write_route(
        "support",
        render_page(
            title="BrightDoor Support",
            description="Get help with BrightDoor, check common questions, or contact support.",
            canonical_path="/support",
            active_nav="support",
            body_html=SUPPORT_HTML,
            css_hash=css_hash,
            js_hash=js_hash,
        ),
    )
    print("built", OUT)


if __name__ == "__main__":
    main()
