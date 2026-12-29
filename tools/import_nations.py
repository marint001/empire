"""Makes the countries of the Earth for every start date (data/earth/nations.json and
owners_*.bin) from open data. Only needed to change them: the results are in git.
Run tools/import_earth.py first. Plain Python 3, about half a minute.

    python tools/import_nations.py FOLDER

FOLDER must hold:
    cshapes2.geojson    CShapes 2.0 (Schvitz, Rueegger, Girardin, Cederman, Weidmann, Gleditsch;
                        ETH Zurich): borders to the day, 1886 to 2019. Licence CC BY-NC-SA 4.0:
                        credit needed, and NOT in a game that is sold. https://icr.ethz.ch/data/cshapes/
    ne_10m_populated_places_simple.geojson    towns (Natural Earth, public domain)

CShapes draws colonies as countries of their own. OWNERS below says whose they were.
owners_DATE.bin: one byte per hex, the number of the country in the list of that date.
people.bin: people in the countryside, one byte v per hex for 1900, then 1950, then 2020: 0, or 10 x 1.05^v people.
"""
import bisect, colorsys, collections, json, math, multiprocessing, os, sys, time, zlib

from import_earth import KM, NORTH, PER_DEGREE, WIDE, HIGH

# These must fit the entry "earth" in data/maps.json.
HEX = 16.0
COLS = 2500
ROW = 1.5 * HEX / math.sqrt(3.0)
ROWS = math.ceil(HIGH * KM / ROW) + 1
KM_PER_DEGREE = COLS * HEX / 360.0

DATES = {'1900': (1900, 1, 1), '1910': (1910, 1, 1), '1914': (1914, 8, 1), '1920': (1920, 1, 1), '1929': (1929, 10, 29),
         '1930': (1930, 1, 1), '1939': (1939, 9, 1), '1940': (1940, 1, 1), '1947': (1947, 3, 12), '1950': (1950, 1, 1),
         '1960': (1960, 1, 1), '1962': (1962, 10, 16), '1970': (1970, 1, 1), '1980': (1980, 1, 1), '1990': (1990, 1, 1),
         '1991': (1991, 12, 26), '2000': (2000, 1, 1), '2010': (2010, 1, 1), '2020': (2019, 12, 31)}

UK, FR, ES, PT, NL, BE, DE, IT, DK, US, JP, TR, AH, RU, AU, ZA = 200, 220, 230, 235, 210, 211, 255, 325, 390, 2, 740, 640, 300, 365, 900, 560
EVER = (9999, 1, 1)


def until(owner, *day):
    return [((0, 1, 1), tuple(day) if day else EVER, owner)]


def spans(*list_):
    out, start = [], (0, 1, 1)
    for owner, day in list_:
        if owner:
            out.append((start, day, owner))
        start = day
    return out


# Whose a territory was, and until when. Not here: it stood on its own. (Protectorates,
# mandates and occupied countries count as the owner's; the British dominions do not.)
OWNERS = {
    3: until(US), 4: until(US), 6: spans((ES, (1898, 12, 10)), (US, EVER)), 21: until(UK, 1949, 3, 31), 31: until(UK, 1973, 7, 10),
    40: spans((ES, (1899, 1, 1)), (US, (1902, 5, 20))), 51: until(UK, 1962, 8, 6), 52: until(UK, 1962, 8, 31), 53: until(UK, 1966, 11, 30),
    65: until(FR), 66: until(FR), 80: until(UK, 1981, 9, 21), 110: until(UK, 1966, 5, 26), 115: until(NL, 1975, 11, 25), 120: until(FR), 1201: until(FR),
    338: until(UK, 1964, 9, 21), 352: until(UK, 1960, 8, 16), 395: until(DK, 1918, 12, 1), 3461: until(AH), 3462: until(AH),
    305: spans((0, (1938, 3, 13)), (DE, (1945, 4, 27))), 315: spans((0, (1939, 3, 15)), (DE, (1945, 5, 8))),
    339: spans((0, (1939, 4, 7)), (IT, (1943, 9, 8))),
    402: until(PT, 1975, 7, 5), 404: until(PT, 1974, 9, 10), 411: until(ES, 1968, 10, 12), 420: until(UK, 1965, 2, 18), 430: until(FR),
    432: until(FR, 1960, 6, 20), 433: until(FR, 1960, 6, 20), 434: until(FR, 1960, 8, 1), 435: until(FR, 1960, 11, 28), 436: until(FR, 1960, 8, 3),
    437: until(FR, 1960, 8, 7), 438: until(FR, 1958, 10, 2), 439: until(FR, 1960, 8, 5), 451: until(UK, 1961, 4, 27), 452: until(UK, 1957, 3, 6),
    460: spans((DE, (1914, 8, 26)), (FR, EVER)), 461: until(FR, 1960, 4, 27), 462: until(UK), 470: spans((DE, (1916, 2, 18)), (FR, EVER)),
    471: until(FR, 1960, 1, 1), 472: until(UK), 475: until(UK, 1960, 10, 1), 4781: until(UK), 4782: until(UK), 4783: until(UK), 4784: until(UK),
    481: until(FR, 1960, 8, 17), 482: until(FR, 1960, 8, 13), 483: until(FR, 1960, 8, 11), 484: until(FR, 1960, 8, 15), 490: until(BE, 1960, 6, 30),
    500: until(UK, 1962, 10, 9), 501: until(UK, 1963, 12, 12), 510: spans((DE, (1916, 9, 4)), (UK, (1961, 12, 9))), 511: until(UK, 1963, 12, 10),
    515: until(BE), 516: until(BE, 1962, 7, 1), 517: until(BE, 1962, 7, 1), 521: until(UK), 522: until(FR, 1977, 6, 27), 5200: spans((IT, (1941, 2, 25)), (UK, (1950, 4, 1)), (IT, EVER)),
    530: spans((0, (1936, 5, 9)), (IT, (1941, 5, 5))), 531: spans((IT, (1941, 4, 1)), (UK, (1952, 9, 15)), (530, (1993, 5, 24))),
    540: until(PT, 1975, 11, 11), 541: until(PT, 1975, 6, 25), 550: until(UK), 551: until(UK, 1964, 10, 24), 5518: until(UK), 5519: until(UK),
    552: until(UK, 1965, 11, 11), 553: until(UK, 1964, 7, 6), 561: until(UK), 562: until(UK), 563: spans((0, (1902, 5, 31)), (UK, EVER)), 564: spans((0, (1902, 5, 31)), (UK, EVER)),
    565: spans((DE, (1915, 7, 9)), (ZA, (1990, 3, 21))), 570: until(UK, 1966, 10, 4), 571: until(UK, 1966, 9, 30), 5612: until(UK), 572: until(UK, 1968, 9, 6),
    580: spans((0, (1896, 8, 6)), (FR, (1960, 6, 26))), 581: until(FR, 1975, 7, 6), 585: until(FR), 590: until(UK, 1968, 3, 12),
    600: spans((0, (1912, 3, 30)), (FR, (1956, 3, 2))), 602: until(ES), 609: until(ES), 610: until(ES), 6021: until(ES), 615: until(FR, 1962, 7, 5), 616: until(FR, 1956, 3, 20),
    620: spans((IT, (1943, 2, 1)), (UK, (1951, 12, 24))), 625: until(UK, 1956, 1, 1), 651: until(UK, 1922, 2, 28), 6511: until(651), 6631: until(663),
    645: until(UK, 1932, 10, 3), 652: until(FR, 1946, 4, 17), 660: until(FR, 1943, 11, 22), 663: until(UK, 1946, 5, 25), 665: until(UK),
    681: until(UK), 6801: until(UK), 6812: until(UK), 692: until(UK, 1971, 8, 15), 694: until(UK, 1971, 9, 3), 696: until(UK, 1971, 12, 2),
    750: until(UK, 1947, 8, 15), 7506: until(750), 7708: until(770), 775: until(UK, 1948, 1, 4), 780: until(UK, 1948, 2, 4), 781: until(UK, 1965, 7, 26),
    811: until(FR, 1953, 11, 9), 812: until(FR, 1953, 10, 22), 815: until(FR), 820: until(UK, 1957, 8, 31), 821: until(UK), 822: until(UK), 823: until(UK), 824: until(UK), 827: until(UK),
    830: spans((UK, (1963, 9, 16)), (820, (1965, 8, 9))), 835: until(UK, 1984, 1, 1), 840: spans((ES, (1898, 12, 10)), (US, (1946, 7, 4))),
    850: until(NL, 1949, 12, 27), 851: spans((NL, (1963, 5, 1)), (850, EVER)), 860: spans((PT, (1975, 12, 7)), (850, (2002, 5, 20))),
    901: until(AU), 902: until(AU), 903: until(AU), 904: until(AU), 905: until(AU), 906: until(AU), 910: until(AU, 1975, 9, 16), 911: spans((UK, (1906, 9, 1)), (AU, EVER)),
    912: spans((DE, (1914, 9, 17)), (AU, EVER)), 930: until(FR), 940: until(UK, 1978, 7, 7), 950: until(UK, 1970, 10, 10), 960: until(FR), 9401: until(DE),
    7020: until(RU), 7030: until(RU), 713: spans((JP, (1945, 10, 25)), (710, (1949, 12, 7))), 730: spans((0, (1905, 11, 17)), (JP, EVER)), 7351: until(JP),
    8201: until(UK), 8202: until(UK), 8203: until(UK), 291: until(290),
}
NEJD = 9670  # inner Arabia before 1932, which CShapes leaves empty

