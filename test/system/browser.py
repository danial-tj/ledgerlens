"""Exercise the local demo with a real browser. Use a disposable database."""
import argparse
import re
import time
from pathlib import Path
from urllib.parse import urlparse

from playwright.sync_api import expect, sync_playwright


def check(page, count, total, pending, events):
    expect(page.locator("[data-total].metric, .metric [data-total]")).to_have_attribute("data-total", str(total))
    expect(page.locator(".entry-row")).to_have_count(count)
    expect(page.locator(".provisional")).to_have_count(int(pending))
    expect(page.locator(".review .chip")).to_have_text("1 pending" if pending else "Clear")
    expect(page.locator(".review .choice")).to_have_count(2 if pending else 0)
    matter = page.locator("body").get_attribute("data-matter")
    draft = page.request.get(f"{BASE}/api/v1/matters/{matter}/draft").json()
    assert len(draft["audit_events"]) == events, draft
    assert draft["total_cents"] == total and draft["provisional"] == pending
    assert draft["under_review_cents"] == (4500 if pending else 0)
    print(f"{count} saved | {int(pending)} pending | CAD {total/100:.2f} | {events} events")
    return draft


def button(page, name):
    return page.get_by_role("button", name=name, exact=True)


def navigate(page, name):
    with page.expect_navigation(wait_until="load"):
        button(page, name).click()


def run_demo(page, decision, record=False):
    def pause(seconds):
        if record:
            time.sleep(seconds)

    page.goto(BASE + "/", wait_until="networkidle")
    pause(3)
    button(page, "Run demo").click()
    pause(4)
    navigate(page, "Start demo")
    check(page, 0, 0, False, 0)
    pause(4)
    navigate(page, "Save A & drop response")
    a = check(page, 1, 4500, False, 1)
    pause(5)
    navigate(page, "Retry A twice")
    assert check(page, 1, 4500, False, 1) == a
    pause(5)
    navigate(page, "Save B")
    check(page, 2, 9000, False, 2)
    pause(4)
    navigate(page, "Save C")
    check(page, 3, 13500, True, 3)
    pause(5)
    navigate(page, "Switch to reviewer")
    expect(page.locator(".actor small")).to_have_text("Reviewer")
    pause(3)
    reason = "Same phone call recorded twice." if decision == "exclude" else "Two distinct services were provided."
    page.locator('textarea[name="reason"]').press_sequentially(reason, delay=90 if record else 0)
    expect(page.locator("#preview")).to_have_text("$90.00")
    pause(3)
    button(page, "Exclude selected entry" if decision == "exclude" else "Keep both").click()
    expect(page.locator("#confirm-summary")).to_contain_text("$90.00" if decision == "exclude" else "$135.00")
    pause(4)
    navigate(page, "Confirm decision")
    total = 9000 if decision == "exclude" else 13500
    saved = check(page, 3, total, False, 4)
    assert saved["audit_events"][0]["reason"] == reason
    expect(page.locator(".receipt")).to_contain_text(reason)
    pause(4)
    page.reload()
    pause(3)
    navigate(page, "Replay C")
    expect(page.locator(".actor small")).to_have_text("Timekeeper")
    assert check(page, 3, total, False, 4) == saved
    pause(4)
    button(page, "Finish").click()
    if decision == "exclude":
        page.locator("#status").select_option("excluded")
        expect(page.locator(".entry-row:visible")).to_have_count(1)
        pause(2)
        page.locator("#status").select_option("all")
    page.get_by_role("link", name="View audit trail").click()
    expect(page.locator(".events li")).to_have_count(4)
    expect(page.locator(".events li").first).to_contain_text(reason)
    pause(5)


