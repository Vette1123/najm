"""Builds src/font/res/NajmArabic-Regular.ttf, the Arabic and Hebrew font Najm embeds.

It is a subset of Cascadia Code (SIL OFL 1.1). The OFL reserves the name "Cascadia Code", so the
subset carries its own. ASCII stays in because the font collection reads the cell width from it.

Lam-alef is two letters in two terminal cells, but Cascadia draws it one cell wide, which leaves a
hole in the word. Here it is two cells wide: the Light weight's outline stretched to twice its width,
so its stems come out as thick as the Regular letters around it.

    pip install fonttools uharfbuzz
    python scripts/najm-arabic-font.py <ttf/static of the Cascadia Code v2407.24 release>
"""
import hashlib
import sys
from pathlib import Path

import uharfbuzz as hb
from fontTools import subset
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

SOURCE_VERSION = "Version 2407.024"
RANGES = [(0x20, 0x7E), (0x590, 0x5FF), (0x600, 0x6FF), (0x750, 0x77F), (0x8A0, 0x8FF),
          (0x25CC, 0x25CC), (0xFB1D, 0xFDFF), (0xFE70, 0xFEFF)]
FEATURES = ["ccmp", "locl", "init", "medi", "fina", "isol", "rlig", "mark", "mkmk", "curs"]
# Every letter that joins must come from one font, or a word breaks where the font changes.
MUST_HAVE = ([c for c in range(0x620, 0x64B)] + [0x64B, 0x651, 0x652, 0x660, 0x669, 0x6F0, 0x6F9]
             + [0x67E, 0x686, 0x698, 0x6A9, 0x6AF, 0x6CC, 0x679, 0x688, 0x691, 0x6BA, 0x6BE, 0x6C1, 0x6D2]
             + [0x695, 0x6B5, 0x6C6, 0x6CE, 0x6D5, 0x67C, 0x685, 0x69A, 0x6D0, 0x6AD, 0x6C7, 0x6CB]
             + [c for c in range(0x5D0, 0x5EB)])

LAMS = [0x644, 0x6B5, 0x6B6, 0x6B7, 0x6B8]
ALEFS = [0x627, 0x622, 0x623, 0x625, 0x671]


def shape(path, text):
    """(glyph id, advance) of each glyph, left to right."""
    buf = hb.Buffer()
    buf.add_str(text)
    buf.guess_segment_properties()
    hb.shape(hb.Font(hb.Face(hb.Blob.from_file_path(str(path)))), buf)
    return [(i.codepoint, p.x_advance) for i, p in zip(buf.glyph_infos, buf.glyph_positions)]


def base_anchors(font, names):
    """Every mark anchor on the glyphs `names`."""
    for lookup in font["GPOS"].table.LookupList.Lookup:
        for table in lookup.SubTable:
            table = getattr(table, "ExtSubTable", table)
            if table.LookupType != 4:
                continue
            for glyph, record in zip(table.BaseCoverage.glyphs, table.BaseArray.BaseRecord):
                if glyph in names:
                    yield from (a for a in record.BaseAnchor if a)


def widen_lam_alef(font, path, light_path):
    light = TTFont(light_path)
    glyphs, widened = light.getGlyphSet(), {}
    for lam in LAMS:
        for alef in ALEFS:
            for before in ("", "\u0628"):  # alone, and joined to a letter before it
                text = before + chr(lam) + chr(alef)
                ours, theirs = shape(path, text)[:2], shape(light_path, text)[:2]
                if ours[0][1] != 0 or theirs[0][1] != 0:
                    continue  # this pair is drawn as two letters, one a cell
                for (mine, advance), (other, _) in zip(ours, theirs):
                    widened[font.getGlyphName(mine)] = (light.getGlyphName(other), advance)
    if len(widened) < 6:
        sys.exit(f"only {len(widened)} lam-alef glyphs found")
    plain = {font.getGlyphName(g) for lam in LAMS for text in (chr(lam), chr(lam) * 3)
             for g, _ in shape(path, text)}
    if plain & widened.keys():
        sys.exit(f"lam-alef shares glyphs with a plain lam: {plain & widened.keys()}")
    for mine, (other, advance) in widened.items():
        record = DecomposingRecordingPen(glyphs)
        glyphs[other].draw(record)
        pen = TTGlyphPen(None)
        record.replay(TransformPen(pen, (2, 0, 0, 1, 0, 0)))
        glyph = pen.glyph()
        glyph.recalcBounds(font["glyf"])
        font["glyf"][mine] = glyph
        font["hmtx"][mine] = (advance * 2, glyph.xMin)
    for anchor in {id(a): a for a in base_anchors(font, widened.keys())}.values():
        anchor.XCoordinate *= 2
    return len(widened)


source = Path(sys.argv[1]) / "CascadiaCode-Regular.ttf"
out = Path(__file__).resolve().parent.parent / "src/font/res/NajmArabic-Regular.ttf"
font = TTFont(source, recalcTimestamp=False)
version = font["name"].getDebugName(5)
if not version.startswith(SOURCE_VERSION):
    sys.exit(f"expected Cascadia Code {SOURCE_VERSION}, got {version}")

options = subset.Options()
options.layout_features = FEATURES
options.hinting = False
options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
options.recalc_timestamp = False
subsetter = subset.Subsetter(options)
subsetter.populate(unicodes=[c for a, b in RANGES for c in range(a, b + 1)])
subsetter.subset(font)

names = {0: "Copyright (c) 2019 - Present, Microsoft Corporation, with Reserved Font Name Cascadia Code.",
         1: "Najm Arabic", 3: "NajmArabic-Regular;2407.024", 4: "Najm Arabic Regular", 6: "NajmArabic-Regular",
         13: "This Font Software is licensed under the SIL Open Font License, Version 1.1.",
         14: "https://openfontlicense.org"}
for record in font["name"].names:
    if record.nameID in names:
        record.string = names[record.nameID]

cmap = font.getBestCmap()
missing = [hex(c) for c in MUST_HAVE if c not in cmap]
if missing:
    sys.exit(f"{len(missing)} required letters are missing: {missing}")
font.save(out)
font = TTFont(out, recalcTimestamp=False)
wide = widen_lam_alef(font, out, source.with_name("CascadiaCode-Light.ttf"))
font.save(out)
if [a for _, a in shape(out, "\u0633\u0644\u0627\u0645")] != [1200, 0, 2400, 1200]:
    sys.exit("lam-alef does not fill two cells")
print(f"{wide} lam-alef glyphs widened")
print(f"{out.name}: {out.stat().st_size} bytes, {len(cmap)} characters, "
      f"sha256 {hashlib.sha256(out.read_bytes()).hexdigest()}")