NAMES = {2: 'United States', 900: 'Australia', 41: 'Haiti', 115: 'Suriname', 120: 'French Guiana', 255: 'Germany', 260: 'Germany', 265: 'East Germany', 316: 'Czechia', 325: 'Italy', 343: 'North Macedonia',
         346: 'Bosnia and Herzegovina', 360: 'Romania', 365: 'Russia', 370: 'Belarus', 402: 'Cape Verde', 437: 'Ivory Coast', 439: 'Burkina Faso', 482: 'Central African Republic', 484: 'Congo', 490: 'DR Congo',
         510: 'Tanzania', 530: 'Ethiopia', 552: 'Zimbabwe', 563: 'Transvaal', 564: 'Orange Free State', 572: 'Eswatini', 580: 'Madagascar', 625: 'Sudan', 630: 'Iran', 640: 'Turkey', 678: 'Yemen', 680: 'South Yemen', 703: 'Kyrgyzstan',
         731: 'North Korea', 732: 'South Korea', 775: 'Burma', 780: 'Sri Lanka', 811: 'Cambodia', 815: 'Vietnam', 816: 'Vietnam', 817: 'South Vietnam', NEJD: 'Nejd', 698: 'Oman', 800: 'Thailand', 696: 'United Arab Emirates', 860: 'East Timor', 910: 'Papua New Guinea'}
# Names of a time: code -> [(until, name)].
OLD_NAMES = {365: [((1917, 11, 7), 'Russian Empire'), ((1991, 12, 25), 'Soviet Union')], 640: [((1922, 11, 1), 'Ottoman Empire')], 255: [((1918, 11, 9), 'German Empire')], 200: [((1947, 8, 15), 'British Empire')],
             630: [((1935, 3, 21), 'Persia')], 800: [((1939, 6, 24), 'Siam')], 780: [((1972, 5, 22), 'Ceylon')], 552: [((1980, 4, 18), 'Rhodesia')], 490: [((1971, 10, 27), 'DR Congo'), ((1997, 5, 17), 'Zaire')], 710: [((1911, 12, 31), 'Chinese Empire')],
             530: [((1941, 1, 1), 'Abyssinia')], 816: [((1975, 4, 30), 'North Vietnam')], 260: [((1990, 10, 3), 'West Germany')], 439: [((1984, 8, 4), 'Upper Volta')], 434: [((1975, 11, 30), 'Dahomey')], 510: [((1964, 4, 26), 'Tanganyika')], 620: [], 740: [((1945, 9, 2), 'Japanese Empire')]}

COLOURS = {2: (70, 110, 200), 20: (225, 120, 110), 70: (60, 150, 90), 140: (80, 175, 75), 160: (120, 190, 225), 200: (205, 90, 105), 220: (75, 125, 225), 230: (235, 190, 60), 235: (50, 140, 80), 210: (240, 145, 50), 211: (225, 200, 80),
           255: (120, 125, 130), 260: (120, 125, 130), 265: (150, 90, 80), 290: (220, 110, 150), 300: (225, 215, 150), 325: (110, 180, 110), 365: (150, 60, 60), 380: (90, 150, 215), 385: (180, 90, 90), 390: (215, 90, 90), 375: (170, 200, 230),
           640: (130, 110, 70), 630: (90, 165, 140), 651: (215, 195, 120), 710: (225, 195, 70), 740: (225, 110, 175), 750: (235, 155, 85), 900: (90, 160, 140), 560: (190, 150, 70), 920: (110, 120, 190), 800: (165, 120, 195), 530: (120, 160, 70), 670: (70, 130, 75),
           345: (90, 120, 160), 340: (90, 120, 160), 360: (200, 175, 70), 355: (110, 150, 110), 350: (100, 160, 210), 369: (235, 205, 80), 770: (60, 125, 90), 850: (185, 95, 80), 816: (190, 80, 60), 731: (170, 70, 80), 732: (110, 150, 200)}

