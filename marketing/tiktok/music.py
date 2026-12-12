#!/usr/bin/env python3
"""
Eigene Musik (lizenzfrei) für den TikTok-Baukasten – jedes Video bekommt einen eigenen Song.
Aufruf: music.py <ausgabe.wav> <anzahl_szenen> [stil] [startwert]

Stile (alle passen auf das Raster: Intro 2,6 s, jede Szene 3,6 s, Abschluss 3 s):
  drama    – ernst, Moll, 100 BPM, schwere Trommeln, Streicherfläche
  upbeat   – fröhlich, Dur, 133 BPM, Klatschen, helle Arpeggios
  chill    – Lo-Fi, 100 BPM, E-Piano, weicher Beat
  playful  – verspielt, Dur, 100 BPM, Zupf-Melodie, Pfeif-Lead
  epic     – groß, Moll, 133 BPM halbe Zeit, Pauken, Bläser-Akkorde
  tech     – modern, 133 BPM, pumpender Bass, Synth-Stabs
  funk     – lässig, 100 BPM, synkopierter Bass, Clavinet-Zupfer
  ambient  – ruhig, schwebende Flächen, Klavier-Arpeggio, kaum Schlagzeug
  house    – 133 BPM, durchgehende Bass-Drum, Offbeat-Bass, Orgel-Akkorde
  trap     – halbe Zeit, tiefer 808-Bass, schnelle Hi-Hat-Rollen, dunkle Glocke
  synthwave– 133 BPM, 80er-Synths, Achtel-Bass, Gated-Snare, Arpeggio
  piano    – ernst, Klavier-Akkorde, leiser Beat, Moll
  garage   – 2-Step, verschobene Bass-Drum, kurze Orgel-Stabs, Swing-Hi-Hats
  cinematic– Streicher-Ostinato in Sechzehnteln, tiefe Schläge, steigt mit jeder Szene an
  latin    – Dembow-Rhythmus (3-3-2), Marimba-Melodie, warmer Bass
  disco    – 133 BPM, Bass-Drum auf jedem Schlag, Oktav-Bass, offene Hi-Hat im Offbeat, Streicher-Stöße
  jazz     – Swing mit Ride-Becken, laufender Kontrabass, Klavier-Akkorde (Septimen)
  reggae   – One-Drop (Bass-Drum und Snare auf 3), Offbeat-Akkorde, tiefer runder Bass, entspannt
  dnb      – Drum & Bass: schnelle Breakbeats mit Sechzehntel-Hi-Hats, tiefer schwebender Reese-Bass, Flächen
  bossa    – Bossa Nova: weiche Zupf-Akkorde im Bossa-Rhythmus, Shaker, Bass auf 1 und 3, leichtes Rimshot-Muster
  lullaby  – Spieluhr im 3/4-Takt, weiche Fläche, kein Schlagzeug – zum Einschlafen
  afro     – Afrobeats: 108 BPM, Log-Drum-Bass, Shaker, Clave-Rhythmus, helle Gitarren-Zupfer
  chiptune – 8-Bit-Videospiel: Rechteck-Melodie, schnelle Arpeggios, Rausch-Schlagzeug, 133 BPM
  rock     – Rock: verzerrte Powerchords in Achteln, treibender Bass, Backbeat-Snare, Becken, 133 BPM
  ska      – Ska: Offbeat-Gitarre (Skank), laufender Bass, Bläser-Stöße, schnelle Hi-Hats
  boombap  – Hip-Hop der 90er: staubige Drums mit Swing, Vinyl-Knistern, warme Jazz-Klavier-Akkorde, 90 BPM-Gefühl
  kalimba  – ruhig und freundlich: Kalimba-Melodie, weicher Beat mit Rimshot, runder Bass, 100 BPM – gut für Anleitungen
  gospel   – warm und gemeinsam: Orgel-Akkorde, Händeklatschen auf 2 und 4, Shuffle-Groove, Bass – 100 BPM
  steelpan – Karibik: Steel-Drum-Melodie, leichter Beat mit Shaker, runder Bass, Dur – 100 BPM
  tango    – Tango: harte Staccato-Bassschläge, Bandoneon-Akkorde, Habanera-Rhythmus, Moll – 100 BPM
  waltz    – Walzer: 3/4-Takt, Bass auf 1, Streicher-Akkorde auf 2 und 3, Glockenspiel-Melodie, Dur – 150 BPM
  celtic   – Irischer Jig: 6/8-Takt, Flöten-Melodie (pentatonisch), Bordun-Ton, weiche Rahmentrommel, G-Dur
Ohne Stil wird er aus dem Startwert (z. B. der Video-ID) gewählt.
"""
import sys, zlib
from synth import *

out, n_scenes = sys.argv[1], int(sys.argv[2])
style = sys.argv[3] if len(sys.argv) > 3 and sys.argv[3] else ''
seed_txt = sys.argv[4] if len(sys.argv) > 4 else style
seed = zlib.crc32(seed_txt.encode()) & 0xffffffff
STYLES = ['drama', 'upbeat', 'chill', 'playful', 'epic', 'tech', 'funk', 'ambient', 'house', 'trap', 'synthwave', 'piano', 'garage', 'cinematic', 'latin', 'disco', 'reggae', 'jazz', 'dnb', 'bossa', 'lullaby', 'afro', 'chiptune', 'rock', 'ska', 'kalimba', 'boombap', 'gospel', 'steelpan', 'tango', 'waltz', 'celtic']
if style not in STYLES:
    style = STYLES[seed % len(STYLES)]

HOOK, SCENE, END = 2.6, 3.6, 3.0
D = HOOK + n_scenes * SCENE + END
m = Mix(D, seed % 1000)

# Tonart: Grundton je Video verschieben (−3 … +3 Halbtöne)
shift = 2 ** (((seed >> 8) % 7 - 3) / 12)
def f(name): return N(name) * shift
MAJOR = [['C4', 'E4', 'G4'], ['A3', 'C4', 'E4'], ['F3', 'A3', 'C4'], ['G3', 'B3', 'D4']]
MAJOR2 = [['F3', 'A3', 'C4'], ['G3', 'B3', 'D4'], ['C4', 'E4', 'G4'], ['A3', 'C4', 'E4']]
MINOR = [['A3', 'C4', 'E4'], ['F3', 'A3', 'C4'], ['C4', 'E4', 'G4'], ['G3', 'B3', 'D4']]
MINOR2 = [['A3', 'C4', 'E4'], ['D3', 'F3', 'A3'], ['E3', 'G3', 'B3'], ['A3', 'C4', 'E4']]

def notes(ch): return [f(x) for x in ch]

def pluck(freq, dur=0.25, g=0.15):
    n = int(SR * dur); t = np.arange(n) / SR
    s = np.sign(np.sin(2 * np.pi * freq * t)) * 0.5 + np.sin(2 * np.pi * freq * 2 * t) * 0.3
    return lp(s * env(n, 0.002, dur / 4), 3000) * g

def whistle(freq, dur, g=0.12):
    n = int(SR * dur); t = np.arange(n) / SR
    vib = 1 + 0.006 * np.sin(2 * np.pi * 5.5 * t)
    s = np.sin(2 * np.pi * np.cumsum(freq * vib) / SR)
    e = np.minimum(1, t / 0.04) * np.minimum(1, np.maximum(0, (dur - t) / 0.08))
    return s * e * g

def tom(freq=110, g=0.8):
    n = int(SR * 0.5); t = np.arange(n) / SR
    fr = freq * (1 + 0.6 * np.exp(-t * 18))
    return np.sin(2 * np.pi * np.cumsum(fr) / SR) * env(n, 0.002, 0.22) * g

