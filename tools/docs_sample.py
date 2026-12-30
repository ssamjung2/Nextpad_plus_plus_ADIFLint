#!/usr/bin/env python3
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
"""The sample data for the documentation's pictures (tools/docs-pictures.sh): the lookup fixtures with the whole country file, spots
made for now, and a made-up log of KW9D's, sample.adi. The parks are POTA's own; the calls are made up, from a fixed seed.

    tools/docs_sample.py FIXTURES COUNTRY_FILE OUT_DIR      (OUT_DIR is made; it must not be there)
"""
import json
import os
import random
import shutil
import sys
import time
from datetime import datetime, timedelta, timezone

LETTERS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
# reference, name, POTA's location, latitude, longitude
PARKS = [('US-0020', 'Cuyahoga Valley National Park', 'US-OH', 41.2628, -81.5585), ('US-0059', 'Rocky Mountain National Park', 'US-CO', 40.3535, -105.649),
         ('US-0056', 'Olympic National Park', 'US-WA', 48.0468, -123.418), ('US-0064', 'Shenandoah National Park', 'US-VA', 38.9068, -78.1988),
         ('US-0005', 'Badlands National Park', 'US-SD', 43.8555, -102.339), ('US-2988', 'Big Bend Ranch State Park', 'US-TX', 29.4637, -103.961),
         ('US-0024', 'Everglades National Park', 'US-FL', 25.7569, -80.766), ('US-0001', 'Acadia National Park', 'US-ME', 44.31, -68.2034),
         ('US-0071', 'Yosemite National Park', 'US-CA', 37.7477, -119.585), ('CA-0138', 'Algonquin Provincial Park', 'CA-ON', 45.5372, -78.2647),
         ('CA-0005', 'Banff National Park', 'CA-AB', 51.4968, -115.928), ('GB-0048', 'Peak District National Park', 'GB-ENG', 53.2581, -1.76721),
         ('DE-0069', 'Harz National Park', 'DE-NI', 51.7799, 10.5232), ('JP-0016', 'Fuji-Hakone-Izu National Park', 'JP-SZ', 35.2347, 139.022),
         ('US-0072', 'Zion National Park', 'US-UT', 37.3021, -113.006), ('US-1027', 'Starved Rock State Park', 'US-IL', 41.3208, -88.9931)]
HUNTED = {'US-0020', 'US-0059', 'US-0024', 'US-0001', 'US-1027', 'CA-0138', 'GB-0048'}
PARK_CALLS = {'US-OH': 'K8', 'US-CO': 'W0', 'US-WA': 'K7', 'US-VA': 'N4', 'US-SD': 'KD0', 'US-TX': 'K5', 'US-FL': 'W4', 'US-ME': 'N1', 'US-CA': 'K6',
              'CA-ON': 'VE3', 'CA-AB': 'VE6', 'GB-ENG': 'M0', 'DE-NI': 'DL5', 'JP-SZ': 'JH1', 'US-UT': 'K7', 'US-IL': 'KB9'}
# DX heard now: prefix, latitude, longitude. Some are in the sample log, some new for it.
DX = [('ZL2', -41, 174.8), ('ZS6', -26.1, 28.1), ('JA3', 34.7, 135.5), ('VK6', -31.9, 115.9), ('PY2', -23.5, -46.6), ('EA8', 28.1, -15.4),
      ('OH2', 60.2, 24.9), ('HB9', 47.4, 8.5), ('3B8', -20.2, 57.5), ('V51', -22.6, 17.1), ('JY5', 31.9, 35.9), ('T77', 43.9, 12.4),
      ('9H1', 35.9, 14.5), ('OX3', 64.2, -51.7), ('LU3', -34.6, -58.4), ('KH6', 21.3, -157.9), ('CT3', 32.7, -16.9), ('VU2', 12.9, 77.6)]