# Flags as simple patterns (see scripts/countries/flags.gd): pattern, colours, emblem and its colour.
FLAGS = {2: 'across b22234 ffffff b22234 star 3c3b6e', 20: 'upright d52b1e ffffff d52b1e diamond d52b1e', 70: 'upright 006847 ffffff ce1126', 100: 'across fcd116 003893 ce1126', 101: 'across ffcc00 00247d cf142b', 130: 'across ffdd00 034ea2 ed1c24', 135: 'upright d91023 ffffff d91023',
         140: 'plain 009b3a diamond fedf00', 145: 'across d52b1e f9e300 007934', 150: 'across d52b1e ffffff 0038a8', 155: 'wedge ffffff d52b1e 0039a6', 160: 'across 74acdf ffffff 74acdf disc f6b40e', 165: 'across ffffff 0038a8 ffffff', 200: 'union 012169 c8102e ffffff', 205: 'upright 169b62 ffffff ff883e', 210: 'across ae1c28 ffffff 21468b',
         211: 'upright 000000 fae042 ed2939', 212: 'across ed2939 ffffff 00a1de', 220: 'upright 0055a4 ffffff ef4135', 225: 'plain d52b1e plus ffffff', 230: 'across aa151b f1bf00 aa151b', 235: 'halves 006600 ff0000', 260: 'across 000000 dd0000 ffce00', 265: 'across 000000 dd0000 ffce00 disc c0a050', 290: 'halves ffffff dc143c', 300: 'across c8102e ffffff 477050',
         305: 'across ed2939 ffffff ed2939', 310: 'across ce2939 ffffff 477050', 315: 'wedge ffffff d7141a 11457e', 316: 'wedge ffffff d7141a 11457e', 317: 'across ffffff 0b4ea2 ee1c25', 325: 'upright 009246 ffffff ce2b37', 339: 'plain e41e20 star 101010', 340: 'across c6363c 0c4076 ffffff', 344: 'across ff0000 ffffff 171796', 345: 'across 003893 ffffff de0000', 349: 'across ffffff 005da4 ed1c24', 346: 'diagonal 002395 fecb00 002395',
         350: 'across 0d5eaf ffffff 0d5eaf', 355: 'across ffffff 00966e d62612', 360: 'upright 002b7f fcd116 ce1126', 359: 'upright 0046ae ffd200 cc092f', 366: 'across 0072ce 000000 ffffff', 367: 'across 9e3039 ffffff 9e3039', 368: 'across fdb913 006a44 c1272d', 369: 'halves 0057b7 ffd700', 370: 'across c8313e c8313e 4aa657', 371: 'across d90012 0033a0 f2a800', 372: 'centred ffffff ff0000 ff0000', 373: 'across 00b5e2 ef3340 509e2f moon ffffff',
         375: 'cross ffffff 003580 003580', 380: 'cross 006aa7 fecc00 006aa7', 385: 'cross ba0c2f 00205b ffffff', 390: 'cross c8102e ffffff c8102e', 395: 'cross 02529c dc1e35 ffffff', 450: 'across bf0a30 ffffff bf0a30', 475: 'upright 008751 ffffff 008751', 452: 'across ce1126 fcd116 006b3f star 000000', 433: 'upright 00853f fdef42 e31b23 star 00853f', 432: 'upright 14b53a fcd116 ce1126', 438: 'upright ce1126 fcd116 009460', 471: 'upright 007a5e ce1126 fcd116 star fcd116',
         530: 'across 078930 fcdd09 da121a', 560: 'wedge de3831 002395 007a4d', 501: 'across 000000 bb0000 006600', 510: 'diagonal 1eb53a 000000 00a3dd', 490: 'diagonal 007fff ce1021 007fff', 551: 'plain 198a00 star ef7d00', 552: 'across 006400 ffd200 d40000', 540: 'halves cc092f 000000 star ffcb00', 541: 'wedge 007168 fce100 d21034', 580: 'halves fc3d32 007e3a', 600: 'plain c1272d star 006233', 615: 'halves 006233 ffffff moon d21034', 616: 'plain e70013 moon ffffff', 620: 'across e70013 000000 239e46 moon ffffff', 625: 'wedge d21034 000000 007229', 651: 'across ce1126 ffffff 000000 disc c09300',
         630: 'across 239f40 ffffff da0000', 640: 'plain e30a17 moon ffffff', 645: 'across ce1126 ffffff 000000', 652: 'across ce1126 ffffff 000000 star 007a3d', 660: 'across ed1c24 ffffff ed1c24 diamond 00a651', 663: 'wedge 000000 007a3d ce1126', 666: 'across 0038b8 ffffff 0038b8 star 0038b8', 670: 'plain 006c35 disc ffffff', 678: 'across ce1126 ffffff 000000', 690: 'across 007a3d ffffff ce1126', 696: 'across 00732f ffffff 000000', 698: 'across ffffff db161b 008000', 700: 'upright 000000 d32011 007a36', NEJD: 'plain 00663b moon ffffff',
         701: 'plain 00843d moon ffffff', 702: 'across cc0000 ffffff 006600', 703: 'plain e8112d disc ffef00', 704: 'across 0099b5 ffffff 1eb53a moon ffffff', 705: 'plain 00afca disc fec50c', 710: 'plain de2910 star ffde00', 712: 'upright c4272f 015197 c4272f', 713: 'plain fe0000 disc ffffff', 730: 'plain ffffff disc cd2e3a', 731: 'across 024fa2 ed1c27 024fa2 star ffffff', 732: 'plain ffffff disc cd2e3a', 740: 'plain ffffff disc bc002d', 750: 'across ff9933 ffffff 138808 disc 000080', 760: 'diagonal ffcd00 ffffff ff4e12', 770: 'plain 01411c moon ffffff', 771: 'plain 006a4e disc f42a41',
         775: 'across fecb00 34b233 ea2839 star ffffff', 780: 'border 8d153a ffb700', 790: 'plain dc143c moon ffffff', 800: 'across a51931 2d2a4a a51931', 811: 'across 032ea1 e00025 032ea1 star ffffff', 812: 'across ce1126 002868 ce1126 disc ffffff', 816: 'plain da251d star ffff00', 817: 'across ffff00 da251d ffff00', 820: 'across cc0001 ffffff cc0001 moon 010066', 830: 'halves ed2939 ffffff', 840: 'wedge 0038a8 ce1126 ffffff', 850: 'halves ff0000 ffffff', 900: 'plain 00247d star ffffff', 920: 'plain 00247d star cc142b', 910: 'diagonal ce1126 000000 000000',
         40: 'across 002a8f ffffff 002a8f star cf142b', 41: 'halves 00209f d21034', 42: 'centred 002d62 ffffff ce1126', 90: 'upright 4997d0 ffffff 4997d0', 91: 'across 0073cf ffffff 0073cf', 92: 'across 0f47af ffffff 0f47af', 93: 'across 0067c6 ffffff 0067c6 disc 0067c6', 94: 'across 002b7f ce1126 002b7f', 95: 'halves ffffff 005293 star da121a', 563: 'across ae1c28 ffffff 21468b', 564: 'across ffffff ff8000 ffffff', 341: 'border d3ae3b c40308',
         31: 'wedge 00778b ffc72c 101010', 51: 'diagonal 009b3a fed100 101010', 52: 'diagonal ce1126 101010 ce1126', 53: 'upright 00267f ffc726 00267f', 80: 'plain 003f87 disc ffffff', 110: 'wedge 009e49 009e49 fcd116', 115: 'across 377e3f b40a2d 377e3f star ecc81d', 338: 'upright ffffff ffffff cf142b', 343: 'plain d20000 disc ffe600',
         347: 'plain 244aa5 diamond d0a650', 352: 'plain ffffff disc d57800', 365: 'across ffffff 0039a6 d52b1e', 402: 'across 003893 ffffff 003893', 404: 'upright ce1126 fcd116 009e49', 411: 'wedge 3e9a00 e32118 0073ce', 420: 'across ce1126 0c1c8c 3a7728', 434: 'wedge fcd116 e8112d 008751', 435: 'plain 006233 moon ffc400', 436: 'across e05206 ffffff 0db02b',
         437: 'upright f77f00 ffffff 009e60', 439: 'halves ef2b2d 009e49 star fcd116', 451: 'across 1eb53a ffffff 0072c6', 461: 'wedge 006a4e ffce00 d21034 star ffffff', 481: 'across 009e60 fcd116 3a75c4', 482: 'across 003082 ffffff 289728 star ffce00', 483: 'upright 002664 fecb00 c60c30', 484: 'diagonal 009543 fbde4a dc241f', 500: 'across 000000 fcdc04 d90000 disc ffffff',
         511: 'plain ce1126', 516: 'diagonal ce1126 ffffff 1eb53a', 517: 'across 00a1de fad201 20603d', 520: 'plain 4189dd star ffffff', 522: 'wedge 6ab2e7 12ad2b ffffff star d7141a', 531: 'wedge 12ad2b 4189dd ea0437', 553: 'across 000000 ce1126 339e35', 565: 'diagonal 003580 d21034 009543', 570: 'across 00209f ffffff 009543', 571: 'across 75aadb 000000 75aadb',
         572: 'across 3e5eb9 b10c0c 3e5eb9', 581: 'wedge ffc61e 3a75c4 3d8e33', 590: 'across ea2839 1a206d 00a551', 626: 'wedge 000000 078930 0f47af star fcdd09', 680: 'wedge ce1126 000000 6caed6', 692: 'upright ffffff ce1126 ce1126', 694: 'upright ffffff 8a1538 8a1538', 711: 'border 1c3f94 ffd200 disc ffffff', 781: 'plain d21034 disc 007e3a', 835: 'diagonal f7e017 ffffff f7e017',
         860: 'wedge dc241f dc241f 000000 star ffffff', 940: 'diagonal 0051ba fcd116 215b33', 950: 'plain 68bfe5 disc ffffff'}
