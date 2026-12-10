"""Build data/home_stars.csv — the real stars that fill Sol's home cell — from the HYG database.

    python3 -I tools/build_home_stars.py path/to/hyg_v44.csv.gz

The HYG database (Hipparcos, Yale Bright Star and Gliese catalogues, merged) is by David Nash,
https://codeberg.org/astronexus/hyg, licensed CC BY-SA 4.0.  The file this writes is an
adaptation of it and carries the same licence (see data/HYG_LICENSE.md).

What it writes, one row per star, within REACH_LY of the Sun:

    name, x, y, z, spectral, mass, age, need, always

  x, y, z   light-years, equatorial (x to the vernal equinox, z to the north celestial pole) —
            the frame StarMapPanel.STARS has always used.
  spectral  one letter, O B A F G K M or D (white dwarf).
  mass      ZAMS mass in solar masses, and
  age       age in Gyr, chosen together so that StellarEvolution.state() puts the star in the
            phase the catalogue says it is in: a giant is past its main-sequence lifetime, a
            white dwarf past its planetary nebula.  HYG measures neither; both are estimates from
            the spectral type, colour and luminosity, as the curated STARS entries were.
  need      the density of stars (per cubic light-year) the map has to draw for this one to be
            among them.  Each 10 ly shell around the Sun is ranked by luminosity, brightest first;
            the k-th brightest needs k / (shell volume).  The game draws its home cell at a fixed
            density, so it keeps exactly the brightest stars each shell can hold.  HYG is
            brightness-limited, dense near the Sun and thin far out, so near shells are thinned
            hard and the far ones barely at all.
  always    1 for a star kept whatever the density: one with a proper name, or within
            ALWAYS_LY, where the catalogue is close to complete and every neighbour is known.

The curated StarMapPanel.STARS entries stay as they are — names the rest of the game uses,
masses and ages picked by hand — so a HYG star that is one of them is left out.  Rows that no
home cell could ever draw (need above MAX_NEED, and not always) are left out to keep the file
small.
"""
import csv
import gzip
import math
import re
import sys
from pathlib import Path

PC_LY = 3.26156
REACH_LY = 520.0          # past the largest home cell seen across seeds (~425 ly)
ALWAYS_LY = 20.0          # StarMapPanel.CATALOGUE_COMPLETE_LY
SHELL_LY = 10.0
MAX_NEED = 2.0e-4         # above the densest home cell's draw density (~1.4e-4 per ly³)

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "data" / "home_stars.csv"

GREEK = {
    "Alp": "Alpha", "Bet": "Beta", "Gam": "Gamma", "Del": "Delta", "Eps": "Epsilon",
    "Zet": "Zeta", "Eta": "Eta", "The": "Theta", "Iot": "Iota", "Kap": "Kappa",
    "Lam": "Lambda", "Mu": "Mu", "Nu": "Nu", "Xi": "Xi", "Omi": "Omicron", "Pi": "Pi",
    "Rho": "Rho", "Sig": "Sigma", "Tau": "Tau", "Ups": "Upsilon", "Phi": "Phi",
    "Chi": "Chi", "Psi": "Psi", "Ome": "Omega",
}
SUPERSCRIPT = {"1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"}