FREQS = {'CW': [7032, 10112, 14037, 18082, 21032, 24902, 28032], 'SSB': [7185, 14265, 14312, 18140, 21322, 28415], 'FT8': [7074, 10136, 14074, 18100, 21074, 28074]}
BANDS = {7: '40m', 10: '30m', 14: '20m', 18: '17m', 21: '15m', 24: '12m', 28: '10m'}
# Where the log's contacts were: latitude, longitude, prefix, how many at most, state.
CITIES = [(47.6, -122.3, 'K7', 6, 'WA'), (45.5, -122.7, 'W7', 5, 'OR'), (37.8, -122.2, 'W6', 7, 'CA'), (34.05, -118.25, 'K6', 8, 'CA'), (33.45, -112.07, 'K7', 5, 'AZ'),
          (39.74, -104.99, 'W0', 6, 'CO'), (40.76, -111.89, 'N7', 3, 'UT'), (32.78, -96.8, 'K5', 6, 'TX'), (29.76, -95.37, 'W5', 6, 'TX'), (39.1, -94.58, 'K0', 5, 'MO'),
          (44.98, -93.27, 'W0', 6, 'MN'), (29.95, -90.07, 'W5', 3, 'LA'), (33.75, -84.39, 'K4', 7, 'GA'), (28.5, -81.4, 'W4', 5, 'FL'), (35.23, -80.84, 'N4', 5, 'NC'),
          (36.16, -86.78, 'W4', 5, 'TN'), (42.33, -83.05, 'K8', 6, 'MI'), (41.4, -81.69, 'W8', 5, 'OH'), (40.44, -79.99, 'N3', 5, 'PA'), (39.2, -76.8, 'K3', 6, 'MD'),
          (40.71, -74.4, 'K2', 8, 'NJ'), (42.9, -75.5, 'W2', 6, 'NY'), (42.36, -71.4, 'W1', 7, 'MA'), (44.0, -72.7, 'N1', 3, 'VT'), (35.08, -106.65, 'K5', 3, 'NM'),
          (43.6, -116.2, 'W7', 3, 'ID'), (46.87, -98.79, 'K0', 3, 'ND'), (41.26, -96.94, 'W0', 3, 'NE'), (43.07, -89.4, 'K9', 6, 'WI'), (39.77, -86.16, 'W9', 5, 'IN'),
          (40.4, -89.0, 'N9', 7, 'IL'), (61.2, -149.9, 'KL7', 2, 'AK'), (21.3, -157.86, 'KH6', 2, 'HI'), (37.5, -77.5, 'K4', 4, 'VA'), (33.5, -86.8, 'N4', 3, 'AL'),
          (35.5, -97.5, 'W5', 3, 'OK'), (38.5, -98.0, 'K0', 3, 'KS'), (42.0, -93.6, 'N0', 3, 'IA'), (37.8, -85.5, 'K4', 2, 'KY'), (34.0, -81.0, 'W4', 2, 'SC'),
          (43.65, -79.6, 'VE3', 5, ''), (45.6, -73.57, 'VE2', 3, ''), (49.28, -122.9, 'VE7', 3, ''), (51.05, -114.07, 'VE6', 3, ''), (19.43, -99.13, 'XE1', 3, ''),
          (18.3, -66.4, 'KP4', 2, ''), (18.6, -70.3, 'HI8', 2, ''), (18.1, -77.3, '6Y5', 1, ''), (4.71, -74.07, 'HK3', 2, ''), (10.0, -66.9, 'YV5', 2, ''),
          (-12.0, -76.6, 'OA4', 2, ''), (-33.45, -70.67, 'CE3', 2, ''), (-34.9, -59.0, 'LU2', 3, ''), (-23.2, -46.9, 'PY2', 4, ''), (51.7, -0.6, 'G4', 5, ''),
          (55.86, -4.0, 'GM4', 2, ''), (53.35, -7.0, 'EI4', 2, ''), (48.5, 2.35, 'F5', 4, ''), (40.42, -3.7, 'EA4', 3, ''), (39.5, -8.4, 'CT1', 2, ''),
          (41.9, 12.7, 'I0', 3, ''), (45.46, 9.19, 'I2', 3, ''), (52.0, 11.4, 'DL1', 5, ''), (48.4, 11.58, 'DL5', 3, ''), (52.2, 5.5, 'PA3', 3, ''),
          (50.6, 4.7, 'ON4', 2, ''), (48.0, 15.0, 'OE1', 2, ''), (49.8, 15.4, 'OK1', 2, ''), (52.0, 20.0, 'SP5', 3, ''), (47.2, 19.4, 'HA5', 2, ''),
          (59.33, 16.0, 'SM0', 2, ''), (60.5, 10.0, 'LA2', 2, ''), (61.5, 25.5, 'OH2', 2, ''), (56.0, 9.5, 'OZ1', 2, ''), (39.0, 22.4, 'SV1', 2, ''),
          (45.0, 25.0, 'YO3', 2, ''), (50.0, 30.0, 'UR5', 2, ''), (64.7, -20.0, 'TF3', 1, ''), (-31.0, 22.0, 'ZS1', 2, ''), (0.2, 37.0, '5Z4', 1, ''),
          (32.0, -6.5, 'CN8', 1, ''), (28.1, -15.6, 'EA8', 2, ''), (36.0, 138.8, 'JA1', 5, ''), (34.8, 135.0, 'JA3', 3, ''), (37.0, 127.8, 'HL1', 2, ''),
          (24.0, 121.0, 'BV2', 1, ''), (15.5, 101.0, 'HS0', 1, ''), (22.0, 77.0, 'VU2', 1, ''), (-33.0, 149.0, 'VK2', 3, ''), (-37.0, 144.0, 'VK3', 2, ''),
          (-39.0, 176.0, 'ZL1', 2, ''), (-17.6, -149.4, 'FO5', 1, '')]