# Russia, Germany and others under other flags. code -> [(until, flag)].
OLD_FLAGS = {365: [((1917, 11, 7), 'across ffffff 0039a6 d52b1e'), ((1991, 12, 25), 'plain cc0000 star ffd700')], 255: [((1918, 11, 9), 'across 000000 ffffff dd0000'), ((1933, 3, 12), 'across 000000 dd0000 ffce00'), ((1945, 5, 8), 'across 000000 ffffff dd0000')],
             710: [((1911, 12, 31), 'plain ffd200 disc 0a4ea2'), ((1949, 10, 1), 'plain fe0000 disc ffffff')], 630: [((1980, 7, 29), 'across 239f40 ffffff da0000 disc f0c000')], 325: [((1946, 6, 18), 'upright 009246 ffffff ce2b37 diamond c8102e')], 20: [((1965, 2, 15), 'plain bf0a30 star ffffff')],
             560: [((1994, 4, 27), 'across ff8000 ffffff 003399')], 651: [((1952, 7, 23), 'plain 00663b moon ffffff')]}
# The country of today that a town or a flag belongs to makes the rest.

EAST = {365: (1886, 2100), 710: (1886, 2100), 731: (1945, 2100), 816: (1945, 2100), 712: (1921, 2100), 265: (1945, 1990), 290: (1945, 1990), 310: (1945, 1990), 315: (1945, 1992), 355: (1886, 1995), 360: (1886, 1995), 340: (1886, 2100), 341: (1886, 2100), 345: (1918, 2100),
        339: (1945, 1991), 40: (1960, 2100), 370: (1991, 2100), 371: (1991, 2100), 372: (1991, 2100), 373: (1991, 2100), 369: (1991, 2100), 359: (1991, 2100), 701: (1991, 2100), 702: (1991, 2100), 703: (1991, 2100), 704: (1991, 2100), 705: (1991, 2100), 652: (1956, 2100), 645: (1958, 2003), 651: (1955, 1978),
        615: (1962, 2100), 620: (1969, 2100), 680: (1967, 1990), 750: (1965, 2100), 700: (1950, 2001), 540: (1975, 2100), 541: (1975, 2100), 530: (1974, 1991), 812: (1975, 2100), 811: (1979, 1993), 630: (1990, 2100), 350: (1886, 1913), 375: (1917, 1950), 366: (1918, 2004), 367: (1918, 2004), 368: (1918, 2004), 490: (1886, 1886)}

# Capitals and their names, where the data has another one: code -> [(until, name, lat, lon)].
CAPITALS = {900: [((1927, 5, 9), 'Melbourne', -37.81, 144.96)], 260: [((1990, 10, 3), 'Bonn', 50.73, 7.10)], 640: [((1923, 10, 13), 'Constantinople', 41.01, 28.96)],
            365: [((1914, 9, 1), 'Saint Petersburg', 59.93, 30.32), ((1918, 3, 12), 'Petrograd', 59.93, 30.32)], 710: [((1928, 6, 8), 'Beijing', 39.90, 116.40), ((1937, 11, 20), 'Nanjing', 32.06, 118.78), ((1946, 5, 5), 'Chongqing', 29.56, 106.55), ((1949, 10, 1), 'Nanjing', 32.06, 118.78)],
            2: [(EVER, 'Washington', 38.90, -77.04)]}
SPELLING = {'Bukarest': 'Bucharest', 'Masqat': 'Muscat', "T'bilisi": 'Tbilisi', 'Tirane': 'Tirana', 'Singapore City': 'Singapore', 'Astrakhan': 'Astrakhan', 'Ulan Bator': 'Ulaanbaatar', 'Kuwait': 'Kuwait City'}

DOMINIONS = [20, 900, 920, 560, 21]
NATO = [2, 20, 200, 220, 211, 210, 212, 390, 385, 395, 325, 235]
WARSAW = [365, 290, 310, 355, 360, 339, 315]
# Friends (each list among themselves), enemies (pairs of lists) and wars of each date.
WORLD = {
    '1900': {'friends': [[255, 300, 325], [220, 365], [200] + DOMINIONS], 'enemies': [[[220], [255]], [[640], [365, 350, 355, 340]]], 'wars': [[[200], [563, 564]]]},
    '1910': {'friends': [[255, 300, 325], [220, 365, 200] + DOMINIONS, [200, 740], [365, 340, 341]], 'enemies': [[[220], [255]], [[640], [350, 355, 340, 341]], [[300], [340, 365]]], 'wars': []},
    '1914': {'friends': [[255, 300, 640], [220, 365, 200, 211, 340, 341] + DOMINIONS, [200, 740]], 'enemies': [[[640], [365, 340, 350]]], 'wars': [[[255, 300], [220, 365, 200, 211, 340, 341] + DOMINIONS]]},
    '1920': {'friends': [[220, 200, 211, 290, 360, 345, 315] + DOMINIONS], 'enemies': [[[365], [200, 220, 2, 740]], [[255], [220, 290]], [[310], [360, 315, 345]]], 'wars': [[[365], [290]], [[350], [640]]]},
    '1929': {'friends': [[220, 211, 290, 360, 345, 315], [200, 220] + DOMINIONS, [325, 310]], 'enemies': [[[365], [290, 360, 740]], [[255], [290]], [[310], [360, 315, 345]]], 'wars': []},
    '1939': {'friends': [[255, 325, 740], [200, 220, 290] + DOMINIONS, [325, 310, 255]], 'enemies': [[[365], [740, 375, 290, 360]], [[325], [350, 220]], [[2], [740, 255]]], 'wars': [[[255], [290, 200, 220] + DOMINIONS], [[740], [710]]]},
    '1940': {'friends': [[255, 325, 740], [200, 220] + DOMINIONS, [325, 310, 255]], 'enemies': [[[365], [740, 360, 200, 220]], [[325], [350, 220]], [[2], [740, 255]]], 'wars': [[[255], [200, 220] + DOMINIONS], [[740], [710]], [[365], [375]]]},
    '1947': {'friends': [NATO + DOMINIONS, [365, 290, 310, 355, 360, 339, 345, 315, 712, 731]], 'enemies': [[NATO, [365]], [[640, 350, 630], [365]], [[345], [325, 350]]], 'wars': []},
    '1950': {'friends': [NATO + [640, 350] + DOMINIONS, WARSAW + [265, 710, 731, 712], [2, 713, 732, 740]], 'enemies': [[NATO + [260, 640, 350, 740], WARSAW + [265]], [[2, 713, 732], [710, 731]], [[750], [770]], [[666], [651, 652, 663, 645]], [[345], [365, 355]]], 'wars': []},
    '1960': {'friends': [NATO + [260, 640, 350] + DOMINIONS, WARSAW + [265, 712], [710, 731, 816], [2, 713, 732, 740, 817, 840, 800]], 'enemies': [[NATO + [260, 640, 350], WARSAW + [265]], [[2, 713, 732, 817], [710, 731, 816]], [[750], [770]], [[666], [651, 652, 663, 645]], [[2], [40]]], 'wars': []},
    '1970': {'friends': [NATO + [260, 640, 350] + DOMINIONS, WARSAW[:-1] + [315, 265, 712, 40], [731, 816, 365], [2, 713, 732, 740, 817, 840, 800, 630]], 'enemies': [[NATO + [260, 640, 350], WARSAW + [265]], [[2, 713, 732], [710, 731]], [[365], [710]], [[750], [770]], [[666], [651, 652, 663, 645]], [[2], [40]]], 'wars': [[[816], [817, 2]]]},
    '1980': {'friends': [NATO + [260, 640, 350, 230] + DOMINIONS, WARSAW + [265, 712, 40, 816], [2, 713, 732, 740, 840, 800, 666, 670]], 'enemies': [[NATO + [260, 640, 350], WARSAW + [265]], [[2], [630]], [[732], [731]], [[365], [710, 700]], [[816], [710]], [[750], [770]], [[666], [652, 645, 620]], [[645], [630]], [[2], [40]]], 'wars': []},
    '1990': {'friends': [NATO + [260, 640, 350, 230] + DOMINIONS, [2, 713, 732, 740, 840, 800, 666, 670, 690], [365, 712, 40]], 'enemies': [[[732], [731]], [[2], [630, 620, 40]], [[750], [770]], [[666], [652, 645, 620]], [[645], [630, 690, 670]]], 'wars': []},
    '2000': {'friends': [NATO + [260, 640, 350, 230, 290, 310, 316] + DOMINIONS, [2, 713, 732, 740, 840, 800, 666, 670, 690], [365, 370, 371, 705]], 'enemies': [[[732], [731]], [[2], [630, 645, 620, 40]], [[750], [770]], [[666], [652, 630]], [[371], [373]], [[713], [710]]], 'wars': []},
    '2010': {'friends': [NATO + [260, 640, 350, 230, 290, 310, 316, 317, 360, 355, 366, 367, 368, 344, 349, 339] + DOMINIONS, [2, 713, 732, 740, 840, 666, 670, 690], [365, 370, 371, 705], [710, 770]], 'enemies': [[[732, 740], [731]], [[2], [630, 731]], [[750], [770]], [[666, 670], [630]], [[365], [372]], [[371], [373]]], 'wars': []},
    '2020': {'friends': [NATO + [260, 640, 350, 230, 290, 310, 316, 317, 360, 355, 366, 367, 368, 344, 349, 339, 341] + DOMINIONS, [2, 713, 732, 740, 840, 666, 670, 690], [365, 370, 371, 705, 652], [710, 770, 731]], 'enemies': [[[732, 740], [731]], [[2], [630, 731]], [[750], [770, 710]], [[666, 670, 696], [630]], [[365], [369, 372]], [[NATO + [290, 366, 367, 368]][0], [365]], [[371], [373, 640]], [[713], [710]]], 'wars': []},
}
for new, old in (('1930', '1929'), ('1962', '1960'), ('1991', '1990')):
    WORLD[new] = WORLD[old]