def check_extended(page, record=False):
    page.get_by_role("link", name="Model lab").click()
    expect(page.locator("#prediction")).to_have_text("Flag · 0.990")
    expect(page.locator("#exact")).to_have_text("No match")
    expect(page.locator('[data-feature="containment"] output')).to_have_text("+10.48")
    expect(page.locator('[data-feature="note_similarity"] output')).to_have_text("-3.92")
    expect(page.locator("[data-logit]")).to_have_text("+4.55")
    if record:
        time.sleep(5)
    page.locator("#delay").focus()
    page.keyboard.press("End")
    expect(page.locator("#prediction")).to_have_text("Not scored")
    expect(page.locator(".score-parts")).to_be_hidden()
    if record:
        time.sleep(3)
    page.keyboard.press("Home")
    expect(page.locator("#exact")).to_have_text("Flag for review")
    expect(page.locator(".score-parts")).to_be_visible()
    if record:
        time.sleep(3)
        return
    page.locator(".profile summary").click()
    page.get_by_role("button", name=re.compile("Maya Patel")).click()
    page.get_by_role("link", name="Invoices", exact=True).click()
    navigate(page, "Create invoice draft")
    expect(page.locator(".inset").nth(1)).to_contain_text("$135.00")
    page.locator('input[name="memo"]').first.fill("Client copy")
    page.locator("button", has_text="Save memo").first.click()
    expect(page.locator(".inset").nth(1)).to_contain_text("Version 2")
    page.get_by_role("link", name="Imports", exact=True).click()
    for _ in range(2):
        navigate(page, "Import sample activities")
        expect(page.get_by_text("Interval unknown", exact=False)).to_have_count(1)
    page.get_by_role("link", name="Open review desk").click()
    expect(page.locator(".entry-row", has_text="Fixture")).to_have_count(2)
    page.locator(".profile summary").click()
    page.locator(".profile").get_by_role("button", name=re.compile("Alex Morgan")).click()
    expect(page.locator(".actor small")).to_have_text("Timekeeper")
    print("PASS interactive model, immutable invoice version and fixture reimport")


def check_manual_and_mobile(page):
    page.goto(BASE + "/")
    page.locator(".matters summary").click()
    page.get_by_text("Trademark filing", exact=True).click()
    page.set_viewport_size({"width": 390, "height": 850})
    count = page.locator(".entry-row").count()
    button(page, "Log time").click()
    page.get_by_label("Work description").fill("Check filing details")
    page.locator('[name="start"]').fill("2027-01-12T16:07:00")
    page.locator('[name="end"]').fill("2027-01-12T16:30:00")
    navigate(page, "Save entry")
    expect(page.locator(".entry-row")).to_have_count(count + 1)
    last = page.locator(".entry-row", has_text="Check filing details").last
    expect(last.locator(".amount")).to_have_text("$69.00")
    assert last.locator(".amount").bounding_box()["height"] < 28
    last.locator("button").click()
    expect(page.locator("dialog[open]")).to_contain_text("23 min")
    page.keyboard.press("Escape")
    for width in [360, 390, 768, 1024, 1440]:
        page.set_viewport_size({"width": width, "height": 840})
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth")
    page.locator(".profile summary").click()
    page.get_by_role("button", name=re.compile("Sam Lee")).click()
    expect(page.locator("h1")).to_have_text("Lease renewal")
    expect(page.locator(".entry-row")).to_have_count(0)
    assert "Check filing details" not in page.locator("body").inner_text()
    print("PASS manual entry, mobile amounts, responsive layout, keyboard and workspace switch")


