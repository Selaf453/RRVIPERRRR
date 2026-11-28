#!/usr/bin/env python3
"""Превращает исходники v2rayNG в «Family VPN».
Запуск: python3 app/patch.py путь/к/v2rayNG
- название приложения «Family VPN» и свой applicationId (ставится рядом с обычным v2rayNG)
- по умолчанию маршрутизация «Россия»: русские сайты (.ru/.su/.рф, geosite:category-ru, geoip:ru) идут напрямую
- при первом запуске Госуслуги, банки, маркетплейсы и т.п. исключены из VPN целиком (раздельное туннелирование)
"""
import json, pathlib, re, sys

root = pathlib.Path(sys.argv[1]) / "V2rayNG" / "app"
APP_NAME = "Family VPN"
APP_ID = "com.familyvpn.app"

# Русские приложения, которые не должны идти через VPN (их пакеты)
RU_APPS = [
    "ru.rostel",                          # Госуслуги
    "ru.gosuslugi.goskey",                # Госключ
    "ru.sberbankmobile",                  # Сбер
    "com.idamob.tinkoff.android",         # Т-Банк
    "ru.vtb24.mobilebanking.android",     # ВТБ
    "ru.alfabank.mobile.android",         # Альфа
    "ru.raiffeisennews",                  # Райффайзен
    "ru.gazprombank.android.mobilebank.app",
    "ru.nspk.mirpay",                     # Mir Pay
    "ru.ozon.app.android",
    "com.wildberries.ru",
    "ru.yandex.taxi",
    "ru.yandex.searchplugin",
    "com.yandex.browser",
    "ru.yandex.yandexmaps",
    "ru.yandex.music",
    "ru.kinopoisk",
    "ru.mail.mailapp",
    "com.vkontakte.android",
    "ru.oneme.app",                       # MAX
    "ru.avito.app",
    "ru.mts.mymts",
    "ru.megafon.mlk",
    "ru.beeline.services",
    "ru.tele2.mytele2",
    "ru.dublgis.dgismobile",
]

def sub(path, old, new, count=1):
    p = root / path
    s = p.read_text(encoding="utf-8")
    if old not in s:
        sys.exit(f"Не найдено в {path}: {old!r}")
    p.write_text(s.replace(old, new, count), encoding="utf-8")

# 1. Название во всех языках
for f in (root / "src/main/res").glob("values*/strings.xml"):
    s = f.read_text(encoding="utf-8")
    s = re.sub(r'(<string name="app_name"[^>]*>)[^<]*(</string>)', rf"\g<1>{APP_NAME}\g<2>", s)
    f.write_text(s, encoding="utf-8")

# 2. Свой applicationId
sub("build.gradle.kts", 'applicationId = "com.v2ray.ang"', f'applicationId = "{APP_ID}"')

# 3. Маршрутизация «Россия» по умолчанию + доменные зоны .ru/.su/.рф напрямую
kt = "src/main/java/com/v2ray/ang/handler/SettingsManager.kt"
sub(kt, "type: RoutingType = RoutingType.WHITE)", "type: RoutingType = RoutingType.WHITE_RUSSIA)")

ru = root / "src/main/assets/custom_routing_white_russia"
rules = json.loads(ru.read_text(encoding="utf-8"))
if not any(r.get("remarks") == "Direct RU zones" for r in rules):
    idx = next((i for i, r in enumerate(rules) if "geosite:category-ru" in r.get("domain", [])), 0)
    rules.insert(idx, {
        "remarks": "Direct RU zones",
        "outboundTag": "direct",
        "domain": ["regexp:.*\\.ru$", "regexp:.*\\.su$", "regexp:.*\\.xn--p1ai$"],
    })
ru.write_text(json.dumps(rules, ensure_ascii=False, indent=2), encoding="utf-8")

# 4. При первом запуске — русские приложения мимо VPN
apps = ", ".join(f'"{a}"' for a in RU_APPS)
sub(kt,
    "            MmkvManager.encodeRoutingRulesets(rulesetList)\n        }",
    "            MmkvManager.encodeRoutingRulesets(rulesetList)\n"
    "            // Family VPN: русские приложения не идут через VPN\n"
    "            MmkvManager.encodeSettings(AppConfig.PREF_PER_APP_PROXY, true)\n"
    "            MmkvManager.encodeSettings(AppConfig.PREF_BYPASS_APPS, true)\n"
    f"            MmkvManager.encodeSettings(AppConfig.PREF_PER_APP_PROXY_SET, mutableSetOf({apps}))\n"
    "        }")

print("Патч применён:", APP_NAME, APP_ID)