TOWNS = 900            # on the whole map
TOWN_GAP_KM = 150.0


def owner_of(code, day):
    for _ in range(3):
        for start, end, owner in OWNERS.get(code, []):
            if start <= day < end:
                code = owner
                break
        else:
            return code
    return code


def at_time(table, code, day, usual):
    for end, what in table.get(code, []):
        if day < end:
            return what
    return usual


def hex_at(lat, lon):
    x, y = (lon + 180.0) % 360.0 * KM_PER_DEGREE, (NORTH - lat) * KM_PER_DEGREE
    row = min(ROWS - 1, max(0, round(y / ROW)))
    return row * COLS + round(x / HEX - 0.5 * (row & 1)) % COLS


def around(h):
    r, c = divmod(h, COLS)
    odd = r & 1
    for dc, dr in ((1, 0), (-1, 0), (odd, 1), (odd - 1, 1), (odd, -1), (odd - 1, -1)):
        if 0 <= r + dr < ROWS:
            yield (r + dr) * COLS + (c + dc) % COLS


def rings(shape):
    return shape['coordinates'] if shape['type'] == 'Polygon' else [r for p in shape['coordinates'] for r in p]


def fill(grid, shape, value):
    lines = {}
    for ring in rings(shape):
        for p, q in zip(ring, ring[1:]):
            y0, y1, x0, x1 = (NORTH - p[1]) * KM_PER_DEGREE / ROW, (NORTH - q[1]) * KM_PER_DEGREE / ROW, p[0], q[0]
            if y0 == y1:
                continue
            if y0 > y1:
                y0, y1, x0, x1 = y1, y0, x1, x0
            for r in range(max(0, math.ceil(y0)), min(ROWS - 1, math.ceil(y1) - 1) + 1):
                lines.setdefault(r, []).append((x0 + (x1 - x0) * (r - y0) / (y1 - y0) + 180.0) * KM_PER_DEGREE / HEX - 0.5 * (r & 1))
    for r, xs in lines.items():
        xs.sort()
        for a, b in zip(xs[::2], xs[1::2]):
            a, b = max(0, math.ceil(a)), min(COLS - 1, math.floor(b))
            if b >= a:
                grid[r * COLS + a:r * COLS + b + 1] = bytes([value]) * (b - a + 1)


