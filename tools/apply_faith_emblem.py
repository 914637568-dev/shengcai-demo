"""把纯净流徽记合成到卡牌配图左上角。

保证图案一致性：所有纯净流卡牌统一使用正式透明徽记
`assets/art/icons/pure_faith_emblem_alpha.png`，贴到卡图左上角
（与《信仰之刃》原始位置一致，x=0, y=0，不缩放）。

用法:
    python tools/apply_faith_emblem.py \
        --card assets/art/cards/XXX.png \
        --out assets/art/cards/XXX.png

可选参数：
    --emblem 指定徽记文件（默认纯净流徽记）
    --x --y 徽记贴入坐标（默认 0 0）
    --scale 徽记缩放倍率（默认 1.0）
"""

import argparse
from pathlib import Path

from PIL import Image

DEFAULT_EMBLEM = Path(__file__).resolve().parent.parent / "assets" / "art" / "icons" / "pure_faith_emblem_alpha.png"


def main() -> None:
    parser = argparse.ArgumentParser(description="纯净流徽记合成工具")
    parser.add_argument("--card", required=True, help="卡牌配图（1024x1536）")
    parser.add_argument("--out", required=True, help="输出文件路径")
    parser.add_argument("--emblem", default=str(DEFAULT_EMBLEM), help="透明徽记文件")
    parser.add_argument("--x", type=int, default=0, help="贴入 X 坐标")
    parser.add_argument("--y", type=int, default=0, help="贴入 Y 坐标")
    parser.add_argument("--scale", type=float, default=1.0, help="徽记缩放倍率")
    args = parser.parse_args()

    card = Image.open(args.card).convert("RGBA")
    emblem = Image.open(args.emblem).convert("RGBA")
    if args.scale != 1.0:
        w, h = emblem.size
        emblem = emblem.resize((int(w * args.scale), int(h * args.scale)), Image.LANCZOS)

    canvas = card.copy()
    canvas.alpha_composite(emblem, (args.x, args.y))
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    canvas.save(args.out)
    print(f"已合成: {args.out}（徽记位置 x={args.x}, y={args.y}）")


if __name__ == "__main__":
    main()