# Constellation abbreviation → genitive, for "Tau Ceti" rather than "Tau Cet".
GENITIVE = {
    "And": "Andromedae", "Ant": "Antliae", "Aps": "Apodis", "Aqr": "Aquarii", "Aql": "Aquilae",
    "Ara": "Arae", "Ari": "Arietis", "Aur": "Aurigae", "Boo": "Boötis", "Cae": "Caeli",
    "Cam": "Camelopardalis", "Cnc": "Cancri", "CVn": "Canum Venaticorum", "CMa": "Canis Majoris",
    "CMi": "Canis Minoris", "Cap": "Capricorni", "Car": "Carinae", "Cas": "Cassiopeiae",
    "Cen": "Centauri", "Cep": "Cephei", "Cet": "Ceti", "Cha": "Chamaeleontis", "Cir": "Circini",
    "Col": "Columbae", "Com": "Comae Berenices", "CrA": "Coronae Australis",
    "CrB": "Coronae Borealis", "Crv": "Corvi", "Crt": "Crateris", "Cru": "Crucis",
    "Cyg": "Cygni", "Del": "Delphini", "Dor": "Doradus", "Dra": "Draconis", "Equ": "Equulei",
    "Eri": "Eridani", "For": "Fornacis", "Gem": "Geminorum", "Gru": "Gruis", "Her": "Herculis",
    "Hor": "Horologii", "Hya": "Hydrae", "Hyi": "Hydri", "Ind": "Indi", "Lac": "Lacertae",
    "Leo": "Leonis", "LMi": "Leonis Minoris", "Lep": "Leporis", "Lib": "Librae", "Lup": "Lupi",
    "Lyn": "Lyncis", "Lyr": "Lyrae", "Men": "Mensae", "Mic": "Microscopii",
    "Mon": "Monocerotis", "Mus": "Muscae", "Nor": "Normae", "Oct": "Octantis",
    "Oph": "Ophiuchi", "Ori": "Orionis", "Pav": "Pavonis", "Peg": "Pegasi", "Per": "Persei",
    "Phe": "Phoenicis", "Pic": "Pictoris", "Psc": "Piscium", "PsA": "Piscis Austrini",
    "Pup": "Puppis", "Pyx": "Pyxidis", "Ret": "Reticuli", "Sge": "Sagittae",
    "Sgr": "Sagittarii", "Sco": "Scorpii", "Scl": "Sculptoris", "Sct": "Scuti",
    "Ser": "Serpentis", "Sex": "Sextantis", "Tau": "Tauri", "Tel": "Telescopii",
    "Tri": "Trianguli", "TrA": "Trianguli Australis", "Tuc": "Tucanae", "UMa": "Ursae Majoris",
    "UMi": "Ursae Minoris", "Vel": "Velorum", "Vir": "Virginis", "Vol": "Volantis",
    "Vul": "Vulpeculae",
}

# Main-sequence ZAMS mass by spectral subtype (Pecaut & Mamajek's table, rounded).
MS_MASS = {
    "O": [(3, 60.0), (5, 40.0), (7, 25.0), (9, 18.0)],
    "B": [(0, 15.0), (1, 11.0), (2, 9.0), (3, 6.5), (5, 4.7), (6, 4.2), (7, 3.8), (8, 3.4), (9, 2.8)],
    "A": [(0, 2.3), (2, 2.1), (5, 1.85), (7, 1.75), (9, 1.65)],
    "F": [(0, 1.6), (2, 1.5), (5, 1.35), (8, 1.18)],
    "G": [(0, 1.08), (2, 1.0), (5, 0.95), (8, 0.9)],
    "K": [(0, 0.87), (2, 0.8), (5, 0.7), (7, 0.63)],
    "M": [(0, 0.57), (1, 0.5), (2, 0.44), (3, 0.37), (4, 0.23), (5, 0.16), (6, 0.1), (7, 0.09), (9, 0.08)],
}
# B−V colour → the same, for a star whose subtype is not given.
BV_MASS = [(-0.30, 15.0), (-0.20, 7.0), (-0.13, 4.5), (-0.07, 3.4), (0.0, 2.3), (0.15, 1.9),
           (0.30, 1.6), (0.44, 1.35), (0.58, 1.08), (0.65, 1.0), (0.81, 0.87), (1.15, 0.7),
           (1.40, 0.57), (1.50, 0.5), (1.60, 0.37), (1.80, 0.16), (2.0, 0.09)]