def brass(ch, dur, g=0.06):
    s = sum(tone(x, dur, 'saw', a=0.08, gain=g) + tone(x * 1.004, dur, 'saw', a=0.08, gain=g) + tone(x / 2, dur, 'saw', a=0.08, gain=g * 0.6) for x in ch)
    return lp(s, 1800)

def intro(B, rise=True):
    t = 0.3
    while t < HOOK - 0.05:
        m.add(lp(kick(), 300), t, 0.5); m.add(hat(g=0.16), t + B / 2, 1, 0.3); t += B
    if rise: m.add(riser(2.2, 0.32), 0.4)

def outro(ch, B):
    e0 = HOOK + n_scenes * SCENE
    m.add(crash(0.28), e0); m.add(kick(True), e0)
    m.add(chord(notes(ch) + [notes(ch)[0] * 2], END, 0.06, 3000), e0)
    m.add(lp(tone(f('A2') / 2, END, 'sine', a=0.01, d=1.2, gain=0.5), 200), e0)

def transitions(g=0.22):
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE
        m.add(whoosh(0.4, True, g), s0 - 0.38); m.add(crash(g), s0)

# ---------------------------------------------------------------- Stile
if style == 'drama':                      # 100 BPM, 6 Schläge pro Szene
    B = 0.6; prog = MINOR2
    m.add(lp(chord(notes(prog[0]), HOOK, 0.05, 700), 700), 0)
    for k in range(4): m.add(lp(kick(), 200), 0.3 + k * B, 0.7)
    m.add(riser(2.0, 0.3), 0.6)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(tom(70, 1.0), s0); m.add(crash(0.22), s0); m.add(whoosh(0.5, True, 0.2), s0 - 0.48)
        m.add(lp(chord(notes(ch), SCENE, 0.06, 1500), 1500), s0, 1, 0.1)
        m.add(lp(tone(notes(ch)[0] / 2, SCENE, 'saw', a=0.3, gain=0.25), 300), s0)
        for k in range(6):
            tt = s0 + k * B
            m.add(kick(), tt, 0.9 if k % 3 == 0 else 0.5)
            if k % 3 == 2: m.add(snare(0.8), tt)
            m.add(hat(g=0.12), tt + B / 2, 1, 0.2)
            m.add(lp(tone(notes(ch)[k % 3] * 2, B * 0.9, 'tri', a=0.01, d=0.4, gain=0.06), 2500), tt, 1, -0.2)
    outro(prog[0], B)

