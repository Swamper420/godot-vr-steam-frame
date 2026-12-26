"""Writes .import files (VRAM-compressed BC7/ASTC, mipmaps, no alpha bleeding) for our data textures."""
import sys, os, glob
d = sys.argv[1]
for f in sorted(glob.glob(d + "/*.png")):
    n = os.path.basename(f); arr = n.startswith("props_"); imp = f + ".import"
    uid = ""
    if os.path.exists(imp):
        for l in open(imp):
            if l.startswith("uid=") and not arr: uid = l
    head = ('importer="2d_array_texture"\ntype="CompressedTexture2DArray"\n' if arr else 'importer="texture"\ntype="CompressedTexture2D"\n') + uid
    p = dict([("compress/mode", 2), ("compress/high_quality", "true"), ("compress/lossy_quality", 0.7), ("compress/hdr_compression", 1), ("compress/channel_pack", 0), ("mipmaps/generate", "true"), ("mipmaps/limit", -1)])
    if arr: p.update({"slices/horizontal": 1, "slices/vertical": 11})
    else: p.update({"compress/normal_map": 2, "roughness/mode": 1, "process/fix_alpha_border": "false", "process/premult_alpha": "false", "process/size_limit": 0, "detect_3d/compress_to": 0})
    open(imp, "w").write("[remap]\n\n%s\n[deps]\n\nsource_file=\"res://snowmen/textures/%s\"\n\n[params]\n\n%s\n" % (head, n, "\n".join(f"{k}={v}" for k, v in p.items())))