# B−V → main-sequence absolute V magnitude, to tell a giant from a dwarf when the type says
# nothing about it.
BV_MV = [(-0.30, -3.4), (-0.20, -1.4), (-0.13, -0.9), (-0.07, -0.2), (0.0, 1.1), (0.15, 1.9),
         (0.30, 2.6), (0.44, 3.4), (0.58, 4.2), (0.65, 4.8), (0.81, 5.9), (1.15, 7.3),
         (1.40, 8.8), (1.50, 9.3), (1.60, 10.3), (1.80, 12.3), (2.0, 15.0)]
# B−V → spectral letter, for a star with no type at all.
BV_LETTER = [(-0.02, "B"), (0.30, "A"), (0.58, "F"), (0.81, "G"), (1.40, "K"), (99.0, "M")]
# A giant's mass by letter: they are not on the main-sequence relation.
GIANT_MASS = {"O": 20.0, "B": 6.0, "A": 3.0, "F": 2.5, "G": 2.5, "K": 1.5, "M": 1.4}


def interp(table, x):
    if x <= table[0][0]:
        return table[0][1]
    for (x0, y0), (x1, y1) in zip(table, table[1:]):
        if x <= x1:
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return table[-1][1]


def unit(seed: int, salt: int) -> float:
    """A fixed number in [0, 1) for a star: the same on every build."""
    h = (seed * 2654435761 + salt * 40503 + 0x9E3779B1) & 0xFFFFFFFF
    h ^= h >> 15
    h = (h * 0x2C1B3C6D) & 0xFFFFFFFF
    h ^= h >> 12
    h = (h * 0x297A2D39) & 0xFFFFFFFF
    h ^= h >> 15
    return h / 4294967296.0


# StellarEvolution, so a star's age puts it where its type says it is.
def ms_lifetime_gyr(mass: float) -> float:
    return 10.0 * max(mass, 0.05) ** -2.5


def classify(spect: str, ci, absmag: float):
    """(letter, kind) — kind is 'dwarf', 'subgiant', 'giant', 'supergiant' or 'wd'."""
    s = spect.strip()
    # "comp" and a trailing colon mark a type that is a companion's or uncertain (Dubhe's "F7V
    # comp" is its F dwarf, not the K giant that outshines it): the colour and the luminosity
    # are the star's own, so they decide.
    if "comp" in s or ":" in s:
        s = ""
    letter = ""
    subtype = None
    prefix = ""
    m = re.search(r"[OBAFGKMDCNRSW]", s)
    if m:
        letter = m.group(0)
        prefix = s[:m.start()]
        d = re.match(r"\d+(\.\d+)?", s[m.end():])
        if d:
            subtype = float(d.group(0))
    if letter == "D":
        return "D", "wd", None
    if letter in ("C", "N", "R", "S"):
        return "M", "giant", None          # carbon and S-type stars are asymptotic giants
    if letter == "W":
        return "O", "supergiant", None     # Wolf-Rayet
    if letter == "" and ci is not None:
        letter = next(l for edge, l in BV_LETTER if ci <= edge)
    if letter == "":
        return "", "", None
    kind = ""
    rest = s[m.end():] if m else ""
    lc = re.search(r"(Iab|Ia|Ib|III|II|IV|VI|V|I)", rest)
    if lc:
        kind = {"Iab": "supergiant", "Ia": "supergiant", "Ib": "supergiant", "I": "supergiant",
                "II": "giant", "III": "giant", "IV": "subgiant", "V": "dwarf", "VI": "dwarf"}[lc.group(1)]
    elif "g" in prefix:
        kind = "giant"
    elif "c" in prefix:
        kind = "supergiant"
    elif ci is not None and absmag < interp(BV_MV, ci) - 2.5 and ci > 0.4:
        kind = "giant"                     # far brighter than a dwarf of its colour
    else:
        kind = "dwarf"
    # A "dwarf" a hundred times brighter than any dwarf of its colour is not one.
    if kind == "dwarf" and ci is not None and ci > 0.4 and absmag < interp(BV_MV, ci) - 5.0:
        kind = "giant"
    return letter, kind, subtype