# Who spots them: a prefix, and where.
SPOTTERS = [('K3', 40.0, -76.5), ('W1', 42.4, -71.6), ('N9', 41.7, -88.4), ('W4', 33.9, -84.2), ('K7', 47.5, -121.9), ('W6', 37.4, -121.8), ('K5', 32.6, -97.1),
            ('PY2', -23.1, -47.1), ('DL3', 50.1, 8.4)]
# The stations the pictures log, as the callbook has them; the DX one is spotted too.
CHOSEN = {'3B8': '3B8XYZ', '9H1': '9H1XYZ'}
CALLBOOK = [('3B8XYZ', 'Priya', 'Curepipe', 'Mauritius', 165, -20.32, 57.52), ('DL5XYZ', 'Karl', 'Goslar', 'Germany', 230, 51.91, 10.43)]
# The online logs' own fields, a status and a date, and how many of the newest QSOs still wait to go there.
SENT = {('LOTW_QSL_SENT', 'LOTW_QSLSDATE'): 4, ('EQSL_QSL_SENT', 'EQSL_QSLSDATE'): 4}
SENT.update({('%s_QSO_UPLOAD_STATUS' % s, '%s_QSO_UPLOAD_DATE' % s): waiting for s, waiting in
             [('QRZCOM', 3), ('CLUBLOG', 3), ('HRDLOG', 0), ('HAMQTH', 0)] + [('APP_ADIFLINT_' + a, 0) for a in ('WRL', 'EQSLINFO', 'WAVELOG', 'DXQSO', 'QRZCQ')]})
NAMES = ['Anna', 'Ben', 'Carol', 'Dave', 'Emma', 'Frank', 'Grace', 'Hiro', 'Ian', 'Julia', 'Karl', 'Laura', 'Mike', 'Nina', 'Oscar', 'Paula', 'Rob', 'Sara', 'Tom', 'Vera']


def call(prefix):
    # Never a Z in the suffix: LU2Z.. is Antarctica.
    digit = '' if prefix[-1].isdigit() else str(random.randint(0, 9))
    return prefix + digit + ''.join(random.choice(LETTERS[:-1]) for _ in range(3))


def grid(lat, lon):
    x, y = lon + 180, lat + 90
    return (LETTERS[int(x / 20)] + LETTERS[int(y / 10)] + str(int(x % 20 / 2)) + str(int(y % 10)) +
            LETTERS[int(x % 2 * 12)].lower() + LETTERS[int(y % 1 * 24)].lower())


def record(**fields):
    return ' '.join('<%s:%d>%s' % (k, len(str(v)), v) for k, v in fields.items() if v != '') + ' <EOR>\n'