elif style == 'upbeat':                   # 133 BPM, 8 Schläge pro Szene
    B = 0.45; prog = MAJOR if seed % 2 else MAJOR2
    intro(B); m.add(lp(chord(notes(prog[0]), HOOK, 0.05), 900), 0)
    transitions()
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE
        m.add(kick(True), s0, 0.9)
        for k in range(8):
            tt = s0 + k * B; ch = prog[(sc * 2 + k // 4) % 4]
            if k: m.add(kick(), tt, 0.95)
            if k % 2: m.add(clap(), tt, 0.9)
            m.add(hat(), tt + B / 2, 1, 0.3); m.add(hat(g=0.15), tt + B / 4, 1, -0.3); m.add(hat(g=0.15), tt + 3 * B / 4, 1, -0.3)
            if k % 4 == 0: m.add(chord(notes(ch), 4 * B, 0.05, 4000), tt, 1, 0.15)
            for h in (0, B / 2): m.add(lp(tone(notes(ch)[0] / 2, B / 2 * 0.9, 'saw', a=0.004, d=0.12, gain=0.36), 700), tt + h)
            for q in range(4): m.add(tone(notes(ch)[q % 3] * 2, 0.1, 'tri', a=0.003, d=0.08, gain=0.07), tt + q * B / 4, 1, 0.25)
    outro(prog[0], B)

elif style == 'chill':                    # 100 BPM Lo-Fi
    B = 0.6; prog = [['F3', 'A3', 'C4', 'E4'], ['E3', 'G3', 'B3', 'D4'], ['D3', 'F3', 'A3', 'C4'], ['C3', 'E3', 'G3', 'B3']]
    m.add(lp(noise(int(SR * D)), 3000) * 0.012, 0)
    t = 0.3; k = 0
    while t < D - 0.3:
        ch = prog[(k // 6) % 4]
        if k % 6 in (0, 3): m.add(kick(soft=True), t, 1.0)
        if k % 6 in (2, 5): m.add(lp(snare(), 3500), t, 0.55)
        m.add(hat(g=0.14), t + B * 0.55, 1, 0.25)
        if k % 6 == 0:
            m.add(epiano(notes(ch), 6 * B, 0.09), t, 1, 0.1)
            m.add(lp(tone(notes(ch)[0] / 2, 6 * B * 0.95, 'sine', a=0.02, d=1.6, gain=0.33), 300), t)
        t += B; k += 1
    for sc in range(n_scenes): m.add(ding(1318 * shift, 0.14), HOOK + sc * SCENE + 0.02, 1, -0.15)
    m.add(epiano(notes(prog[0]) + [notes(prog[0])[1] * 2], END, 0.1), HOOK + n_scenes * SCENE)

elif style == 'playful':                  # 100 BPM, Zupfen + Pfeifen
    B = 0.6; prog = MAJOR2
    melody = [0, 2, 1, 2, 0, 1]
    for k in range(8): m.add(pluck(notes(prog[0])[k % 3] * 2, 0.2, 0.13), 0.2 + k * B / 2, 1, 0.2 if k % 2 else -0.2)
    m.add(lp(chord(notes(prog[0]), HOOK, 0.05, 2000), 2000), 0); m.add(riser(1.6, 0.25), 1.0)
    for k in range(4): m.add(lp(kick(), 500), 0.2 + k * B, 0.6)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(pop(900 * shift, 0.18), s0)
        for k in range(6):
            tt = s0 + k * B
            m.add(lp(kick(), 600), tt, 0.7 if k % 2 == 0 else 0.0)
            if k % 2: m.add(clap(), tt, 0.5)
            m.add(lp(tone(notes(ch)[0] / 2, B * 0.5, 'sine', a=0.005, d=0.2, gain=0.4), 300), tt)
            for q in range(2): m.add(pluck(notes(ch)[(k + q) % 3] * 2, 0.2, 0.11), tt + q * B / 2, 1, 0.2 - 0.4 * q)
        for i, d in enumerate(melody[:4]):
            m.add(whistle(notes(ch)[d] * 2, B * 1.4, 0.09), s0 + i * B * 1.5, 1, -0.1)
    outro(prog[2], B)

elif style == 'epic':                     # halbe Zeit (66,7 BPM gefühlt), große Pauken
    B = 0.45; prog = MINOR
    m.add(riser(2.4, 0.38), 0.2); m.add(lp(brass(notes(prog[0]), HOOK, 0.04), 900), 0)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(kick(True), s0, 1.0); m.add(crash(0.3), s0); m.add(whoosh(0.5, True, 0.22), s0 - 0.48)
        m.add(brass(notes(ch), SCENE * 0.95, 0.055), s0, 1, 0.1)
        for k in range(8):
            tt = s0 + k * B
            if k % 4 == 0: m.add(tom(65, 1.0), tt)
            if k % 4 == 2: m.add(snare(0.9), tt); m.add(tom(98, 0.5), tt + B / 2)
            m.add(hat(g=0.1), tt + B / 2, 1, 0.3)
        for q in range(8): m.add(lp(tone(notes(ch)[0] / 2, B * 0.45, 'saw', a=0.004, d=0.1, gain=0.3), 500), s0 + q * B)
    outro(prog[0], B)

elif style == 'funk':                     # 100 BPM, synkopiert
    B = 0.6; prog = [['A3', 'C4', 'E4'], ['D3', 'F3', 'A3'], ['G3', 'B3', 'D4'], ['C4', 'E4', 'G4']]
    for k in range(8): m.add(hat(g=0.18), 0.2 + k * B / 2)
    m.add(riser(1.8, 0.25), 0.8)
    for pos in (0, 0.75, 1.5, 2.5, 3.25): m.add(lp(tone(f('A2'), B * 0.35, 'sq', a=0.003, d=0.12, gain=0.28), 500), 0.2 + pos * B * 0.66)
    m.add(lp(chord(notes([['A3', 'C4', 'E4']][0]), HOOK, 0.05, 1500), 1500), 0)
    bass_pat = [(0, 1.0), (0.75, 0.6), (1.5, 0.8), (2.5, 1.0), (3.25, 0.6), (4.0, 0.8), (5.0, 0.7)]
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(crash(0.18), s0)
        for k in range(6):
            tt = s0 + k * B
            if k in (0, 3): m.add(kick(), tt, 0.95)
            if k in (1.5,): pass
            if k in (1, 4): m.add(snare(0.85), tt)
            for q in range(4): m.add(hat(g=0.12 if q % 2 else 0.18), tt + q * B / 4, 1, 0.25)
        m.add(kick(), s0 + 2.5 * B, 0.7)
        for pos, g in bass_pat:
            m.add(lp(tone(notes(ch)[0] / 2 * (1.5 if pos == 2.5 else 1), B * 0.35, 'sq', a=0.003, d=0.12, gain=0.28 * g), 500), s0 + pos * B)
        for q in (0.5, 1.5, 2.75, 3.5, 4.5, 5.5):
            m.add(lp(chord(notes(ch), 0.14, 0.07, 3500), 3500), s0 + q * B, 1, 0.25)
    outro(prog[0], B)

elif style == 'ambient':                  # ruhig, schwebend
    B = 0.45; prog = [['C4', 'E4', 'G4', 'B4'], ['A3', 'C4', 'E4', 'G4'], ['F3', 'A3', 'C4', 'E4'], ['G3', 'B3', 'D4', 'F4']]
    m.add(lp(chord(notes(prog[0]), HOOK + 0.5, 0.045, 1200), 1200), 0)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(lp(chord(notes(ch), SCENE + 0.6, 0.045, 1600), 1600), s0 - 0.2, 1, 0.1)
        m.add(lp(tone(notes(ch)[0] / 2, SCENE, 'sine', a=0.3, gain=0.3), 300), s0)
        m.add(lp(kick(soft=True), 300), s0, 0.8)
        m.add(ding(notes(ch)[2] * 4, 0.08), s0 + 0.05, 1, -0.3)
        for k in range(8):
            nn = notes(ch)[[0, 1, 2, 3, 2, 1, 2, 3][k]] * 2
            m.add(tone(nn, 0.9, 'sine', a=0.004, d=0.5, gain=0.1) + tone(nn * 2, 0.9, 'sine', a=0.004, d=0.25, gain=0.03), s0 + k * B, 1, 0.3 if k % 2 else -0.3)
            if sc >= 1 and k % 2 == 1: m.add(hat(g=0.08), s0 + k * B, 1, 0.2)
    e0 = HOOK + n_scenes * SCENE
    m.add(lp(chord(notes(prog[0]), END, 0.05, 1800), 1800), e0)
    m.add(epiano(notes(prog[0]), END, 0.08), e0)

elif style == 'tech':                     # 133 BPM, pumpender Bass
    B = 0.45; prog = MINOR2
    intro(B, rise=True)
    transitions(0.2)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE
        for k in range(8):
            tt = s0 + k * B; ch = prog[(sc + k // 4) % 4]
            m.add(kick(), tt, 1.0)
            m.add(hat(op=True, g=0.18), tt + B / 2, 1, 0.25)
            if k % 2: m.add(clap(), tt, 0.6)
            # Bass „pumpt“: leise auf dem Schlag, laut dazwischen
            m.add(lp(tone(notes(ch)[0] / 2, B * 0.45, 'saw', a=0.06, d=0.2, gain=0.42), 600), tt + B * 0.5)
            if k in (0, 3, 6): m.add(lp(chord(notes(ch), 0.18, 0.08, 5000), 5000), tt + (B * 0.75 if k == 3 else 0), 1, 0.2)
    outro(prog[0], B)

elif style == 'house':                    # 133 BPM, Four-on-the-floor, Offbeat-Bass
    B = 0.45; prog = MINOR
    intro(B)
    m.add(lp(chord(notes(prog[0]), HOOK, 0.04, 800), 800), 0)
    transitions(0.18)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        for k in range(8):
            tt = s0 + k * B
            m.add(kick(), tt, 1.0)
            m.add(hat(op=True, g=0.2), tt + B / 2, 1, 0.3)
            if k % 2: m.add(clap(), tt, 0.55)
            m.add(lp(tone(notes(ch)[0] / 2, B * 0.4, 'sq', a=0.004, d=0.15, gain=0.3), 450), tt + B / 2)
            if k % 2 == 0: m.add(lp(chord(notes(ch), B * 0.35, 0.06, 2200, 'sq'), 2200), tt + B * 0.75, 1, -0.2)
    outro(prog[0], B)

elif style == 'trap':                     # halbe Zeit, 808, Hi-Hat-Rollen
    B = 0.45; prog = MINOR2
    m.add(lp(chord(notes(prog[0]), HOOK, 0.035, 900), 900), 0); m.add(riser(2.0, 0.28), 0.5)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(whoosh(0.4, True, 0.18), s0 - 0.38)
        m.add(lp(tone(notes(ch)[0] / 4, SCENE * 0.9, 'sine', a=0.005, d=1.4, gain=0.7), 180), s0)       # 808
        m.add(lp(tone(notes(ch)[0] / 4, B * 2, 'sine', a=0.005, d=0.6, gain=0.5), 180), s0 + 5 * B)
        m.add(kick(True), s0, 0.9); m.add(kick(), s0 + 5 * B, 0.8)
        m.add(snare(0.9), s0 + 2 * B); m.add(snare(0.9), s0 + 6 * B)
        for q in range(16):
            if q in (11, 15):
                for r in range(3): m.add(hat(g=0.12), s0 + q * B / 2 + r * B / 6, 1, 0.3)
            else: m.add(hat(g=0.15), s0 + q * B / 2, 1, 0.3)
        for i, d in enumerate([0, 2, 1, 2]): m.add(ding(notes(ch)[d] * 2, 0.07), s0 + i * B * 2, 1, -0.25)
    outro(prog[0], B)

elif style == 'synthwave':                # 133 BPM, 80er
    B = 0.45; prog = [['A3', 'C4', 'E4'], ['F3', 'A3', 'C4'], ['C4', 'E4', 'G4'], ['G3', 'B3', 'D4']]
    intro(B); m.add(lp(brass(notes(prog[0]), HOOK, 0.03), 1200), 0)
    transitions(0.2)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(lp(brass(notes(ch), SCENE * 0.95, 0.035), 1400), s0, 1, 0.1)
        for k in range(8):
            tt = s0 + k * B
            if k % 2 == 0: m.add(kick(), tt, 1.0)
            if k % 4 == 2: m.add(snare(1.0), tt); m.add(crash(0.06), tt)
            m.add(hat(g=0.14), tt + B / 2, 1, 0.3)
            for h in (0, B / 2): m.add(lp(tone(notes(ch)[0] / 2, B / 2 * 0.85, 'saw', a=0.003, d=0.1, gain=0.3), 900), tt + h)
            for q in range(2): m.add(lp(tone(notes(ch)[(k * 2 + q) % 3] * 2, B / 2 * 0.8, 'sq', a=0.003, d=0.12, gain=0.05), 3500), tt + q * B / 2, 1, -0.3 if q else 0.3)
    outro(prog[0], B)

elif style == 'piano':                    # ernst, Klavier, 100 BPM
    B = 0.6; prog = MINOR2
    def piano(nn, dur, g=0.12):
        return sum(tone(x, dur, 'sine', a=0.003, d=dur * 0.45, gain=g) + tone(x * 2, dur, 'sine', a=0.003, d=dur * 0.2, gain=g * 0.35) + tone(x * 3, dur, 'sine', a=0.003, d=dur * 0.1, gain=g * 0.12) for x in nn)
    m.add(piano(notes(prog[0]), HOOK, 0.1), 0.1)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(piano([notes(ch)[0] / 2] + notes(ch), SCENE, 0.09), s0)
        m.add(lp(tone(notes(ch)[0] / 2, SCENE, 'sine', a=0.2, gain=0.25), 250), s0)
        for k in range(6):
            tt = s0 + k * B
            if k in (0, 3): m.add(lp(kick(soft=True), 400), tt, 0.8)
            if k in (2, 5) and sc >= 1: m.add(lp(snare(0.6), 4000), tt)
            if k: m.add(piano([notes(ch)[[2, 1, 2, 0, 1][k - 1]] * 2], B * 1.5, 0.07), tt, 1, 0.25)
    e0 = HOOK + n_scenes * SCENE
    m.add(piano([notes(prog[0])[0] / 2] + notes(prog[0]), END, 0.1), e0)

elif style == 'latin':                    # 133 BPM halbe Zeit, Dembow 3-3-2, Marimba
    B = 0.45; prog = [['A3', 'C4', 'E4'], ['F3', 'A3', 'C4'], ['C4', 'E4', 'G4'], ['G3', 'B3', 'D4']]
    def marimba(fr, dur=0.3, g=0.12):
        n = int(SR * dur); t = np.arange(n) / SR
        return (np.sin(2 * np.pi * fr * t) + 0.35 * np.sin(2 * np.pi * fr * 4 * t) * np.exp(-t * 30)) * np.exp(-t * 9) * g
    intro(B, rise=True)
    for k in range(6): m.add(marimba(notes(prog[0])[k % 3] * 2, 0.3, 0.1), 0.3 + k * B * 0.75, 1, 0.2 if k % 2 else -0.2)
    transitions(0.18)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        for bar in range(2):
            b0 = s0 + bar * 4 * B
            for pos in (0, 2): m.add(kick(), b0 + pos * B, 1.0)
            for pos in (0.75, 1.5, 2.75, 3.5): m.add(snare(0.7), b0 + pos * B)      # Dembow: 3-3-2
            for q in range(8): m.add(hat(g=0.12), b0 + q * B / 2, 1, 0.3)
            m.add(lp(tone(notes(ch)[0] / 2, B * 1.4, 'sine', a=0.005, d=0.5, gain=0.5), 220), b0)
            m.add(lp(tone(notes(ch)[0] / 2, B * 1.2, 'sine', a=0.005, d=0.5, gain=0.4), 220), b0 + 2 * B)
            for i, d in enumerate([0, 1, 2, 1, 2, 0, 1, 2]):
                if i in (3, 6): continue
                m.add(marimba(notes(ch)[d] * 2, 0.3, 0.1), b0 + i * B / 2, 1, 0.25 if i % 2 else -0.25)
    outro(prog[0], B)

elif style == 'disco':                    # 133 BPM, Vier-auf-den-Boden, Oktav-Bass, Streicher-Stöße
    B = 0.45; prog = [['A3', 'C4', 'E4'], ['D3', 'F3', 'A3'], ['G3', 'B3', 'D4'], ['C4', 'E4', 'G4']]
    intro(B, rise=True)
    transitions(0.18)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        for bar in range(2):
            b0 = s0 + bar * 4 * B
            for q in range(4):
                m.add(kick(), b0 + q * B, 0.95)
                m.add(hat(g=0.2), b0 + q * B + B / 2, 1, 0.3)     # offene Hi-Hat im Offbeat
                if q % 2: m.add(snare(0.75), b0 + q * B)
                # Oktav-Bass: tief auf dem Schlag, hoch dazwischen
                m.add(lp(tone(notes(ch)[0] / 2, B * 0.42, 'saw', a=0.004, d=0.12, gain=0.3), 420), b0 + q * B)
                m.add(lp(tone(notes(ch)[0], B * 0.38, 'saw', a=0.004, d=0.1, gain=0.22), 600), b0 + q * B + B / 2)
            for pos in (0, 1.5, 2.5): m.add(lp(chord([x * 2 for x in notes(ch)], 0.2, 0.06, 3200), 3200), b0 + pos * B, 1, 0.25 if pos else -0.25)
    outro(prog[0], B)

elif style == 'reggae':                   # 133 BPM halbe Zeit, One-Drop, Offbeat-Skank, runder Bass
    B = 0.45; prog = [['A3', 'C4', 'E4'], ['D3', 'F3', 'A3'], ['E3', 'G3', 'B3'], ['A3', 'C4', 'E4']]
    intro(B, rise=False)
    transitions(0.14)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        for bar in range(2):
            b0 = s0 + bar * 4 * B
            m.add(kick(), b0 + 2 * B, 0.95); m.add(snare(0.7), b0 + 2 * B)              # One-Drop: Schlag 3
            for q in range(8): m.add(hat(g=0.09 if q % 2 else 0.12), b0 + q * B / 2, 1, 0.3)
            for q in range(4): m.add(lp(chord(notes(ch), 0.14, 0.07, 2400, 'sq'), 2400), b0 + q * B + B / 2, 1, -0.25)   # Skank im Offbeat
            for pos, d, g in ((0, 0, 1.0), (1.5, 2, 0.7), (2.5, 0, 0.85), (3.25, 1, 0.6)):
                m.add(lp(tone(notes(ch)[d] / 2, B * 0.7, 'sine', a=0.01, d=0.35, gain=0.42 * g), 240), b0 + pos * B)
    outro(prog[0], B)

elif style == 'jazz':                     # Swing, laufender Bass, Ride-Becken, Septakkorde
    B = 0.45; prog = [['D3', 'F3', 'A3', 'C4'], ['G3', 'B3', 'D4', 'F4'], ['C3', 'E3', 'G3', 'B3'], ['A3', 'C4', 'E4', 'G4']]
    intro(B, rise=False)
    transitions(0.12)
    sw = B * 0.66                                   # Swing: zweite Achtel spät
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        for bar in range(2):
            b0 = s0 + bar * 4 * B
            for q in range(4):
                m.add(hat(g=0.10), b0 + q * B, 1, 0.35)                            # Ride auf jedem Schlag
                if q % 2: m.add(hat(g=0.08), b0 + q * B + sw, 1, 0.35)            # Swing-Achtel
                if q % 2: m.add(lp(snare(0.25), 3000), b0 + q * B)                # leiser Besen auf 2 und 4
                walk = [notes(ch)[0], notes(ch)[1], notes(ch)[2], notes(ch)[1] * 1.06][q] / 2
                m.add(lp(tone(walk, B * 0.9, 'sine', a=0.01, d=0.3, gain=0.4), 300), b0 + q * B)
            for pos in (0, 1.66, 2.66): m.add(epiano(notes(ch), B * 0.8, 0.06), b0 + pos * B, 1, -0.2)
    outro(prog[2][:3], B)

elif style == 'dnb':                      # Breakbeat (Kick 1 + 2¾, Snare 2 + 4), Sechzehntel-Hats, Reese-Bass
    B = 0.45; prog = [['E3', 'G3', 'B3'], ['C3', 'E3', 'G3'], ['A2', 'C3', 'E3'], ['D3', 'F3', 'A3']]
    intro(B); m.add(riser(2.0, 0.26), 0.5)
    transitions(0.18)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        m.add(crash(0.12), s0)
        m.add(lp(chord(notes(ch) + [notes(ch)[0] * 2], SCENE, 0.03, 1600), 1600), s0, 1, 0.2)          # Fläche
        for bar in range(2):
            b0 = s0 + bar * 4 * B
            for pos in (0, 1.75, 2.5): m.add(kick(), b0 + pos * B, 0.9)
            for pos in (1, 3): m.add(snare(0.85), b0 + pos * B)
            m.add(lp(snare(0.25), 2500), b0 + 3.75 * B)                                                # Ghost-Note
            for q in range(16): m.add(hat(g=0.07 + (0.05 if q % 4 == 2 else 0)), b0 + q * B / 4, 1, 0.3 if q % 2 else -0.1)
            for pos, d in ((0, B * 1.4), (1.75, B * 0.7), (2.5, B * 1.4)):                         # Reese: zwei leicht verstimmte Sägezähne
                fr = notes(ch)[0] / 2
                m.add(lp(tone(fr, d, 'saw', a=0.01, d=0.25, gain=0.2), 330), b0 + pos * B)
                m.add(lp(tone(fr * 1.012, d, 'saw', a=0.01, d=0.25, gain=0.2), 330), b0 + pos * B)
        for pos in (0.5, 4.5): m.add(pluck(notes(ch)[2] * 2, 0.3, 0.09), s0 + pos * B)
    outro(prog[0], B)

elif style == 'bossa':                    # Bossa Nova: Gitarren-Zupfakkorde (3+3+2-Gefühl), Shaker, Bass 1 und 3, Rimshot
    B = 0.45; prog = [['D3', 'F3', 'A3', 'C4'], ['G3', 'B3', 'D4', 'F4'], ['C3', 'E3', 'G3', 'B3'], ['A2', 'C3', 'E3', 'G3']]
    intro(B, rise=False)
    transitions(0.1)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        for bar in range(2):
            b0 = s0 + bar * 4 * B
            for q in range(8): m.add(hat(g=0.05 if q % 2 else 0.08), b0 + q * B / 2, 1, 0.3)                 # Shaker
            for pos in (0, 2): m.add(lp(tone(notes(ch)[0] / 2, B * 1.4, 'sine', a=0.01, d=0.4, gain=0.38), 260), b0 + pos * B)
            for pos in (1.5, 3.5): m.add(lp(tone(notes(ch)[2] / 2, B * 0.5, 'sine', a=0.01, d=0.2, gain=0.22), 260), b0 + pos * B)
            for pos in (0, 1.5, 3): m.add(lp(snare(0.18), 3500), b0 + pos * B, 1, 0.2)                          # Rimshot 3+3+2
            m.add(kick(), b0, 0.5)
            for pos in (0, 0.75, 1.5, 2.5, 3.25): m.add(lp(chord([x * 2 for x in notes(ch)], 0.22, 0.05, 2400, 'sq'), 2400), b0 + pos * B, 1, -0.25)
        m.add(pluck(notes(ch)[3] * 2, 0.5, 0.07), s0 + 4.5 * B)
    outro(prog[0][:3], B)

elif style == 'cinematic':                # 133 BPM, Streicher-Ostinato, wird nach und nach voller
    B = 0.45; prog = [['D3', 'F3', 'A3'], ['A2', 'C3', 'E3'], ['F3', 'A3', 'C4'], ['C3', 'E3', 'G3']]
    m.add(lp(chord(notes(prog[0]), HOOK, 0.04, 900), 900), 0); m.add(riser(2.2, 0.3), 0.3)
    for q in range(int(HOOK / (B / 2))): m.add(lp(tone(notes(prog[0])[q % 2 * 2] , B / 2 * 0.7, 'saw', a=0.004, d=0.08, gain=0.07), 1800), q * B / 2, 1, -0.2)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]; lvl = min(1.0, 0.55 + sc * 0.06)
        m.add(tom(55, 0.9), s0); m.add(crash(0.12 + 0.1 * lvl), s0); m.add(whoosh(0.4, True, 0.15), s0 - 0.38)
        m.add(lp(chord(notes(ch) + [notes(ch)[0] * 2], SCENE, 0.035 * lvl, 1400), 1400), s0, 1, 0.15)
        m.add(lp(tone(notes(ch)[0] / 2, SCENE, 'saw', a=0.2, gain=0.22), 260), s0)
        for q in range(16):
            nn = notes(ch)[[0, 0, 2, 0, 1, 0, 2, 1][q % 8]] * 2
            m.add(lp(tone(nn, B / 2 * 0.65, 'saw', a=0.004, d=0.07, gain=0.075 * lvl), 2600), s0 + q * B / 2, 1, 0.3 if q % 2 else -0.3)
        for k in range(8):
            tt = s0 + k * B
            if k % 4 == 0: m.add(kick(True), tt, 0.8 * lvl)
            if sc >= 2 and k % 4 == 2: m.add(snare(0.6 * lvl), tt)
            if sc >= 4: m.add(hat(g=0.1), tt + B / 2, 1, 0.3)
    outro(prog[0], B)

elif style == 'lullaby':                  # Spieluhr, 3/4-Takt, 100 BPM, 2 Takte pro Szene
    B = 0.6; prog = [['C4', 'E4', 'G4'], ['F3', 'A3', 'C4'], ['A3', 'C4', 'E4'], ['G3', 'B3', 'D4']]
    def mbox(freq, dur=1.4, g=0.1):        # Spieluhr-Zinke: Grundton + unharmonische Obertöne, schnell verklingend
        n = int(SR * dur); t = np.arange(n) / SR
        s = np.sin(2 * np.pi * freq * t) + 0.35 * np.sin(2 * np.pi * freq * 3.01 * t) * np.exp(-t * 9) + 0.15 * np.sin(2 * np.pi * freq * 5.4 * t) * np.exp(-t * 18)
        return s * np.minimum(1, t / 0.002) * np.exp(-t * 2.6) * g
    tune = [0, 1, 2, 1, 2, 3, 2, 1, 0, 1, 2, 0]   # Achtel-Melodie über die Akkordtöne (3 = Oktave)
    m.add(lp(chord(notes(prog[0]), HOOK + 0.4, 0.03, 900, 'tri'), 900), 0)
    for k, q in enumerate([2, 1, 0, 1, 2]): m.add(mbox(notes(prog[0])[q] * 2, 1.6, 0.08), 0.25 + k * B * 0.8, 1, 0.25)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = notes(prog[sc % 4]); top = ch + [ch[0] * 2]
        m.add(lp(chord(ch, SCENE + 0.3, 0.028, 1100, 'tri'), 1100), s0, 1, -0.1)               # weiche Fläche
        for bar in range(2):
            b0 = s0 + bar * 3 * B
            m.add(lp(tone(ch[0] / 2, B * 2.6, 'sine', a=0.02, d=1.0, gain=0.3), 400), b0)      # Bass auf 1
            for beat in (1, 2): m.add(mbox(ch[1 + beat % 2], 0.9, 0.035), b0 + beat * B, 1, -0.3)  # leise Begleitung auf 2 und 3
        for q, i in enumerate(tune):
            if sc % 2 and q in (10, 11): continue                                              # jede 2. Szene: kurze Atempause
            m.add(mbox(top[i] * 2, 1.4, 0.095 if q % 2 == 0 else 0.07), s0 + q * B / 2, 1, 0.25)
    e0 = HOOK + n_scenes * SCENE
    m.add(lp(chord(notes(prog[0]), END, 0.035, 900, 'tri'), 900), e0)
    for k, q in enumerate([2, 1, 0]): m.add(mbox(notes(prog[0])[q] * 2, 2.2, 0.09), e0 + k * B, 1, 0.2)
    m.add(lp(tone(f('C3') / 2, END, 'sine', a=0.02, d=1.4, gain=0.3), 300), e0)

elif style == 'afro':                     # Afrobeats, ~108 BPM (4 Schläge = 2,22 s), Log-Drum und Shaker
    B = SCENE / 6.5; prog = [['A3', 'C4', 'E4'], ['F3', 'A3', 'C4'], ['C4', 'E4', 'G4'], ['G3', 'B3', 'D4']]
    def logdrum(freq, g=0.4):
        n = int(SR * 0.35); t = np.arange(n) / SR
        fr = freq * (1 + 0.25 * np.exp(-t * 30))
        return np.tanh(np.sin(2 * np.pi * np.cumsum(fr) / SR) * 2) * np.exp(-t * 9) * g
    intro(B, rise=True)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = notes(prog[sc % 4])
        m.add(crash(0.12), s0); m.add(whoosh(0.35, True, 0.12), s0 - 0.33)
        m.add(lp(chord(ch, SCENE, 0.022, 1600, 'tri'), 1600), s0, 1, -0.15)
        t = 0.0
        while t < SCENE - 0.05:
            tt = s0 + t; k = round(t / B)
            if k % 4 in (0, 2): m.add(kick(), tt, 0.75)
            if k % 4 == 2: m.add(lp(snare(0.35), 5000), tt + B * 0.5, 1, 0.1)
            for q in range(4): m.add(hat(g=0.05 if q % 2 else 0.08), tt + q * B / 4, 1, 0.35)            # Shaker
            if k % 2 == 0:
                for pos in (0, 0.75, 1.5): m.add(lp(snare(0.12), 6000), tt + pos * B, 1, -0.3)            # Clave 3-3-2
            t += B
        for pos, nn in [(0, 0), (0.75, 0), (1.5, 2), (2.5, 1), (3.0, 0), (4.0, 0), (4.75, 2), (5.5, 1)]:   # Log-Drum-Linie
            m.add(lp(logdrum(ch[nn] / 2, 0.35), 900), s0 + pos * B)
        for q in range(12):                                                                             # Gitarren-Zupfer
            if q % 3 == 1: continue
            m.add(pluck(ch[[0, 2, 1, 2][q % 4]] * 2, 0.22, 0.07), s0 + q * B / 2, 1, 0.3)
    outro(prog[0], B)

elif style == 'chiptune':                 # 8-Bit, 133 BPM: Rechteck-Lead, Arpeggio, Rausch-Snare
    B = 0.45; prog = [['C4', 'E4', 'G4'], ['A3', 'C4', 'E4'], ['F3', 'A3', 'C4'], ['G3', 'B3', 'D4']]
    def sq(freq, dur, g=0.06, duty=0.25):
        n = int(SR * dur); t = np.arange(n) / SR
        s = np.where((t * freq) % 1 < duty, 1.0, -1.0)
        return s * np.minimum(1, np.maximum(0, (dur - t) / 0.02)) * g
    def nz(dur, g=0.12):
        n = int(SR * dur); return noise(n) * np.exp(-np.arange(n) / SR * 30) * g
    for q in range(int(HOOK / (B / 4))):                                                                 # Intro: steigendes Arpeggio
        m.add(sq(notes(prog[0])[q % 3] * (2 if q > 8 else 1), B / 4 * 0.9, 0.045), q * B / 4, 1, 0.2)
    lead = [0, 2, 1, 2, 3, 2, 1, 0]
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = notes(prog[sc % 4]); top = ch + [ch[0] * 2]
        m.add(sq(ch[1] * 2, 0.08, 0.06, 0.5), s0 - 0.12); m.add(sq(ch[2] * 2, 0.1, 0.06, 0.5), s0 - 0.05)  # Sprung-Sound
        for k in range(8):
            tt = s0 + k * B
            m.add(lp(tone(ch[0] / 2, B * 0.45, 'tri', a=0.002, gain=0.3), 900), tt)                      # Dreieck-Bass
            m.add(lp(tone(ch[0] / 2 * (1.5 if k % 2 else 1), B * 0.4, 'tri', a=0.002, gain=0.25), 900), tt + B / 2)
            if k % 2 == 0: m.add(kick(), tt, 0.55)
            else: m.add(lp(nz(0.18, 0.22), 7000), tt)
            m.add(lp(nz(0.04, 0.06), 9000), tt + B / 2, 1, 0.3)
            for q in range(4): m.add(sq(ch[q % 3] * 2, B / 4 * 0.85, 0.022, 0.125), tt + q * B / 4, 1, -0.35)  # Arpeggio
            m.add(sq(top[lead[k]] * 2, B * 0.8, 0.05, 0.25), tt, 1, 0.2)                                 # Melodie
    e0 = HOOK + n_scenes * SCENE
    for k, nn in enumerate(['C4', 'E4', 'G4', 'C5']): m.add(sq(f(nn) * 2, 0.12 if k < 3 else 1.2, 0.06, 0.25), e0 + k * 0.12)
    m.add(lp(tone(f('C3'), END, 'tri', a=0.002, d=1.2, gain=0.3), 900), e0)

elif style == 'rock':                     # 133 BPM, verzerrte Powerchords, Backbeat
    B = 0.45; prog = [['E3'], ['C3'], ['G3'], ['D3']]
    def power(root, dur, g=0.05):
        s = sum(tone(x, dur, 'saw', a=0.004, gain=g) + tone(x * 1.003, dur, 'saw', a=0.004, gain=g) for x in (root, root * 1.5, root * 2))
        return lp(np.tanh(s * 6) * 0.22, 2600)
    def gtr_root(name): return f(name) if name != 'E3' else f('E3')
    for k in range(int(HOOK / (B / 2))):                                                                    # Intro: gedämpfte Achtel
        m.add(lp(power(gtr_root('E3') / 2 * 2, B / 2 * 0.6, 0.03), 1500), k * B / 2, 0.7 if k < 8 else 1, -0.25)
    m.add(riser(1.6, 0.25), HOOK - 1.7)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; r = gtr_root(prog[sc % 4][0])
        m.add(crash(0.26), s0); m.add(kick(True), s0)
        for q in range(16):                                                                                 # Achtel-Powerchords
            tt = s0 + q * B / 2
            m.add(power(r, B / 2 * (0.95 if q % 4 == 3 else 0.7), 0.045), tt, 1, -0.3)
            m.add(power(r * 1.002, B / 2 * 0.7, 0.04), tt + 0.012, 1, 0.3)
            m.add(lp(tone(r / 2, B / 2 * 0.85, 'saw', a=0.004, gain=0.22), 500), tt)                       # Bass
        for k in range(8):
            tt = s0 + k * B
            if k % 2 == 0: m.add(kick(), tt, 0.9)
            else: m.add(snare(0.85), tt)
            if k == 5: m.add(kick(), tt + B / 2, 0.7)
            m.add(hat(op=True, g=0.09), tt + B / 2, 1, 0.3); m.add(hat(g=0.12), tt, 1, 0.3)
    e0 = HOOK + n_scenes * SCENE
    m.add(crash(0.32), e0); m.add(kick(True), e0); m.add(power(f('E3'), END, 0.05), e0)
    m.add(lp(tone(f('E3') / 2, END, 'saw', a=0.004, d=1.4, gain=0.3), 400), e0)

elif style == 'ska':                      # 133 BPM, Offbeat-Skank, Walking-Bass, Bläser
    B = 0.45; prog = [['C4', 'E4', 'G4'], ['F3', 'A3', 'C4'], ['G3', 'B3', 'D4'], ['C4', 'E4', 'G4']]
    def skank(ch, g=0.05):
        return hp(lp(chord([x * 2 for x in ch], 0.11, g, 4200, 'sq'), 4200), 300)
    intro(B)
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = notes(prog[sc % 4])
        m.add(crash(0.2), s0)
        m.add(brass(ch, 0.22, 0.05), s0, 1, 0.15); m.add(brass(ch, 0.3, 0.05), s0 + 0.5 * B, 1, 0.15)    # Bläser-Stoß
        walk = [ch[0], ch[1], ch[2], ch[1] * 1.0595]
        for k in range(8):
            tt = s0 + k * B
            m.add(skank(ch), tt + B / 2, 1, -0.3)                                                         # Offbeat
            m.add(lp(tone(walk[k % 4] / 2, B * 0.8, 'tri', a=0.005, gain=0.36), 700), tt)                # Walking-Bass
            if k % 2 == 0: m.add(kick(), tt, 0.7)
            else: m.add(snare(0.6), tt)
            m.add(hat(g=0.08), tt, 1, 0.3); m.add(hat(g=0.06), tt + B / 2, 1, 0.3)
        m.add(brass([x * 2 for x in ch[:2]], 0.35, 0.04), s0 + 6.5 * B, 1, 0.2)
    outro(prog[0], B)

elif style == 'kalimba':                  # 100 BPM, 6 Schläge pro Szene, ruhig für Anleitungen
    B = 0.6; prog = [['C4', 'E4', 'G4'], ['A3', 'C4', 'E4'], ['F3', 'A3', 'C4'], ['G3', 'B3', 'D4']]
    def kal(freq, g=0.1):
        n = int(SR * 1.2); t = np.arange(n) / SR
        s = np.sin(2 * np.pi * freq * t) * np.exp(-t * 4.5) + 0.35 * np.sin(2 * np.pi * freq * 5.4 * t) * np.exp(-t * 18)
        return s * np.minimum(1, t / 0.002) * g
    def rim(g=0.12): n = int(SR * 0.06); return hp(noise(n), 1800) * env(n, 0.0005, 0.012) * g
    m.add(lp(noise(int(SR * D)), 2500) * 0.006, 0)
    pat = [0, 2, 1, 2, 0, 1]                                   # Melodie-Muster je Szene (Tonindex)
    t = 0.3; k = 0
    while t < D - 0.4:
        ch = notes(prog[(k // 6) % 4])
        if k % 6 == 0: m.add(lp(kick(soft=True), 900), t, 0.75); m.add(lp(tone(ch[0] / 2, B * 5.5, 'sine', a=0.02, d=1.6, gain=0.4), 300), t)
        if k % 6 == 3: m.add(rim(), t, 1, 0.2); m.add(lp(kick(soft=True), 900), t + B / 2, 0.45)
        m.add(hat(g=0.05), t + B / 2, 1, 0.35)
        m.add(kal(ch[pat[k % 6]] * 2, 0.11), t, 1, -0.25)
        if k % 2: m.add(kal(ch[(k + 1) % 3] * 4, 0.045), t + B / 2, 1, 0.3)
        if k % 12 == 0: m.add(lp(chord(ch, B * 6, 0.025, 1400, 'tri'), 1400), t, 1, 0.1)
        t += B; k += 1
    outro(prog[0], B)

elif style == 'boombap':                  # 100 BPM (Raster), halbes Tempo-Gefühl, Swing, Vinyl
    B = 0.6; prog = [['D3', 'F3', 'A3', 'C4'], ['G3', 'B3', 'D4', 'F4'], ['C3', 'E3', 'G3', 'B3'], ['A3', 'C4', 'E4', 'G4']]
    m.add(hp(noise(int(SR * D)), 3000) * 0.01, 0)                                    # Knistern
    sw = B / 2 * 0.22
    t = 0.3; k = 0
    while t < D - 0.4:
        ch = notes(prog[(k // 6) % 4])
        if k % 6 in (0, 4): m.add(lp(kick(), 400), t, 1.0)
        if k % 6 == 2 or k % 6 == 5: m.add(lp(snare(0.9), 4000), t, 0.85)
        if k % 6 == 3: m.add(lp(kick(), 400), t + B / 2 + sw, 0.6)
        m.add(hat(g=0.1), t, 1, 0.3); m.add(hat(g=0.07), t + B / 2 + sw, 1, 0.3)
        if k % 6 == 0: m.add(lp(epiano(ch, B * 5.5, 0.07), 2200), t, 1, -0.1)
        if k % 3 == 0: m.add(lp(tone(ch[0] / 2, B * 2.4, 'sine', a=0.01, d=0.9, gain=0.42), 260), t)
        t += B; k += 1
    outro(prog[0][:3], B)

elif style == 'gospel':                   # 100 BPM, Orgel + Klatschen auf 2 und 4, Shuffle
    B = 0.6; prog = [['C4', 'E4', 'G4', 'A4'], ['F3', 'A3', 'C4', 'D4'], ['G3', 'B3', 'D4', 'F4'], ['C4', 'E4', 'G4', 'B4']]
    def organ(nn, dur, g=0.05):
        out = 0
        for x in nn:
            for h, a in ((1, 1), (2, 0.5), (3, 0.25), (4, 0.15)): out = out + tone(x * h, dur, 'sine', a=0.02, d=dur, gain=g * a)
        return out
    def clap(g=0.22): n = int(SR * 0.12); return hp(noise(n), 1200) * env(n, 0.001, 0.05) * g
    sw = B / 2 * 0.2
    t = 0.3; k = 0
    while t < D - 0.4:
        ch = notes(prog[(k // 6) % 4])
        if k % 6 == 0: m.add(lp(organ(ch, B * 5.8), 3000), t, 1, -0.1)
        if k % 3 == 0: m.add(lp(kick(), 500), t, 0.9)
        if k % 3 == 1: m.add(clap(), t, 1, 0.15); m.add(clap(0.12), t + 0.012, 1, -0.15)
        m.add(hat(g=0.07), t + B / 2 + sw, 1, 0.3)
        m.add(lp(tone(ch[[0, 0, 2, 0, 1, 2][k % 6]] / 2, B * 0.8, 'tri', a=0.005, d=0.4, gain=0.34), 600), t)
        t += B; k += 1
    outro(prog[0][:3], B)

elif style == 'steelpan':                 # 100 BPM, Steel-Drum-Melodie, Shaker, Dur
    B = 0.6; prog = [['C4', 'E4', 'G4'], ['F3', 'A3', 'C4'], ['G3', 'B3', 'D4'], ['C4', 'E4', 'G4']]
    def pan(freq, g=0.1):
        n = int(SR * 0.9); t = np.arange(n) / SR
        s = (np.sin(2 * np.pi * freq * t) + 0.5 * np.sin(2 * np.pi * freq * 2 * t) + 0.25 * np.sin(2 * np.pi * freq * 2.9 * t)) * np.exp(-t * 5)
        return s * np.minimum(1, t / 0.004) * g
    def shaker(g=0.05): n = int(SR * 0.07); return hp(noise(n), 5000) * env(n, 0.01, 0.04) * g
    mel = [0, 1, 2, 1, 2, 0]
    t = 0.3; k = 0
    while t < D - 0.4:
        ch = notes(prog[(k // 6) % 4])
        if k % 3 == 0: m.add(lp(kick(soft=True), 700), t, 0.8)
        if k % 6 == 3: m.add(lp(snare(0.5), 5000), t, 0.6)
        m.add(shaker(), t + B / 2, 1, 0.3); m.add(shaker(0.03), t, 1, -0.3)
        m.add(pan(ch[mel[k % 6]] * 2, 0.09), t, 1, -0.2)
        if k % 2: m.add(pan(ch[(k + 2) % 3] * 2, 0.05), t + B / 2, 1, 0.25)
        if k % 6 == 0: m.add(lp(tone(ch[0] / 2, B * 2.6, 'sine', a=0.01, d=1.0, gain=0.4), 280), t)
        if k % 6 == 3: m.add(lp(tone(ch[2] / 2, B * 2.6, 'sine', a=0.01, d=1.0, gain=0.35), 280), t)
        t += B; k += 1
    outro(prog[0], B)

elif style == 'tango':                    # 100 BPM, Moll, Staccato + Bandoneon, Habanera
    B = 0.6; prog = [['A3', 'C4', 'E4'], ['D3', 'F3', 'A3'], ['E3', 'G3', 'B3'], ['A3', 'C4', 'E4']]
    def bando(nn, dur, g=0.05):
        out = 0
        for x in nn:
            out = out + tone(x, dur, 'saw', a=0.03, d=dur, gain=g) + tone(x * 1.004, dur, 'saw', a=0.03, d=dur, gain=g * 0.7)
        return lp(out, 2200)
    t = 0.3; k = 0
    while t < D - 0.4:
        ch = notes(prog[(k // 6) % 4])
        m.add(lp(tone(ch[0] / 2, B * 0.35, 'tri', a=0.002, d=0.15, gain=0.5 if k % 3 == 0 else 0.32), 500), t)   # Staccato-Bass
        if k % 3 == 0: m.add(lp(kick(), 600), t, 0.8)
        if k % 6 in (1, 4): m.add(lp(snare(0.45), 3500), t + B * 0.5, 0.7)                                          # Habanera-Gefühl
        if k % 6 == 0: m.add(bando(ch, B * 2.8, 0.045), t, 1, -0.15)
        if k % 6 == 3: m.add(bando([x * 2 for x in ch[1:]], B * 1.4, 0.04), t, 1, 0.15)
        if k % 2: m.add(lp(tone(ch[2] * 2, B * 0.4, 'sine', a=0.005, d=0.25, gain=0.06), 3000), t + B / 2, 1, 0.25)
        t += B; k += 1
    outro(prog[0], B)

elif style == 'waltz':                    # 150 BPM im 3/4-Takt, Dur, Streicher + Glockenspiel
    B = 0.4; prog = [['C4', 'E4', 'G4'], ['F3', 'A3', 'C4'], ['G3', 'B3', 'D4'], ['C4', 'E4', 'G4']]
    def strings(nn, dur, g=0.035):
        out = 0
        for x in nn: out = out + tone(x, dur, 'saw', a=0.04, d=dur, gain=g) + tone(x * 1.003, dur, 'saw', a=0.04, d=dur, gain=g * 0.6)
        return lp(out, 1800)
    def bell(freq, g=0.07): return tone(freq, 0.9, 'sine', a=0.002, d=0.35, gain=g) + tone(freq * 2.76, 0.9, 'sine', a=0.002, d=0.12, gain=g * 0.3)
    mel = [2, 1, 0, 1, 2, 2]
    t = 0.3; k = 0
    while t < D - 0.4:
        ch = notes(prog[(k // 6) % 4])
        beat = k % 3
        if beat == 0:
            m.add(lp(tone(ch[0] / 2, B * 0.9, 'tri', a=0.004, d=0.4, gain=0.45), 450), t)
            m.add(lp(kick(soft=True), 600), t, 0.6)
        else:
            m.add(strings([x for x in ch[1:]], B * 0.8), t, 1, -0.15 if beat == 1 else 0.15)
        if k % 3 == 0: m.add(bell(ch[mel[(k // 3) % 6]] * 2), t, 1, 0.2)
        if k % 6 == 5: m.add(bell(ch[1] * 2, 0.045), t + B / 2, 1, -0.2)
        t += B; k += 1
    outro(prog[0], B)

elif style == 'celtic':                   # Jig im 6/8-Takt, G-Dur, Flöte + Bordun + Rahmentrommel
    B = 0.22; prog = [['G3', 'B3', 'D4'], ['C4', 'E4', 'G4'], ['A3', 'C4', 'E4'], ['G3', 'B3', 'D4']]
    scale = [x * 2 for x in notes(['G4', 'A4', 'B4', 'D5', 'E5'])] + [f('G4') * 4]
    def flute(freq, dur, g=0.09): return lp(tone(freq, dur, 'sine', a=0.02, d=dur * 0.9, gain=g) + tone(freq * 2, dur, 'sine', a=0.02, d=dur * 0.5, gain=g * 0.15), 5000)
    tune = [0, 1, 2, 3, 2, 1, 2, 3, 4, 3, 2, 1, 0, 2, 4, 5, 4, 3, 2, 1, 0, 1, 2, 0]
    t = 0.3; k = 0
    while t < D - 0.5:
        ch = notes(prog[(k // 12) % 4])
        if k % 12 == 0:                   # Bordun: Grundton + Quinte, lange liegend
            dur = min(12 * B, D - t)
            m.add(lp(tone(ch[0] / 2, dur, 'saw', a=0.15, d=dur, gain=0.05) + tone(ch[2] / 2, dur, 'saw', a=0.15, d=dur, gain=0.035), 700), t)
        if k % 3 == 0: m.add(lp(kick(soft=True), 500), t, 0.5 if k % 6 == 0 else 0.3)
        m.add(flute(scale[tune[k % len(tune)]], B * 0.95), t, 1, 0.1)
        if k % 6 == 3: m.add(lp(tone(ch[1], B * 2, 'tri', a=0.005, d=0.3, gain=0.08), 2500), t, 1, -0.2)
        t += B; k += 1
    outro(prog[0], B * 2)

else:                                     # garage: 2-Step mit Swing
    B = 0.45; prog = [['D3', 'F3', 'A3', 'C4'], ['G3', 'B3', 'D4', 'F4'], ['C4', 'E4', 'G4', 'B4'], ['A3', 'C4', 'E4', 'G4']]
    intro(B, rise=False); m.add(riser(1.8, 0.24), 0.7)
    transitions(0.16)
    sw = B / 2 * 0.16
    for sc in range(n_scenes):
        s0 = HOOK + sc * SCENE; ch = prog[sc % 4]
        for bar in range(2):
            b0 = s0 + bar * 4 * B
            for pos in (0, 1.75, 2.5): m.add(kick(), b0 + pos * B, 0.9)
            for pos in (1, 3): m.add(snare(0.8), b0 + pos * B)
            for q in range(8): m.add(hat(g=0.13 if q % 2 else 0.17), b0 + q * B / 2 + (sw if q % 2 else 0), 1, 0.3)
            for pos in (0.5, 1.75, 3.25): m.add(lp(chord(notes(ch), 0.16, 0.07, 2600, 'sq'), 2600), b0 + pos * B, 1, -0.2)
            for pos, g in ((0, 1), (1.5, 0.7), (2.5, 0.9)): m.add(lp(tone(notes(ch)[0] / 2, B * 0.6, 'sine', a=0.004, d=0.3, gain=0.45 * g), 250), b0 + pos * B)
    outro(prog[2][:3], B)

m.save(out, fade_from=D - 1.3)
print(style, round(D, 2))
