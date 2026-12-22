"""App icon: a D-pad cross on a dark panel. Deliberately plain — no text."""

from PIL import Image, ImageDraw, ImageFilter

S = 1024
BG = (16, 17, 20)
FG = (235, 238, 245)


def rounded(draw, box, r, fill):
    draw.rounded_rectangle(box, radius=r, fill=fill)


def main(path):
    img = Image.new("RGB", (S, S), BG)
    d = ImageDraw.Draw(img)

    cx = cy = S // 2
    arm = 250          # cross arm length from centre
    thick = 170        # arm thickness
    r = 44

    # Vertical bar
    rounded(d, (cx - thick // 2, cy - arm, cx + thick // 2, cy + arm), r, FG)
    # Horizontal bar
    rounded(d, (cx - arm, cy - thick // 2, cx + arm, cy + thick // 2), r, FG)
    # Centre boss, punched back to background so the cross reads as a pad
    boss = 150
    rounded(d, (cx - boss // 2, cy - boss // 2, cx + boss // 2, cy + boss // 2), 34, BG)
    # Mount Fuji-ish dot in the middle
    dot = 56
    d.ellipse((cx - dot // 2, cy - dot // 2, cx + dot // 2, cy + dot // 2), fill=FG)

    # Soft glow pass
    glow = img.filter(ImageFilter.GaussianBlur(18))
    img = Image.blend(img, glow, 0.35)
    d = ImageDraw.Draw(img)
    # Redraw crisp on top of the glow
    rounded(d, (cx - thick // 2, cy - arm, cx + thick // 2, cy + arm), r, FG)
    rounded(d, (cx - arm, cy - thick // 2, cx + arm, cy + thick // 2), r, FG)
    rounded(d, (cx - boss // 2, cy - boss // 2, cx + boss // 2, cy + boss // 2), 34, BG)
    d.ellipse((cx - dot // 2, cy - dot // 2, cx + dot // 2, cy + dot // 2), fill=FG)

    img.save(path, "PNG")


if __name__ == "__main__":
    import sys

    out = sys.argv[1] if len(sys.argv) > 1 else "AppIcon.png"
    main(out)
    print("wrote", out)