def log(now):
    """KW9D's QSOs: some 300 over the last two years, busier lately, about two in three confirmed."""
    qsos = []
    places = [(lat + random.uniform(-.35, .35), lon + random.uniform(-.35, .35), p, st, '') for lat, lon, p, most, st in CITIES for _ in range(random.randint(max(1, most // 2), most))]
    places += [(la, lo, PARK_CALLS[loc], loc[3:] if loc.startswith('US-') else '', ref) for ref, _, loc, la, lo in PARKS if ref in HUNTED]
    for lat, lon, prefix, state, park in places:
        when = datetime.fromtimestamp(now, timezone.utc) - timedelta(days=1 + 720 * random.random() ** 1.6, minutes=random.randint(0, 1439))
        band, mhz = random.choice([('20m', 14)] * 5 + [('40m', 7)] * 4 + [('15m', 21)] * 3 + [('17m', 18)] * 2 + [('10m', 28)] * 2 + [('30m', 10)] * 2)
        mode = random.choice(['CW'] if mhz == 10 else ['FT8', 'FT8', 'CW', 'CW', 'SSB', 'SSB'])
        freq = random.choice([f for f in FREQS[mode] if f // 1000 == mhz])
        report = {'CW': '599', 'SSB': '59', 'FT8': '%+03d' % random.randint(-18, 4)}[mode]
        qsos.append((when, dict(QSO_DATE=when.strftime('%Y%m%d'), TIME_ON=when.strftime('%H%M'), CALL=call(prefix), BAND=band, FREQ='%.3f' % (freq / 1000), MODE=mode,
                                RST_SENT=report, RST_RCVD=report, NAME=random.choice(NAMES), GRIDSQUARE=grid(lat, lon), STATE=state, POTA_REF=park,
                                LOTW_QSL_RCVD='Y' if random.random() < .64 else '', STATION_CALLSIGN='KW9D', MY_GRIDSQUARE='EN52wa')))
    qsos.sort(key=lambda q: q[0])
    return qsos


def sent(qsos, now):
    """The same log as the online logs left it, for the picture of the uploads: all but the newest few there, one changed since, some
    of the confirmed ones confirmed there too."""
    for (status, date), waiting in SENT.items():
        for when, q in qsos[:len(qsos) - waiting]:
            q[status], q[date] = 'Y', min(when + timedelta(days=1), datetime.fromtimestamp(now, timezone.utc)).strftime('%Y%m%d')
    qsos[-20][1]['QRZCOM_QSO_UPLOAD_STATUS'] = 'M'
    for i, (_, q) in enumerate(qsos):
        if q['LOTW_QSL_RCVD'] and i % 4:
            q['APP_QRZLOG_STATUS'] = 'C'
        if q['LOTW_QSL_RCVD'] and i % 3 == 0:
            q['EQSL_QSL_RCVD'] = 'Y'
    return qsos


def lotw(qsos):
    """What LoTW answers for the log uploads.adi: the newest QSOs of it, those unconfirmed confirmed now, and one the log lacks."""
    out = 'ARRL Logbook of the World Status Report\n<PROGRAMID:4>LoTW <APP_LoTW_NUMREC:2>16 <eoh>\n'
    for i, (when, q) in enumerate(qsos[-20:-4]):
        out += record(STATION_CALLSIGN='KW9D', CALL=q['CALL'], BAND=q['BAND'], FREQ=q['FREQ'], MODE=q['MODE'], QSO_DATE=q['QSO_DATE'], TIME_ON=q['TIME_ON'],
                      QSL_RCVD='Y', QSLRDATE=(when + timedelta(days=1)).strftime('%Y%m%d'), GRIDSQUARE=q['GRIDSQUARE'], STATE=q['STATE'])
    when = qsos[-12][0] + timedelta(minutes=7)
    return out + record(STATION_CALLSIGN='KW9D', CALL='N4TBQ', BAND='20m', FREQ='14.037', MODE='CW', QSO_DATE=when.strftime('%Y%m%d'), TIME_ON=when.strftime('%H%M'),
                        QSL_RCVD='N', GRIDSQUARE='EM85')


def activation(now):
    """Two outings to parks: one that made its ten contacts, one two short."""
    out = []
    for days, park, count in ((3, 'US-1000', 14), (1, 'US-1000', 8)):
        for i in range(count):
            when = datetime.fromtimestamp(now, timezone.utc).replace(hour=16, minute=0) - timedelta(days=days) + timedelta(minutes=3 * i)
            out.append((when, dict(QSO_DATE=when.strftime('%Y%m%d'), TIME_ON=when.strftime('%H%M'), CALL=call(random.choice(['K8', 'W4', 'N3', 'W0', 'K5'])), BAND='20m',
                                   FREQ='14.062', MODE='CW', RST_SENT='599', RST_RCVD='599', STATION_CALLSIGN='KW9D', MY_GRIDSQUARE='EN62ck', MY_SIG='POTA',
                                   MY_SIG_INFO=park, MY_POTA_REF=park)))
    return out


def text(qsos):
    return 'Sample log for the ADIF Lint documentation: made-up contacts\n<ADIF_VER:5>3.1.8 <PROGRAMID:9>ADIF Lint <EOH>\n' + ''.join(record(**q) for _, q in qsos)


def main():
    fixtures, countries, out = sys.argv[1:4]
    shutil.copytree(fixtures, out)
    shutil.copy(countries, out + '/cty/cty.csv')
    random.seed(73)
    now = int(time.time())

    def iso(t):
        return time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(t))

    def spothole(ident, station, khz, mode, t, lat, lon, where, source, refs):
        heard_by, heard_lat, heard_lon = random.choice(SPOTTERS)
        return dict(id=ident, dx_call=station, freq=khz * 1000.0, mode=mode, band=BANDS[khz // 1000], time=t, time_iso=iso(t) + '+00:00',
                    activities=[r['activity'] for r in refs], activity_refs=refs, dx_grid=where, dx_latitude=lat, dx_longitude=lon, dx_location_good=True,
                    de_call=heard_by + 'AB' + random.choice(LETTERS), de_latitude=heard_lat, de_longitude=heard_lon, comment='', qrt=False, source=source)

    pota, on_map = [], []
    for i, (ref, name, loc, lat, lon) in enumerate(PARKS):
        mode = random.choice(['CW', 'SSB', 'SSB', 'FT8'])
        activator, khz, t = call(PARK_CALLS[loc]), random.choice(FREQS[mode][:5]), now - random.randint(20, 900)
        on_map.append(spothole('p%d' % i, activator, khz, mode, t, lat, lon, grid(lat, lon), 'POTA', [dict(id=ref, activity='POTA', name=name, grid=grid(lat, lon))]))
        pota.append(dict(spotId=i + 1, activator=activator, frequency=str(khz), mode=mode, reference=ref, parkName=None,
                         spotTime=iso(t), spotter=call('W'), comments=random.choice(['', '599 QSB', 'Good signal', 'CQ POTA']), source='Web', invalid=None,
                         name=name, locationDesc=loc, grid4=grid(lat, lon)[:4], grid6=grid(lat, lon), latitude=lat, longitude=lon, count=random.randint(1, 9), expire=1500))
    for i, (prefix, lat, lon) in enumerate(DX):
        mode = random.choice(['CW', 'CW', 'SSB', 'FT8'])
        khz, t = random.choice(FREQS[mode]), now - random.randint(15, 1200)
        on_map.append(spothole('s%d' % i, CHOSEN.get(prefix) or call(prefix), khz, mode, t, lat, lon, grid(lat, lon)[:4], 'Cluster', []))
    with open(out + '/pota/spots.json', 'w') as f:
        json.dump(pota, f)
    with open(out + '/spothole/map-spots.json', 'w') as f:
        json.dump(on_map, f)
    with open(out + '/spothole/spots.json', 'w') as f:
        f.write('[]')
    for station, name, place, country, dxcc, lat, lon in CALLBOOK:
        with open('%s/qrz/%s.xml' % (out, station), 'w') as f:
            f.write('<?xml version="1.0" ?>\n<QRZDatabase version="1.34" xmlns="http://xmldata.qrz.com"><Callsign><call>%s</call><dxcc>%d</dxcc><fname>%s</fname>'
                    '<addr2>%s</addr2><country>%s</country><lat>%s</lat><lon>%s</lon><grid>%s</grid><geoloc>user</geoloc></Callsign>'
                    '<Session><Key>sample</Key></Session></QRZDatabase>\n' % (station, dxcc, name, place, country, lat, lon, grid(lat, lon)))
    with open(out + '/wwff/spots.json', 'w') as f:
        f.write('[]')
    shutil.copy(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'examples/try-me.adi'), out)  # Check Log's picture
    qsos = log(now)
    with open(out + '/sample.adi', 'w') as f:
        f.write(text(qsos))
    with open(out + '/uploads.adi', 'w') as f:
        f.write(text(sent(qsos, now)))
    with open(out + '/lotw/lotwreport.adi', 'w') as f:
        f.write(lotw(qsos))
    with open(out + '/activation.adi', 'w') as f:
        f.write(text(activation(now)))


if __name__ == '__main__':
    main()