def check_workspace(page):
    page.locator(".profile summary").click()
    page.get_by_role("button", name=re.compile("Maya Patel")).click()
    button(page, "Run demo").click()
    navigate(page, "Start demo")
    button(page, "Leave walkthrough").click()
    navigate(page, "Load sample entries")
    check(page, 3, 13500, True, 3)
    expect(page.locator(".actor small")).to_have_text("Reviewer")
    expect(page.locator(".track-row.selected")).to_have_text("C")
    expect(page.locator(".ruler span")).to_have_text(["09:00", "09:05", "09:10", "09:15"])
    page.locator(".choice").first.click()
    expect(page.locator(".track-row.selected")).to_have_text("A")
    expect(page.locator("#preview")).to_have_text("$90.00")
    page.keyboard.press("Control+b")
    expect(page.locator("#rail")).to_be_hidden()
    page.keyboard.press("Control+b")
    expect(page.locator("#rail")).to_be_visible()
    page.keyboard.press("?")
    expect(page.locator("#shortcuts")).to_be_visible()
    page.keyboard.press("Escape")
    for width in [320, 375, 390, 600, 768, 951, 1024, 1141, 1280, 1440]:
        page.set_viewport_size({"width": width, "height": 800})
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth"), width
        if width == 390:
            button(page, "Toggle navigation").click()
            expect(page.locator("#rail")).to_be_visible()
            page.keyboard.press("Escape")
            expect(page.locator("#rail")).to_be_hidden()
            page.locator(".mobile-review").click()
            expect(page.locator(".review h2")).to_be_in_viewport()
    page.keyboard.press("Control+k")
    page.locator("#query").fill("no such matter")
    expect(page.locator(".results-list p")).to_be_visible()
    page.locator("#query").fill("MAT-1043")
    page.keyboard.press("ArrowDown")
    page.keyboard.press("Enter")
    expect(page.locator("h1")).to_have_text("Trademark filing")
    print("PASS sample shortcut, overlap selection, keyboard search, navigation and review at 10 widths")

    page.keyboard.press("Control+k")
    page.locator("#query").fill("Client call")
    page.keyboard.press("Enter")
    expect(page.locator("h1")).to_have_text("Billing history")
    expect(page.locator(".history-row")).to_have_count(3)
    page.locator("#from").fill("2027-01-13")
    navigate(page, "Search history")
    expect(page.locator(".history-row")).to_have_count(0)
    page.locator("#from").fill("2027-01-12")
    page.locator("#to").fill("2027-01-12")
    navigate(page, "Search history")
    expect(page.locator(".history-row")).to_have_count(3)
    for width in [320, 390, 768, 1024, 1440]:
        page.set_viewport_size({"width": width, "height": 850})
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth"), width
    page.locator(".history-row").first.click()
    expect(page.locator(".entry-row:target")).to_be_visible()
    page.get_by_role("link", name="Imports", exact=True).click()
    navigate(page, "Try Clio sample")
    expect(page.locator(".clio-import .invoice-line")).to_have_count(2)
    expect(page.get_by_role("link", name="Canadian trial")).to_have_attribute(
        "href", "https://www.clio.com/en-ca/signup-select/?product=manage")
    page.locator(".clio-setup summary").click()
    expect(page.locator(".clio-setup ol")).to_contain_text("http://127.0.0.1:3100/clio/callback")
    for width in [320, 390, 768, 1024, 1440]:
        page.set_viewport_size({"width": width, "height": 850})
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth"), width
    print("PASS search by note and date, open matching row, simulated Clio import and Canadian setup")

    page.get_by_role("link", name="Model lab").click()
    expect(page.locator(".finding")).to_contain_text("189 more")
    for width in [320, 390, 768, 1024, 1440]:
        page.set_viewport_size({"width": width, "height": 1020})
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth"), width
    if args.screens:
        page.screenshot(path=str(args.screens / "model-lab.png"), full_page=True)
    page.locator(".score-parts summary").click()
    expect(page.locator(".part")).to_have_count(7)
    if args.screens:
        page.screenshot(path=str(args.screens / "explanation.png"), full_page=True)
    page.locator("#length").focus()
    page.keyboard.press("End")
    expect(page.locator('[data-feature="duration_gap"] output')).to_have_text("-1.80")
    navigate(page, "Review sample pair")
    expect(page.locator(".advisory")).to_contain_text("Model score")
    expect(page.locator(".overlap")).to_contain_text("12 min overlap")
    expect(page.locator(".provisional")).to_have_count(0)
    expect(page.locator("#preview")).to_have_text("$45.00")
    expect(page.locator(".metric [data-total]")).to_have_attribute("data-total", "9000")
    if args.screens:
        page.screenshot(path=str(args.screens / "suggestion.png"), full_page=True)
    page.locator(".score-parts summary").click()
    expect(page.locator('[data-feature="overlap"] output')).to_have_text("+2.32")
    for width in [320, 390, 768, 1024, 1440]:
        page.set_viewport_size({"width": width, "height": 900})
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth"), width
        assert page.locator(".review").evaluate("el => el.scrollWidth <= el.clientWidth"), width
        if args.screens and width in (390, 1440):
            page.screenshot(path=str(args.screens / f"breakdown-{width}.png"), full_page=True)
    page.get_by_role("link", name="Close scan").click()
    page.get_by_role("link", name="Find similar entries").click()
    page.get_by_label("Decision reason").fill("Check before saving")
    button(page, "Exclude selected entry").click()
    expect(page.locator("#confirm-summary")).to_contain_text("$45.00")
    expect(page.locator("#feedback")).to_have_value("")
    page.locator("#feedback").select_option("duplicate")
    button(page, "Cancel").click()
    expect(page.locator(".metric [data-total]")).to_have_attribute("data-total", "9000")
    print("PASS frozen scorer, optional scan, unchanged draft and decision preview at five widths")
    if args.confirm_feedback:
        # Only on the new database created by bin/ci ledger.
        button(page, "Exclude selected entry").click()
        page.locator("#feedback").select_option("duplicate")
        navigate(page, "Confirm decision")
        expect(page.locator(".metric [data-total]")).to_have_attribute("data-total", "4500")
        page.get_by_role("link", name="Model lab", exact=True).click()
        expect(page.locator(".feedback-summary dd").first).to_have_text("1")
        link = page.get_by_role("link", name="Download labelled pairs")
        exported = page.request.get(BASE + link.get_attribute("href")).json()["rows"]
        assert len(exported) == 1 and exported[0]["label"] == "duplicate"
        assert len(exported[0]["features"]) == 7 and "reason" not in exported[0]
        print("PASS optional feedback, confirmation, workspace counts and numeric export")