def one_date(job):
    folder, name, land, places = job
    day = DATES[name]
    shapes = []
    for f in json.load(open(os.path.join(folder, 'cshapes2.geojson'), encoding='utf8'))['features']:
        p = f['properties']
        if p['gwcode'] and (p['gwsyear'], p['gwsmonth'], p['gwsday']) <= day <= (p['gweyear'], p['gwemonth'], p['gweday']):
            shapes.append((int(p['gwcode']), p, f['geometry']))
    codes, capitals, titles = [], {}, {}
    grid = bytearray(COLS * ROWS)
    for code, p, shape in sorted(shapes, key=lambda s: -s[1]['area']):
        owner = owner_of(code, day)
        if owner not in codes:
            codes.append(owner)
        if owner == code or owner not in capitals:
            capitals[owner] = (p['capname'], p['caplat'], p['caplong'])
            titles[owner] = p['cntry_name']
        fill(grid, shape, codes.index(owner) + 1)
    if day < (1932, 9, 23):
        codes.append(NEJD)
        capitals[NEJD] = ('Riyadh', 24.65, 46.71)
        number = len(codes)
        for h in range(hex_at(31.0, 0) // COLS * COLS, hex_at(16.0, 0) // COLS * COLS):
            lon = (h % COLS) * 360.0 / COLS - 180.0
            if not grid[h] and land[h] and 38.0 < lon < 56.0:
                grid[h] = number
    # Land that nobody has goes to the nearest neighbour, Greenland to Denmark.
    if 390 in codes:
        dane = codes.index(390) + 1
        for h in range(0, hex_at(59.5, 0)):
            lat = NORTH - h // COLS * ROW / KM_PER_DEGREE
            lon = (h % COLS) * 360.0 / COLS - 180.0
            if land[h] and not grid[h] and (-73.0 if lat > 78 else -58.0) < lon < -11.0:
                grid[h] = dane
    for h in range(len(grid)):
        if not land[h]:
            grid[h] = 0
    edge = collections.deque(h for h in range(len(grid)) if grid[h] and any(land[n] and not grid[n] for n in around(h)))
    while edge:
        h = edge.popleft()
        for n in around(h):
            if land[n] and not grid[n]:
                grid[n] = grid[h]
                edge.append(n)
    # Islands far from everybody: whoever is nearest, looked for over the sea.
    alone = sum(1 for h in range(len(grid)) if land[h] and not grid[h])
    if alone:
        reach = bytearray(grid)
        edge = collections.deque(h for h in range(len(grid)) if grid[h] and any(not land[n] for n in around(h)))
        while edge and alone > 0:
            h = edge.popleft()
            for n in around(h):
                if not reach[n]:
                    reach[n] = reach[h]
                    edge.append(n)
                    if land[n]:
                        grid[n] = reach[h]
                        alone -= 1
    for code in capitals:
        for end, title, lat, lon in CAPITALS.get(code, []):
            if day < end:
                capitals[code] = (title, lat, lon)
                break
    # A small country has at least the land of its capital.
    kept = []
    for code in codes:
        number, (_, lat, lon) = codes.index(code) + 1, capitals[code]
        h = hex_at(lat, lon)
        if grid.count(number) == 0:
            spot = h if land[h] else next((n for n in around(h) if land[n]), -1)
            if spot < 0:
                continue
            grid[spot] = number
        kept.append(code)
    table = bytearray(256)
    for i, code in enumerate(kept):
        table[codes.index(code) + 1] = i + 1
    grid = grid.translate(bytes(table))
    # Towns: the capitals, then the biggest everywhere, never too close together.
    towns = [[] for _ in kept]
    squares = {}

    def free(x, y, gap):
        return all(math.dist((x, y), q) >= gap for i in (-1, 0, 1) for j in (-1, 0, 1) for q in squares.get((int(x // TOWN_GAP_KM) + i, int(y // TOWN_GAP_KM) + j), []))

    def put(owner, title, lat, lon, people):
        x, y = (lon + 180.0) * KM_PER_DEGREE, (NORTH - lat) * KM_PER_DEGREE
        squares.setdefault((int(x // TOWN_GAP_KM), int(y // TOWN_GAP_KM)), []).append((x, y))
        towns[owner].append([title, round(lat, 3), round(lon, 3), people_then(day[0], lat, lon, people)])
    for i, code in enumerate(kept):
        title, lat, lon = capitals[code]
        near = [p for p in places if abs(p[1] - lat) < 0.5 and abs(p[2] - lon) < 0.7]
        best = max(near, key=lambda p: p[3]) if near else None
        title = title.split('(')[0].replace('\ufffd', 'e').strip()
        put(i, SPELLING.get(title, title), lat, lon, best[3] if best else 60000)
    count = len(kept)
    for title, lat, lon, people in places:
        if count >= TOWNS:
            break
        h = hex_at(lat, lon)
        owner = grid[h] or next((grid[n] for n in around(h) if grid[n]), 0)
        x, y = (lon + 180.0) * KM_PER_DEGREE, (NORTH - lat) * KM_PER_DEGREE
        if owner and free(x, y, TOWN_GAP_KM):
            put(owner - 1, title, lat, lon, people)
            count += 1
    borders = set()
    for h in range(len(grid)):
        a = grid[h]
        if a:
            for n in (h + 1 if (h + 1) % COLS else h, h + COLS if h + COLS < len(grid) else h):
                if grid[n] and grid[n] != a:
                    borders.add((min(kept[a - 1], kept[grid[n] - 1]), max(kept[a - 1], kept[grid[n] - 1])))
    entry = [{'code': c, 'name': at_time(OLD_NAMES, c, day, NAMES.get(c, titles.get(c, '').split('(')[0].strip())),
              'flag': at_time(OLD_FLAGS, c, day, FLAGS.get(c, '')), 'bloc': 'east' if c in EAST and EAST[c][0] <= day[0] <= EAST[c][1] else 'west',
              'towns': towns[i]} for i, c in enumerate(kept)]
    return name, bytes(grid), entry, borders


# Millions of people on the land of each country of 2020: in 1900, 1950 and 2020 (rounded).
PEOPLE = {2: (76, 158, 331), 20: (5.5, 14, 38), 31: (.05, .08, .39), 40: (1.7, 5.9, 11.3), 41: (1.6, 3.2, 11.4), 42: (.5, 2.4, 10.8), 51: (.7, 1.4, 3), 52: (.27, .65, 1.4), 53: (.2, .2, .29), 70: (13.6, 28, 126), 80: (.04, .07, .4), 90: (1.4, 3.1, 17.9), 91: (.5, 1.5, 9.9), 92: (.9, 2.2, 6.5), 93: (.45, 1.3, 6.6),
          94: (.3, .97, 5.1), 95: (.27, .86, 4.3), 100: (4, 12, 50.9), 101: (2.5, 5.5, 28.4), 110: (.29, .41, .79), 115: (.08, .2, .59), 130: (1.4, 3.5, 17.6), 135: (3.8, 7.8, 33), 140: (17.4, 54, 212.6), 145: (1.7, 3.1, 11.7), 150: (.5, 1.5, 7.1), 155: (3, 6.6, 19.1), 160: (4.7, 17, 45.4), 165: (.9, 2.2, 3.5),
          200: (39, 50, 67), 205: (3.2, 2.9, 4.9), 210: (5.1, 10, 17.4), 211: (6.7, 8.6, 11.6), 212: (.24, .3, .63), 220: (40.6, 41.8, 65.3), 225: (3.3, 4.7, 8.7), 230: (18.6, 28, 46.8), 235: (5.4, 8.4, 10.2), 260: (45, 68, 83.8), 290: (24.7, 24.8, 37.8), 305: (6, 6.9, 9), 310: (7.1, 9.3, 9.7), 316: (9.3, 8.9, 10.7), 317: (2.8, 3.5, 5.5),
          325: (33, 47, 60), 338: (.18, .3, .44), 339: (.8, 1.2, 2.9), 340: (4.3, 6.2, 6.9), 341: (.24, .4, .63), 343: (.9, 1.2, 2.1), 344: (3, 3.9, 4.1), 346: (1.6, 2.7, 3.3), 347: (.5, .73, 1.8), 349: (1.3, 1.5, 2.1), 350: (5, 7.6, 10.4), 352: (.23, .5, 1.2), 355: (4, 7.3, 6.9), 359: (1.7, 2.3, 4), 360: (11, 16.3, 19.2),
          365: (71, 103, 146), 366: (.96, 1.1, 1.3), 367: (1.9, 1.9, 1.9), 368: (2.4, 2.6, 2.7), 369: (29, 37, 43.7), 370: (6.5, 7.7, 9.4), 371: (.8, 1.35, 3), 372: (1.9, 3.5, 4), 373: (1.7, 2.9, 10.1), 375: (2.7, 4, 5.5), 380: (5.1, 7, 10.1), 385: (2.2, 3.3, 5.4), 390: (2.5, 4.3, 5.8), 395: (.08, .14, .34),
          402: (.15, .18, .56), 404: (.3, .5, 2), 411: (.13, .23, 1.4), 420: (.14, .27, 2.4), 432: (2, 4.7, 20), 433: (1.2, 2.5, 16.7), 434: (.9, 2.3, 12.1), 435: (.4, .66, 4.6), 436: (1.3, 2.6, 24), 437: (1.2, 2.6, 26.4), 438: (1.6, 3.1, 13), 439: (2, 4.3, 20.9), 450: (.6, .93, 5), 451: (1, 1.9, 8), 452: (2, 5, 31), 461: (.6, 1.4, 8.3),
          471: (2.5, 4.5, 26.5), 475: (16, 38, 206), 481: (.3, .47, 2.2), 482: (.8, 1.3, 4.8), 483: (1.4, 2.5, 16.4), 484: (.5, .8, 5.5), 490: (9, 12.2, 89.6), 500: (2.5, 5.2, 45.7), 501: (2.5, 6.1, 53.8), 510: (4, 7.7, 59.7), 516: (1.1, 2.3, 11.9), 517: (1.1, 2.2, 13), 520: (1, 2.3, 15.9), 522: (.03, .06, .99), 530: (10, 18, 115),
          531: (.5, 1.1, 3.5), 540: (3, 4.5, 32.9), 541: (3.8, 6.4, 31.3), 551: (.9, 2.3, 18.4), 552: (1, 2.7, 14.9), 553: (.9, 2.9, 19.1), 560: (5, 13.7, 59.3), 565: (.15, .49, 2.5), 570: (.35, .73, 2.1), 571: (.12, .41, 2.4), 572: (.09, .27, 1.2), 580: (2.5, 4.1, 27.7), 581: (.08, .16, .87), 590: (.37, .49, 1.3),
          600: (5, 9, 36.9), 615: (5, 8.9, 43.9), 616: (1.9, 3.6, 11.8), 620: (.8, 1.1, 6.9), 625: (4, 6, 43.8), 626: (1.2, 2.6, 11.2), 630: (10, 17, 84), 640: (12.5, 21.4, 84.3), 645: (2.2, 5.7, 40.2), 651: (10, 20.7, 102), 652: (1.8, 3.4, 17.5), 660: (.5, 1.3, 6.8), 663: (.25, .48, 10.2), 666: (.6, 2.2, 13.7), 670: (2.1, 3.1, 34.8),
          678: (2.8, 4.8, 29.8), 690: (.05, .15, 4.3), 692: (.07, .12, 1.7), 694: (.01, .025, 2.9), 696: (.04, .07, 9.9), 698: (.35, .46, 5.1), 700: (4.5, 7.8, 38.9), 701: (.8, 1.2, 6), 702: (.9, 1.5, 9.5), 703: (1, 1.7, 6.5), 704: (3.5, 6.3, 33.5), 705: (4, 6.7, 18.8), 710: (400, 544, 1439), 712: (.6, .78, 3.3), 713: (3, 7.6, 23.8),
          731: (4.3, 10.5, 25.8), 732: (8.7, 19, 51.3), 740: (44, 83, 126), 750: (238, 376, 1380), 760: (.2, .18, .77), 770: (22, 37.5, 221), 771: (29, 38, 165), 775: (10.5, 17.5, 54.4), 780: (3.6, 8, 21.4), 790: (4.7, 8.5, 29), 800: (7, 20.7, 69.8), 811: (2.2, 4.4, 16.7), 812: (1.1, 1.7, 7.3), 816: (14, 25, 97), 820: (2.5, 6.1, 32.4),
          830: (.23, 1, 5.85), 835: (.02, .05, .44), 840: (8, 18.6, 109.6), 850: (42, 70, 273.5), 860: (.3, .43, 1.3), 900: (3.8, 8.2, 25.5), 910: (1.2, 1.7, 8.9), 920: (.8, 1.9, 4.8), 940: (.09, .09, .69), 950: (.12, .29, .9)}


# How rich and advanced each country of 2020 was in 1900, 1950 and 2020: 1 is the most advanced of the time.
# Rough steps after the income per person (Maddison Project), closer together than the money itself.
RICH = {2: (1, 1, 1), 20: (.85, .9, .9), 200: (1, .85, .9), 205: (.7, .6, 1), 210: (.9, .75, .95), 211: (.9, .75, .9), 212: (.8, .85, 1), 220: (.8, .75, .9), 225: (.95, .95, 1), 230: (.6, .5, .8), 235: (.5, .45, .77), 260: (.88, .7, .95), 290: (.5, .5, .75), 305: (.75, .6, .95), 310: (.55, .5, .75), 316: (.7, .65, .8), 317: (.5, .5, .75),
        325: (.6, .6, .85), 338: (.5, .4, .85), 339: (.25, .25, .55), 340: (.4, .4, .6), 341: (.3, .35, .6), 343: (.35, .35, .55), 344: (.45, .45, .7), 346: (.35, .35, .55), 347: (.25, .3, .5), 349: (.5, .5, .8), 350: (.5, .45, .7), 352: (.45, .45, .8), 355: (.45, .45, .65), 359: (.4, .45, .5), 360: (.45, .45, .7),
        365: (.55, .62, .72), 366: (.6, .6, .8), 367: (.6, .6, .75), 368: (.5, .55, .8), 369: (.5, .55, .48), 370: (.45, .5, .6), 371: (.35, .45, .5), 372: (.4, .45, .5), 373: (.4, .45, .55), 375: (.55, .7, .9), 380: (.75, .85, .95), 385: (.7, .8, 1), 390: (.85, .85, .95), 395: (.6, .75, .95),
        31: (.4, .5, .75), 40: (.5, .5, .45), 41: (.25, .22, .22), 42: (.3, .3, .55), 51: (.4, .4, .45), 52: (.45, .5, .65), 53: (.45, .5, .6), 70: (.45, .5, .58), 80: (.35, .35, .4), 90: (.3, .35, .4), 91: (.3, .3, .32), 92: (.3, .35, .42), 93: (.3, .33, .32), 94: (.35, .4, .58), 95: (.4, .45, .65), 100: (.35, .42, .5), 101: (.35, .7, .3), 110: (.35, .35, .5), 115: (.35, .35, .45),
        130: (.33, .37, .45), 135: (.35, .4, .48), 140: (.35, .4, .52), 145: (.33, .35, .38), 150: (.35, .35, .5), 155: (.6, .6, .65), 160: (.75, .7, .62), 165: (.65, .7, .65), 560: (.5, .5, .5), 565: (.25, .4, .42), 571: (.2, .2, .52), 590: (.35, .4, .62), 600: (.28, .33, .4), 615: (.35, .38, .45), 616: (.32, .35, .45), 620: (.25, .28, .45), 651: (.35, .35, .45), 625: (.22, .25, .3),
        630: (.32, .38, .5), 640: (.42, .42, .7), 645: (.3, .38, .45), 652: (.33, .38, .25), 660: (.38, .45, .5), 663: (.28, .33, .45), 666: (.4, .6, .87), 670: (.22, .4, .85), 678: (.2, .22, .2), 690: (.25, .8, .9), 692: (.25, .4, .85), 694: (.2, .6, 1), 696: (.2, .3, 1), 698: (.2, .22, .75), 700: (.2, .22, .22), 701: (.28, .42, .5), 702: (.25, .38, .35), 703: (.25, .38, .38), 704: (.28, .42, .42), 705: (.3, .5, .65),
        710: (.3, .25, .58), 712: (.2, .28, .45), 713: (.33, .38, .92), 731: (.28, .32, .25), 732: (.3, .32, .9), 740: (.5, .5, .9), 750: (.32, .3, .4), 760: (.2, .2, .42), 770: (.28, .28, .33), 771: (.27, .26, .35), 775: (.28, .25, .32), 780: (.33, .38, .48), 790: (.22, .22, .3), 800: (.32, .32, .57), 811: (.25, .26, .33), 812: (.22, .22, .38), 816: (.27, .26, .45), 820: (.35, .42, .7), 830: (.45, .52, 1), 835: (.3, .6, .9), 840: (.32, .36, .42),
        850: (.33, .3, .48), 900: (1, .9, .95), 910: (.15, .2, .3), 920: (1, .9, .88), 950: (.25, .35, .45), 452: (.25, .32, .35), 475: (.22, .25, .34), 501: (.22, .25, .34), 437: (.2, .25, .35), 481: (.2, .35, .52), 411: (.2, .28, .5), 540: (.22, .3, .38), 572: (.2, .28, .42)}


def rich(code, year):
    a, b, c = RICH.get(code, (.2, .22, .28))
    return a + (b - a) * (year - 1900) / 50.0 if year < 1950 else b + (c - b) * (year - 1950) / 70.0


def people_of(code, year):
    """Millions of people on the land of a country of 2020 in another year."""
    a, b, c = PEOPLE.get(code, (.2, .3, .6))
    return a * (b / a) ** ((year - 1900) / 50.0) if year < 1950 else b * (c / b) ** ((year - 1950) / 70.0)


def in_big_towns(year):
    """At most this share of the people of a country lives in the towns on the map."""
    return 0.25 + 0.4 * (year - 1900) / 120.0


# How many times as many of today's people lived there in 1900, compared with the world.
OLD_SHARE = [((35, 72, -12, 45), 2.5), ((18, 50, 73, 135), 1.25), ((-36, 34, -19, 51), 0.45), ((-56, 24, -118, -34), 0.45), ((24, 60, -130, -60), 0.75), ((-12, 24, 92, 135), 0.75)]


def old_share(lat, lon):
    for (a, b, c, d), s in OLD_SHARE:
        if a <= lat <= b and c <= lon <= d:
            return s
    return 1.0


def people_then(year, lat, lon, now):
    """How many people a town had, from how many it has today: in 1900 about an eighth."""
    return max(8000, round(now * (0.125 * old_share(lat, lon)) ** ((2020 - year) / 120.0), -3))


def people(places, land, kinds):
    """How thickly people live: from how big the towns around are, and from the land."""
    grow = {2: 1.0, 3: 1.2, 4: 0.6, 5: 0.7, 6: 0.25, 7: 0.05, 8: 0.05, 9: 0.35, 10: 0.03, 11: 0.0}
    out = []
    for old in (True, False):
        step = 4  # worked out for blocks of 4 x 4 hexes
        wide, high = COLS // step, ROWS // step + 1
        sums = [0.0] * (wide * high)
        for _, lat, lon, many in places:
            share = old_share(lat, lon) if old else 1.0
            h = hex_at(lat, lon)
            r, c = h // COLS // step, h % COLS // step
            weight = share * many ** 0.75
            for dr in range(-5, 6):
                for dc in range(-5, 6):
                    d = dr * dr + dc * dc
                    if d <= 25 and 0 <= r + dr < high:
                        sums[(r + dr) * wide + (c + dc) % wide] += weight * math.exp(-d / 6.0)
        top = sorted(sums)[int(len(sums) * 0.9985)]
        block = [min(1.0, s / top) ** 0.8 for s in sums]
        grid = bytearray(COLS * ROWS)
        for h in range(COLS * ROWS):
            if land[h]:
                r, c = divmod(h, COLS)
                grid[h] = min(255, round(255 * (0.004 + block[r // step * wide + min(wide - 1, c // step)]) / 1.21 * grow.get(kinds[h], 1.0)))
        out.append(bytes(grid))
    return out


def on_the_land(weights, modern, codes, towns):
    """The three pictures of people.bin: all people who do not live in a town on the map."""
    out = []
    for year, mix in ((1900, 0.0), (1950, 0.5), (2020, 1.0)):
        sums = [0.0] * 256
        for m, a, b in zip(modern, *weights):
            sums[m] += a + (b - a) * mix
        each = [0.0] * 256
        for i, code in enumerate(codes):
            millions = people_of(code, year)
            if sums[i + 1] > 0:
                each[i + 1] = max(0.2 * millions, millions - towns[year].get(i + 1, 0.0) / 1e6) * 1e6 / sums[i + 1]
        grid = bytearray(len(modern))
        for h, (m, a, b) in enumerate(zip(modern, *weights)):
            many = (a + (b - a) * mix) * each[m]
            if many >= 10.0:
                grid[h] = min(255, round(math.log(many / 10.0) / math.log(1.05)))
        out.append(bytes(grid))
    return b''.join(out)


def main():
    folder = sys.argv[1]
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data', 'earth')
    began = time.time()
    pixels = zlib.decompress(open(os.path.join(here, 'kinds.bin'), 'rb').read())
    per_km = 1.0 / KM
    kinds = bytearray()
    for r in range(ROWS):
        y = int(ROW * r * per_km + 0.5)
        if y < HIGH:
            line = pixels[y * WIDE:(y + 1) * WIDE]
            kinds += bytes(line[int(HEX * (c + 0.5 * (r & 1)) * per_km + 0.5) % WIDE] for c in range(COLS))
        else:
            kinds += bytes(COLS)
    land = bytes(1 if k >= 2 else 0 for k in kinds)
    places = []
    for f in json.load(open(os.path.join(folder, 'ne_10m_populated_places_simple.geojson'), encoding='utf8'))['features']:
        p = f['properties']
        if p['pop_max'] > 0 and -56 < p['latitude'] < 83:
            places.append((p['nameascii'] or p['name'], p['latitude'], p['longitude'], p['pop_max']))
    places.sort(key=lambda p: (-p[3], p[0]))
    print('%5.1f s  land and towns' % (time.time() - began), flush=True)
    with multiprocessing.Pool(max(1, min(len(DATES), os.cpu_count() - 4))) as pool:
        waiting = pool.apply_async(people, (places, land, bytes(kinds)))
        done = pool.map(one_date, [(folder, name, land, places) for name in DATES], 1)
        weights = waiting.get()
    # Towns never have more people than fits the country, and the rest live on the land.
    modern, codes_now = next((grid, [e['code'] for e in entry]) for name, grid, entry, _ in done if name == '2020')
    towns = {}
    for name, grid, entry, _ in done:
        year = DATES[name][0] if name != '2020' else 2020
        here_now = {}  # country of 2020 -> its towns
        for e in entry:
            for town in e['towns']:
                h = hex_at(town[1], town[2])
                here_now.setdefault(modern[h] or next((modern[n] for n in around(h) if modern[n]), 0), []).append(town)
        for m, list_ in here_now.items():
            most = in_big_towns(year) * (people_of(codes_now[m - 1], year) if m else 1.0) * 1e6
            many = sum(t[3] for t in list_)
            if many > most:
                for t in list_:
                    t[3] = max(2000, round(t[3] * most / many, -3))
        # Richer or poorer: the home country, and the average of everybody it rules.
        many, wealth = [0.0] * len(entry), [0.0] * len(entry)
        land_of = collections.Counter(zip(grid, modern))
        whole = collections.Counter(modern)
        for (i, m), n in land_of.items():
            if i and m:
                people_here = people_of(codes_now[m - 1], year) * n / whole[m]
                many[i - 1] += people_here
                wealth[i - 1] += people_here * rich(codes_now[m - 1], year)
        for i, e in enumerate(entry):
            code = {255: 260, 265: 260, 300: 305, 315: 316, 345: 340, 730: 732, 817: 816, 680: 678, 563: 560, 564: 560, NEJD: 670, 711: 760, 511: 510}.get(e['code'], e['code'])
            e['technology'] = round(rich(code, year), 3)
            e['wealth'] = round(wealth[i] / many[i], 3) if many[i] else e['technology']
        towns[year] = {m: sum(t[3] for t in list_) for m, list_ in here_now.items()}
    with open(os.path.join(here, 'people.bin'), 'wb') as f:
        f.write(zlib.compress(on_the_land(weights, modern, codes_now, towns), 9))
    # One colour for each country at all dates, unlike those of its neighbours.
    beside = collections.defaultdict(set)
    codes = []
    for _, _, entry, borders in done:
        for a, b in borders:
            beside[a].add(b)
            beside[b].add(a)
        codes += [e['code'] for e in entry if e['code'] not in codes]
    colours = dict(COLOURS)
    choice = [tuple(int(255 * v) for v in colorsys.hsv_to_rgb(h / 18.0, s, v)) for h in range(18) for s, v in ((0.55, 0.85), (0.4, 0.65))]
    for i, code in enumerate(codes):
        if code not in colours:
            others = [colours[n] for n in beside[code] if n in colours] or [(0, 0, 0)]
            colours[code] = max(choice, key=lambda c: (min(150, min(math.dist(c, o) for o in others)), -((choice.index(c) * 7 + i * 5) % 36)))
    out = {'dates': {}}
    print('no flag: %s' % sorted({e['code'] for _, _, entry, _ in done for e in entry if not e['flag']}))
    for name, grid, entry, _ in done:
        with open(os.path.join(here, 'owners_%s.bin' % name), 'wb') as f:
            f.write(zlib.compress(grid, 9))
        for e in entry:
            e['colour'] = list(colours[e['code']])
        out['dates'][name] = {'countries': entry, **WORLD[name]}
        print('%s: %3d countries, %d towns, under 5 hexes: %d. Biggest: %s' % (name, len(entry), sum(len(e['towns']) for e in entry), sum(1 for i in range(len(entry)) if grid.count(i + 1) < 5),
              ', '.join('%s %d' % (entry[i]['name'], n) for n, i in sorted(((grid.count(i + 1), i) for i in range(len(entry))), reverse=True)[:6])))
    with open(os.path.join(here, 'nations.json'), 'w', encoding='utf8') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    # Names for the places that grow up during the game.
    with open(os.path.join(here, 'places.json'), 'w', encoding='utf8') as f:
        json.dump([[p[0], round(p[1], 2), round(p[2], 2)] for p in places], f, ensure_ascii=False, separators=(',', ':'))
    print('%5.1f s  written' % (time.time() - began))


if __name__ == '__main__':
    main()
