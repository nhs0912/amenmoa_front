"""Build self-contained crawler-readable HTML. No JavaScript needed for links."""
import json
import os
from pathlib import Path
import shutil

source = Path(__file__).resolve().parent
out = source.parent / 'build' / 'landing'
out.mkdir(parents=True, exist_ok=True)
www = os.getenv('AMENMOA_LANDING_ORIGIN', 'https://www.amenmoa.com').rstrip('/')
app = os.getenv('AMENMOA_APP_ORIGIN', 'https://app.amenmoa.com').rstrip('/')
copy = {
    'en': ('Pray together, wherever you are.', 'Start praying', 'Create a prayer room',
           'Gather in a prayer room, set a timer and look back on your prayer records with AmenMoa.',
           [('Prayer rooms','Invite someone to join you in prayer, even from across the world.'),
            ('Prayer timer','Count up at your own pace or set aside a few minutes with a countdown.'),
            ('Prayer records','Revisit your prayer time by day and see your progress toward your goal.')]),
    'ko': ('어디에 있든, 함께 기도해요.', '기도 시작하기', '기도방 만들기',
           '아멘모아에서 기도방으로 모이고, 타이머로 기도에 집중하고, 매일의 기도 기록을 돌아보세요.',
           [('기도방','멀리 있는 친구에게 초대 링크를 보내 같은 시간에 기도하세요.'),
            ('기도 타이머','시간을 정해 놓고 기도하거나 마음이 닿는 만큼 기도하며 시간을 재 보세요.'),
            ('기도 기록','날짜별로 기도한 시간을 확인하고 매일 세운 목표를 돌아보세요.')]),
}
guides = {
    'ko': {
        '/prayer-timer': ('기도 타이머 사용법', '아침에 5분만 기도하고 싶거나 시간에 구애받지 않고 기도하고 싶을 때, 나에게 맞는 방식을 선택하세요.',
            [('기도제목 고르기', '기도 시작하기를 눌러 오늘 마음에 담은 기도제목을 선택하세요.'),
             ('시간 설정하기', '5분 동안 기도하려면 남은 시간을 선택하고 5분을 설정하세요. 자유롭게 기도하려면 경과 시간을 선택하세요.'),
             ('기록 돌아보기', '기도를 마치고 기록을 저장하세요. 캘린더에서 오늘 기도한 시간을 확인할 수 있어요.')]),
        '/prayer-room': ('온라인 기도방 만들기', '멀리 있는 가족이나 소그룹과 함께 기도할 시간을 정하고 아멘모아 기도방에서 만나세요.',
            [('공개 범위 확인하기', '링크로 초대하려면 공개 기도방을 만드세요. 방 이름은 미리보기에 표시되니 개인정보를 적지 마세요.'),
             ('링크 보내기', '방장이 초대 링크를 복사해 친구에게 보내세요. 링크는 24시간 동안 유효하며 방장이 취소할 수 있어요.'),
             ('함께 기도하기', '친구는 참여하기를 누르고 로그인하면 초대받은 방으로 돌아와 기도를 시작할 수 있어요.')]),
    },
    'en': {
        '/prayer-timer': ('How to use the prayer timer', 'Set aside five minutes before breakfast or take as long as you need. Choose a timer that fits your day.',
            [('Choose a prayer', 'Select Start praying and pick a prayer request to focus on.'),
             ('Set your pace', 'Choose a five-minute countdown for a short prayer, or use elapsed time to pray without a deadline.'),
             ('Look back', 'Finish and save your prayer. Open the calendar to see how much time you spent in prayer today.')]),
        '/prayer-room': ('Create an online prayer room', 'Pick a time to pray with family or a small group, wherever you live.',
            [('Choose visibility', 'Create a public room to invite people by link. Keep personal details out of the room name because it appears in previews.'),
             ('Send an invitation', 'As the host, copy the link and send it to friends. It lasts 24 hours and you can revoke it earlier.'),
             ('Pray together', 'Friends can select Join room and sign in to return to your room and start praying.')]),
    },
}
pages = [('', 'en', '')] + [(lang + suffix, lang, suffix) for lang in copy for suffix in ('', *guides[lang])]
for path, lang, suffix in pages:
    heading, start, create, desc, features = copy[lang]
    if suffix:
        heading, desc, features = guides[lang][suffix]
    title = ('아멘모아 · AmenMoa' if lang == 'ko' else 'AmenMoa') + ' | ' + heading
    url = f'{www}/{path}'
    image = www + '/forest.jpg'
    alternates = ''.join(f'<link rel="alternate" hreflang="{code}" href="{www}/{slug}{suffix}">' for code,slug in [('en','en'),('ko','ko'),('x-default','en' if suffix else '')])
    schema = dict(name='AmenMoa', url=url, description=desc, applicationCategory='LifestyleApplication',
                  operatingSystem='Web', inLanguage=lang, **{'@context':'https://schema.org','@type':'WebApplication'})
    cards = ''.join(f'<article><small>0{i}</small><h2>{name}</h2><p>{body}</p></article>' for i,(name,body) in enumerate(features,1))
    if not suffix:
        for guide, (label, _, _) in guides[lang].items():
            feature = features[0 if guide == '/prayer-room' else 1][1]
            cards = cards.replace(feature + '</p>', feature + f'</p><a class="guide" href="/{lang}{guide}">{label} →</a>')
    actions = [('start', start), ('create', create)]
    if suffix == '/prayer-room':
        actions.reverse()
    buttons = ''.join(f'<a href="{app}/#{action}">{label}</a>' for action,label in actions)
    scripts = '<script src="/continuity.js"></script>' if not path else '<script defer src="/continuity.js"></script><script defer src="/landing.js"></script>'
    verify = next(line.strip() for line in (source.parent/'web/index.html').read_text().splitlines() if 'naver-site-verification' in line)
    html = f'''<!doctype html>
<html lang="{lang}"><head>{verify}
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title><meta name="description" content="{desc}">
<link rel="canonical" href="{url}">{alternates}
<meta property="og:title" content="{title}"><meta property="og:description" content="{desc}">
<meta property="og:url" content="{url}"><meta property="og:image" content="{image}">
<meta property="og:type" content="website"><meta property="og:site_name" content="AmenMoa">
<meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="{title}">
<meta name="twitter:description" content="{desc}"><meta name="twitter:image" content="{image}">
<script type="application/ld+json">{json.dumps(schema,ensure_ascii=False)}</script>
<link rel="icon" href="/icons/amenmoa-512.png"><link rel="stylesheet" href="/landing.css">
{scripts}</head>
<body><header><a class="brand" href="/{lang}"><img width="40" height="40" src="/icons/amenmoa-512.png" alt="">AmenMoa</a>
<nav><a lang="ko" href="/ko{suffix}">한국어</a><a lang="en" href="/en{suffix}">English</a></nav></header>
<main><section><div><h1>{heading.replace(', ', ',<br>')}</h1><p>{desc}</p>
<div class="actions">{buttons}</div></div>
<img src="/forest.jpg" alt=""></section><div class="features">{cards}</div></main></body></html>'''
    (out / lang).mkdir(exist_ok=True)
    (out / ((path or 'index') + '.html')).write_text(html)
(out/'robots.txt').write_text(f'User-agent: *\nAllow: /\nDisallow: /invite/\nDisallow: /api/\nSitemap: {www}/sitemap.xml\n')
(out/'sitemap.xml').write_text('<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'+''.join(f'<url><loc>{www}/{p}</loc></url>' for p,_,_ in pages)+'</urlset>')
for file in ['landing.css','landing.js','continuity.js']:
    shutil.copyfile(source/file,out/file)
(out/'icons').mkdir(exist_ok=True)
shutil.copyfile(source.parent/'web/icons/amenmoa-512.png',out/'icons/amenmoa-512.png')
shutil.copyfile(source.parent/'assets/design/prayer-forest.jpg',out/'forest.jpg')
(out/'expired.html').write_text("""<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex">
<title>AmenMoa · Invitation unavailable</title><link rel="stylesheet" href="/landing.css">
<main><h2>This invitation is no longer available.</h2><p>Ask the host for a new link.</p>
<h2 lang="ko">사용할 수 없는 초대입니다.</h2><p lang="ko">방장에게 새 링크를 요청하세요.</p>
<a href="/">AmenMoa →</a></main></html>""")