def main():
    errors = []
    requests = []
    with sync_playwright() as pw, pw.chromium.launch() as browser:
        options = dict(viewport={"width": 1400, "height": 1040}, timezone_id="UTC")
        if args.record:
            options.update(record_video_dir=str(args.record.parent), record_video_size=options["viewport"])
        context = browser.new_context(**options)
        page = context.new_page()
        page.set_default_timeout(10000)
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.on("response", lambda r: errors.append(f"{r.status} {r.url}") if r.status >= 400 else None)
        page.on("request", lambda req: requests.append(req.post_data_json) if req.url.endswith("/time_entries") else None)
        run_demo(page, "exclude", bool(args.record))
        assert requests[0] == requests[1] == requests[2]
        assert requests[4] == requests[5]
        assert len({d["client_entry_id"] for d in requests}) == 3
        if not args.record:
            run_demo(page, "keep_both")
            check_extended(page)
            check_manual_and_mobile(page)
            check_workspace(page)
        else:
            check_extended(page, True)
        assert not errors, errors
        video = page.video
        context.close()
        if video:
            video.save_as(str(args.record))
            video.delete()
    print("PASS browser smoke")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", default="http://127.0.0.1:3101")
    parser.add_argument("--record", type=Path)
    parser.add_argument("--screens", type=Path)
    parser.add_argument("--confirm-feedback", action="store_true")
    args = parser.parse_args()
    BASE = args.url.rstrip("/")
    if urlparse(BASE).hostname not in ("127.0.0.1", "localhost"):
        raise SystemExit("Use a disposable local Rails server")
    main()
