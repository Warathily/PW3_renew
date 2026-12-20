import sys
from pathlib import Path
from playwright.sync_api import sync_playwright

root = Path(sys.argv[1])
origin = 'https://127.0.0.1:' + sys.argv[2]
with sync_playwright() as pw:
    browser = pw.chromium.launch(headless=True)
    try:
        page = browser.new_page(viewport={'width':390,'height':844},
            ignore_https_errors=True, client_certificates=[dict(
                origin=origin, certPath=root/'clients/phone.pem', keyPath=root/'clients/phone.key')])
        page.set_default_timeout(5000)
        page.goto(origin)
        page.locator('#targets input[value=b]').check()
        page.locator('[name=title]').fill('雨天读书')
        page.locator('textarea').fill('窗外下着雨。')
        page.locator('form button').click()
        card = page.locator('#books article').filter(has_text='雨天读书')
        card.locator('.row input[type=checkbox]').check()
        card.locator('button').last.click()
        page.get_by_text('置顶 · 雨天读书').wait_for()
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
    finally:
        browser.close()
