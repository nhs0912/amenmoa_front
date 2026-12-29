"""Run against landing/serve.py with PREVIEW_HTML set."""
from pathlib import Path
from xml.etree import ElementTree
from playwright.sync_api import sync_playwright
import json

root = Path(__file__).resolve().parent.parent / 'build' / 'landing'
urls = {n.text for n in ElementTree.parse(root/'sitemap.xml').findall('.//{*}loc')}
assert urls == {'https://www.amenmoa.com/'+p for p in ('en','ko','','ko/prayer-room','en/prayer-room','ko/prayer-timer','en/prayer-timer','ja','ja/prayer-room','ja/prayer-timer')}
assert 'Sitemap: https://www.amenmoa.com/sitemap.xml' in (root/'robots.txt').read_text()
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path='/usr/bin/chromium',args=['--no-sandbox'])
    base = 'http://127.0.0.1:8091'
    for js in (False, True):
        page = browser.new_page(java_script_enabled=js,locale='ko-KR')
        events = []
        page.on('request',lambda r: events.append(r.post_data) if r.method=='POST' else None)
        for lang in ('ko','en','ko/prayer-room','en/prayer-room','ko/prayer-timer','en/prayer-timer','ja','ja/prayer-room','ja/prayer-timer'):
            page.goto(base+'/'+lang)
            assert page.title() and page.locator('h1').inner_text()
            for field in ['name=description','property="og:title"','property="og:image"','property="og:description"','name="twitter:card"']:
                assert page.locator('meta['+field+']').get_attribute('content')
            assert page.locator('link[hreflang]').count()==4
            assert page.locator('link[rel=canonical]').get_attribute('href').endswith('/'+lang)
            schema = json.loads(page.locator('script[type="application/ld+json"]').text_content())
            types = {item['@type'] for item in schema.get('@graph', [schema])}
            assert 'WebApplication' in types
            if '/' not in lang:
                assert {'WebSite', 'Organization'} <= types
            assert page.locator('.actions[data-nosnippet] a').count() == 2
            assert page.locator('meta[name=robots]').count() == 0
            assert page.locator('article').count()==3
            for width in (320,390,768,1440):
                page.set_viewport_size({'width':width,'height':820})
                assert page.evaluate('document.documentElement.scrollWidth')==width
        if js:
            page.goto(base+'/')
            page.wait_for_url('**/ko')
            page.click('nav a[lang=en]')
            page.wait_for_url('**/en')
            page.goto(base+'/')
            page.wait_for_url('**/en')
            page.evaluate("document.querySelector('.actions a').addEventListener('click',e=>e.preventDefault())")
            page.click('.actions a:first-child')
            page.wait_for_timeout(200)
            assert set(events)=={'landing_view','cta_start_click'}
        page.goto(base+'/invite/demo')
        assert page.locator('.cta').get_attribute('href').startswith('https://app.amenmoa.com/#invite=')
        for width in (320,390,768):
            page.set_viewport_size({'width':width,'height':820})
            assert page.evaluate('document.documentElement.scrollWidth')==width
            assert page.locator('.cta').is_visible()
        print('HTML, SEO, links, layout OK. JS:',js)
        page.close()
    # Stub only the Flutter response. Run the actual root selection and app bootstrap scripts.
    import re
    html = (root.parent/'web/index.html').read_text()
    scripts = re.findall(r'<script>(.*?)</script>', html, re.S)
    assert 'amenmoa.discovery' in scripts[0]
    for setup, query in [
        ("localStorage.setItem('amenmoa.lastOpenedRelease','dev')", ''),
        ("Object.defineProperty(navigator,'standalone',{value:true})", ''),
        ('', '?notifications=1&notification=42'),
        ('', '?code=sample'),
        ('', '#type=recovery&access_token=sample'),
    ]:
        page = browser.new_page()
        page.add_init_script(setup or 'void 0')
        page.route('**/index.html*', lambda route: route.fulfill(content_type='text/html',
            body='<base href="/"><script>'+scripts[0]+'</script><div id="app"></div>'))
        page.goto(base+'/'+query)
        page.wait_for_selector('#app',state='attached',timeout=3500)
        assert page.url == base+'/'+query, page.url
        if setup:
            page.goto(base+'/ko')
            assert page.locator('.actions a').first.get_attribute('href') == '/index.html#start'
            page.goto(base+'/invite/demo')
            page.click('.cta')
            page.wait_for_selector('#app',state='attached')
            assert page.evaluate("sessionStorage.getItem('amenmoa.discovery')") == 'invite='+'a'*43
            assert page.url == base+'/'
        page.close()
    print('Returning user, PWA, notification, OAuth, recovery and invite routing OK')
    browser.close()
