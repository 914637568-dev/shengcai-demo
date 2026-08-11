"""
基于火山方舟 Seedream API 的卡牌插画生成脚本。

用法:
    python tools/seedream_card_art.py --card 湮灭射击 --prompt "..." [--out DIR]

配置:
    从环境变量 ARK_API_KEY 或项目根目录 .env 中读取 API 密钥。
"""

import argparse
import base64
import json
import os
import sys
import time
from pathlib import Path

import requests


API_URL = "https://ark.cn-beijing.volces.com/api/v3/images/generations"
DEFAULT_MODEL = "doubao-seedream-4-0-250828"


def load_api_key() -> str:
    """从环境变量或项目根目录 .env 中读取 API 密钥。"""
    key = os.environ.get("ARK_API_KEY")
    if key:
        return key.strip()

    env_file = Path(__file__).resolve().parent.parent / ".env"
    if env_file.exists():
        for line in env_file.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line.startswith("ARK_API_KEY="):
                return line.split("=", 1)[1].strip().strip('"').strip("'")

    print("错误：未找到 ARK_API_KEY，请设置环境变量或配置 .env 文件。")
    sys.exit(1)


def generate_image(
    api_key: str,
    prompt: str,
    *,
    model: str = DEFAULT_MODEL,
    size: str = "1024x1536",
    output_path: Path,
    edit_image_path: str = "",
    max_retries: int = 3,
) -> Path:
    """调用 Seedream API 生成单张图片并保存到本地，失败时自动重试。"""
    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
    }
    payload = {
        "model": model,
        "prompt": prompt,
        "size": size,
        "response_format": "b64_json",
        "watermark": False,
    }
    if edit_image_path:
        ref = Path(edit_image_path)
        mime = "png" if ref.suffix.lower() == ".png" else "jpeg"
        payload["image"] = [
            f"data:image/{mime};base64," + base64.b64encode(ref.read_bytes()).decode()
        ]

    for attempt in range(1, max_retries + 1):
        try:
            resp = requests.post(API_URL, headers=headers, json=payload, timeout=180)
            if resp.status_code != 200:
                detail = resp.text[:800]
                raise RuntimeError(f"HTTP {resp.status_code}: {detail}")

            data = resp.json()
            if not data.get("data"):
                raise RuntimeError(f"响应中没有图片数据: {json.dumps(data, ensure_ascii=False)[:800]}")

            item = data["data"][0]
            image_bytes = None
            if item.get("b64_json"):
                image_bytes = base64.b64decode(item["b64_json"])
            elif item.get("url"):
                image_bytes = requests.get(item["url"], timeout=120).content

            if not image_bytes:
                raise RuntimeError("响应中既没有 b64_json 也没有可下载的 url")

            output_path.parent.mkdir(parents=True, exist_ok=True)
            output_path.write_bytes(image_bytes)
            return output_path

        except Exception as exc:
            print(f"[{output_path.name}] 第 {attempt}/{max_retries} 次尝试失败: {exc}")
            if attempt < max_retries:
                time.sleep(2**attempt)

    raise RuntimeError(f"生成失败（已重试 {max_retries} 次）: {output_path.name}")


def main() -> None:
    parser = argparse.ArgumentParser(description="火山方舟 Seedream 卡牌插画生成")
    parser.add_argument("--card", required=True, help="卡牌名称（用于文件名）")
    parser.add_argument("--prompt", required=True, help="英文提示词")
    parser.add_argument("--model", default=DEFAULT_MODEL, help="Seedream 模型 ID")
    parser.add_argument("--size", default="1024x1536", help="输出尺寸（需满足模型最小像素要求）")
    parser.add_argument(
        "--edit-image",
        default="",
        help="本地图片路径；传入后以该图为底图做单图编辑（保留构图，按提示词修改）",
    )
    parser.add_argument(
        "--out",
        default=str(Path(__file__).resolve().parent.parent / "assets" / "art" / "cards"),
        help="输出目录（默认 assets/art/cards）",
    )
    args = parser.parse_args()

    api_key = load_api_key()
    output_dir = Path(args.out)
    output_path = output_dir / f"{args.card}.png"

    print(f"正在生成卡牌插画：{args.card}（模型 {args.model}，尺寸 {args.size}）...")
    saved = generate_image(
        api_key,
        args.prompt,
        model=args.model,
        size=args.size,
        output_path=output_path,
        edit_image_path=args.edit_image,
    )
    print(f"生成成功：{saved}")


if __name__ == "__main__":
    main()
