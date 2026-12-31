"""Turns the pistol model into the C++ table the hook draws it from.

  python tools/make-pistol.py <Pistol_1.obj> <mm2hook source>/src/modules/ped/pistolmesh.h

The model is "Pistol_1" of Quaternius' Low Poly Guns Pack (CC0, public domain),
https://opengameart.org/content/low-poly-guns-pack. Only the table goes into
the hook's patch, not the pack.
"""
import os
import sys


def main(src, out):
    verts, tris, mats, colours, mat = [], [], [], {}, None
    with open(os.path.splitext(src)[0] + ".mtl") as f:
        for line in f:
            p = line.split()
            if p[:1] == ["newmtl"]:
                mat = p[1]
            elif p[:1] == ["Kd"]:
                # the file's colours are linear
                colours[mat] = [round(255 * min(1.0, float(c)) ** (1 / 2.2)) for c in p[1:4]]
    with open(src) as f:
        for line in f:
            p = line.split()
            if not p:
                continue
            if p[0] == "v":
                verts.append([round(float(c) * 1000) for c in p[1:4]])
            elif p[0] == "usemtl":
                if p[1] not in mats:
                    mats.append(p[1])
                mat = mats.index(p[1])
            elif p[0] == "f":
                i = [int(q.split("/")[0]) - 1 for q in p[1:]]
                tris += [(i[0], i[k], i[k + 1], mat) for k in range(1, len(i) - 1)]
    tris = [t for t in tris if len(set(t[:3])) == 3]

    def rows(items, per):
        return ["    " + " ".join(items[k:k + per]) for k in range(0, len(items), per)]

    text = ["#pragma once",
            "// Made by the mod's tools/make-pistol.py: don't edit.",
            '// "Pistol_1" of the Low Poly Guns Pack by Quaternius, CC0 (public domain),',
            "// https://opengameart.org/content/low-poly-guns-pack",
            "// x: along the barrel, y: up, in thousandths of the model's unit",
            "",
            "static const short PISTOL_VERTS[][3] = {",
            *rows(["{%d,%d,%d}," % tuple(v) for v in verts], 8), "};",
            "// three corners and a colour",
            "static const short PISTOL_TRIS[][4] = {",
            *rows(["{%d,%d,%d,%d}," % t for t in tris], 8), "};",
            "static const unsigned char PISTOL_COLOURS[][3] = {",
            *["    {%d,%d,%d}, // %s" % (*colours[m], m) for m in mats], "};", ""]
    with open(out, "w", newline="\r\n") as f:
        f.write("\n".join(text))
    print("%d corners, %d triangles, %d colours" % (len(verts), len(tris), len(mats)))


main(*sys.argv[1:3])