def zams_and_age(letter, kind, subtype, ci, lum, seed):
    j = 0.85 + 0.3 * unit(seed, 1)        # ±15 %, so a shell of one type is not one mass
    u = unit(seed, 2)
    if kind == "wd":
        mass = 1.8 + 1.2 * unit(seed, 3)
        t = ms_lifetime_gyr(mass)
        return mass, t * 1.27 + 0.5 + 4.5 * u
    if kind in ("giant", "supergiant") and letter in GIANT_MASS:
        if kind == "supergiant":
            mass = max((max(lum, 1.0) / 1.4) ** (1.0 / 3.5), 3.0) * j
        else:
            mass = GIANT_MASS[letter] * j
        t = ms_lifetime_gyr(mass)
        if mass >= 8.0:
            return mass, t * (1.01 + 0.08 * u)      # StellarEvolution's supergiant phase
        return mass, t * (1.06 + 0.08 * u)          # its red-giant branch
    if subtype is not None and letter in MS_MASS:
        mass = interp(MS_MASS[letter], subtype)
    elif ci is not None:
        mass = interp(BV_MASS, ci)
    else:
        mass = interp(MS_MASS[letter], 5.0)
    mass *= j
    t = ms_lifetime_gyr(mass)
    if kind == "subgiant":
        return mass, t * (1.0 + 0.05 * u)
    return mass, min(t, 12.0) * (0.05 + 0.85 * u)


def hyg_name(r) -> str:
    if r["proper"]:
        return r["proper"]
    con = GENITIVE.get(r["con"], r["con"])
    if r["bayer"] and r["con"]:
        parts = r["bayer"].split("-")
        letter = GREEK.get(parts[0], parts[0])
        sup = SUPERSCRIPT.get(parts[1], parts[1]) if len(parts) > 1 else ""
        return f"{letter}{sup} {con}"
    if r["flam"] and r["con"]:
        return f"{r['flam']} {con}"
    if r["gl"]:
        g = r["gl"].strip()
        if g.startswith("Gl "):
            return "Gliese " + g[3:]
        return g
    if r["hd"]:
        return f"HD {r['hd']}"
    if r["hip"]:
        return f"HIP {r['hip']}"
    return f"HYG {r['id']}"


def component(r) -> str:
    """The component letter to tell two stars of one name apart: Gliese's own if it has one."""
    g = r["gl"].strip()
    if g and g[-1] in "ABCDE":
        return g[-1]
    return "ABCDEFGH"[min(max(int(r["comp"] or 1) - 1, 0), 7)]


def curated_stars():
    src = (ROOT / "StarMapPanel.gd").read_text()
    block = src[src.index("const STARS: Array = ["):]
    block = block[:block.index("\n]\n")]
    out = []
    for m in re.finditer(r'"name": "([^"]+)", "pos": Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\), '
                         r'"dist": ([\d.]+), "spectral": "(\w)"', block):
        out.append({"name": m.group(1), "pos": tuple(float(m.group(i)) for i in (2, 3, 4)),
                    "dist": float(m.group(5)), "spectral": m.group(6)})
    return out


