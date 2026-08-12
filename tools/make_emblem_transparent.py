"""把卡图左上角裁剪出的流派徽记做成透明背景 PNG。

只抠外部背景、完整保留徽记内部细节。方法：
1) 低阈值 flood-fill 从四边清除颜色连续的外部背景；
2) 按 HSV 亮度提取金色徽记轮廓，闭运算 + 孔洞填充生成「徽记保护区域」；
3) 保护区域与清除结果取并集，按连通域清理杂点，边缘羽化。

用法:
    python tools/make_emblem_transparent.py \
        --input assets/art/icons/pure_faith_emblem.png \
        --output assets/art/icons/pure_faith_emblem_alpha.png \
        --preview tmp/pure_faith_emblem_preview.png
"""

import argparse
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage


def flood_background(rgb: np.ndarray, thresh: float) -> np.ndarray:
    """从图像四边扩散，标记颜色连续相似的像素为外部背景。"""
    h, w = rgb.shape[:2]
    bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()

    for x in range(w):
        if not bg[0, x]:
            bg[0, x] = True
            q.append((0, x))
        if not bg[h - 1, x]:
            bg[h - 1, x] = True
            q.append((h - 1, x))
    for y in range(h):
        if not bg[y, 0]:
            bg[y, 0] = True
            q.append((y, 0))
        if not bg[y, w - 1]:
            bg[y, w - 1] = True
            q.append((y, w - 1))

    arr = rgb.astype(np.float32)
    while q:
        y, x = q.popleft()
        center = arr[y, x]
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and not bg[ny, nx]:
                if np.linalg.norm(arr[ny, nx] - center) <= thresh:
                    bg[ny, nx] = True
                    q.append((ny, nx))
    return bg


def main() -> None:
    parser = argparse.ArgumentParser(description="流派徽记透明化工具（只抠外部背景）")
    parser.add_argument("--input", required=True, help="源裁剪图（含背景）")
    parser.add_argument("--output", required=True, help="输出透明 PNG")
    parser.add_argument("--preview", default="", help="棋盘格预览图（可选）")
    parser.add_argument("--color-thresh", type=float, default=20.0, help="背景 flood 颜色阈值（RGB 欧氏距离）")
    parser.add_argument("--hue-min", type=int, default=15, help="金色色相下限（PIL 0-180）")
    parser.add_argument("--hue-max", type=int, default=70, help="金色色相上限")
    parser.add_argument("--sat-min", type=int, default=50, help="金色饱和度下限")
    parser.add_argument("--val-min", type=int, default=120, help="金色明度下限（区分暗背景）")
    parser.add_argument("--dilate", type=int, default=10, help="金色轮廓闭运算迭代次数")
    parser.add_argument("--min-area", type=int, default=500, help="保留的最小连通域面积（像素）")
    parser.add_argument("--keep-mode", choices=["max", "all"], default="max", help="max=只保留最大连通域（默认）；all=保留所有面积达标的域")
    parser.add_argument("--edge-contract", type=int, default=0, help="最终边缘收缩像素数（去掉外圈残留）")
    parser.add_argument("--feather", type=float, default=1.5, help="边缘羽化半径（像素）")
    args = parser.parse_args()

    rgb = np.asarray(Image.open(args.input).convert("RGB"))
    bg = flood_background(rgb, args.color_thresh)
    print(f"外部背景（flood thresh={args.color_thresh}）占比: {bg.mean() * 100:.2f}%")

    # 金色徽记轮廓 → 闭运算 → 孔洞填充
    hsv = np.asarray(Image.fromarray(rgb).convert("HSV"), dtype=np.int16)
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    gold = (h >= args.hue_min) & (h <= args.hue_max) & (s >= args.sat_min) & (v >= args.val_min)
    print(f"金色像素占比: {gold.mean() * 100:.2f}%")
    emblem = ndimage.binary_closing(gold, iterations=args.dilate)
    emblem = ndimage.binary_fill_holes(emblem)
    print(f"徽记保护区域占比: {emblem.mean() * 100:.2f}%")

    # 并集：清除的背景之外 + 徽记保护区域
    final = (~bg) | emblem
    lab, n = ndimage.label(final)
    sizes = ndimage.sum(final, lab, range(1, n + 1))
    if args.keep_mode == "max":
        keep_ids = [int(np.argmax(sizes)) + 1]
    else:
        keep_ids = [int(i + 1) for i, size in enumerate(sizes) if size >= args.min_area]
        if not keep_ids:
            keep_ids = [int(np.argmax(sizes)) + 1]
    final = np.isin(lab, keep_ids)
    print(f"连通域 {n} 个，keep-mode={args.keep_mode}，保留 {len(keep_ids)} 个")

    if args.edge_contract > 0:
        final = ndimage.binary_erosion(final, iterations=args.edge_contract)
        print(f"边缘收缩 {args.edge_contract}px 后占比: {final.mean() * 100:.2f}%")

    alpha = (final * 255).astype("uint8")
    if args.feather > 0:
        alpha = np.asarray(Image.fromarray(alpha).filter(ImageFilter.GaussianBlur(args.feather)))

    rgba = np.dstack([rgb, alpha]).astype("uint8")
    out_img = Image.fromarray(rgba, "RGBA")
    Path(args.output).parent.mkdir(parents=True, exist_ok=True)
    out_img.save(args.output)
    print(f"已保存透明版: {args.output}")

    if args.preview:
        _save_preview(out_img, args.preview)
        print(f"已保存预览: {args.preview}")


def _save_preview(rgba: Image.Image, path: str) -> None:
    """棋盘格背景 + 透明徽记预览。"""
    cell = 16
    w, h = rgba.size
    bg = Image.new("RGB", (w, h))
    px = bg.load()
    for y in range(h):
        for x in range(w):
            px[x, y] = (210, 210, 210) if ((x // cell) + (y // cell)) % 2 == 0 else (235, 235, 235)
    bg.paste(rgba, (0, 0), rgba)
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    bg.save(path)


if __name__ == "__main__":
    main()