def main():
    rows = []
    with gzip.open(sys.argv[1], "rt", newline="") as f:
        for r in csv.DictReader(f):
            if r["proper"] == "Sol":
                continue
            d = float(r["dist"])
            if d <= 0.0 or d >= 100000.0:
                continue                       # no parallax: no distance
            ly = d * PC_LY
            if ly > REACH_LY:
                continue
            ci = float(r["ci"]) if r["ci"] else None
            absmag = float(r["absmag"])
            letter, kind, subtype = classify(r["spect"], ci, absmag)
            if letter == "":
                continue                       # neither a type nor a colour
            pos = tuple(float(r[k]) * PC_LY for k in ("x", "y", "z"))
            lum = float(r["lum"]) if r["lum"] else 10.0 ** ((4.85 - absmag) / 2.5)
            rows.append({"r": r, "pos": pos, "dist": ly, "letter": letter, "kind": kind,
                         "subtype": subtype, "ci": ci, "lum": lum, "id": int(r["id"])})

    # The curated stars keep their entries; the HYG star each one is goes.
    taken = set()
    for c in curated_stars():
        if c["dist"] > REACH_LY:
            continue
        best, best_d = None, max(0.6, 0.03 * c["dist"])
        # By name first: a few curated positions are a light-year or so out, close enough to a
        # companion's to take it instead of the star itself.
        for i, s in enumerate(rows):
            if i not in taken and hyg_name(s["r"]) == c["name"] and abs(s["dist"] - c["dist"]) < 0.1 * c["dist"] + 1.0:
                best, best_d = i, -1.0
                break
        for i, s in enumerate(rows):
            if best_d < 0.0:
                break
            if i in taken or abs(s["dist"] - c["dist"]) > best_d + 1.0:
                continue
            dd = math.dist(s["pos"], c["pos"])
            same = s["letter"] == c["spectral"]
            score = dd * (1.0 if same else 3.0)
            if score < best_d:
                best, best_d = i, score
        if best is None:
            print(f"curated {c['name']}: no HYG match", file=sys.stderr)
            continue
        taken.add(best)
        print(f"curated {c['name']:28s} = {hyg_name(rows[best]['r']):28s} "
              f"({rows[best]['letter']}, {math.dist(rows[best]['pos'], c['pos']):.2f} ly apart)", file=sys.stderr)
    curated_names = {c["name"] for c in curated_stars()}
    rows = [s for i, s in enumerate(rows) if i not in taken]

    # Brightest first in each shell: the k-th needs k stars per shell volume.
    shells = {}
    for s in rows:
        shells.setdefault(int(s["dist"] // SHELL_LY), []).append(s)
    for k, members in shells.items():
        r0, r1 = k * SHELL_LY, (k + 1) * SHELL_LY
        vol = 4.0 / 3.0 * math.pi * (r1 ** 3 - r0 ** 3)
        members.sort(key=lambda s: -s["lum"])
        for rank, s in enumerate(members):
            s["need"] = (rank + 1) / vol

    # Names: unique, and never one the curated list or the game already uses.
    for s in rows:
        s["name"] = hyg_name(s["r"])
    counts = {}
    for s in rows:
        counts[s["name"]] = counts.get(s["name"], 0) + 1
    used = set(curated_names)
    kept = []
    for s in sorted(rows, key=lambda s: s["dist"]):
        always = bool(s["r"]["proper"]) or s["dist"] <= ALWAYS_LY
        if not always and s["need"] > MAX_NEED:
            continue
        name = s["name"]
        if counts[name] > 1 or name in used:
            name = f"{name} {component(s['r'])}"
        if name in used:
            name = f"{s['name']} (HIP {s['r']['hip']})" if s["r"]["hip"] else f"{s['name']} (HYG {s['id']})"
        used.add(name)
        mass, age = zams_and_age(s["letter"], s["kind"], s["subtype"], s["ci"], s["lum"], s["id"])
        kept.append((name, s, mass, age, always))

    OUT.parent.mkdir(exist_ok=True)
    with OUT.open("w", newline="") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["name", "x", "y", "z", "spectral", "mass", "age", "need", "always"])
        for name, s, mass, age, always in kept:
            x, y, z = s["pos"]
            w.writerow([name, f"{x:.2f}", f"{y:.2f}", f"{z:.2f}", s["letter"], f"{mass:.3g}",
                        f"{age:.4g}", f"{s['need']:.4g}", 1 if always else 0])
    kinds = {}
    for _, s, _, _, _ in kept:
        kinds[s["letter"] + s["kind"][:2]] = kinds.get(s["letter"] + s["kind"][:2], 0) + 1
    print(f"wrote {len(kept)} stars to {OUT} ({OUT.stat().st_size} bytes)", file=sys.stderr)
    print("types:", sorted(kinds.items(), key=lambda kv: -kv[1])[:20], file=sys.stderr)


if __name__ == "__main__":
    main()
