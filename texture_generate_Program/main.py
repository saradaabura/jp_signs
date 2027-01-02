"""
Only Windows! (フォントパスがWindows用)
日本語版で!
"""
import os
import json
from PIL import Image, ImageFont, ImageDraw
import requests

# --- 設定 ---
# フォントの指定
FONT_PATH = "C:/Windows/Fonts/msgothic.ttc"
FONT_SIZE = 14
CHAR_SIZE = 16
COLS = 32            # 1ページの横マス数 (32*16 = 512px)
ROWS = 32            # 1ページの縦マス数
PER_PAGE = COLS * ROWS
OUTPUT_DIR = "textures"            # modのtextures
INDEX_PATH = "font_index.json"     # modのルートに置く
ATLAS_PREFIX = "jp_f_atlas_"       # jp_f_atlas_0.png, jp_f_atlas_1.png ...

# 追加で必ず入れたい文字(空白など)
EXTRA_CHARS = " 　"

# --- 文字リスト取得 ---
url = "https://raw.githubusercontent.com/PaddlePaddle/PaddleOCR/refs/heads/release/2.7/ppocr/utils/dict/japan_dict.txt"
joyo_filename = "jouyou.txt"
if not os.path.exists(joyo_filename):
    response = requests.get(url)
    if response.status_code == 200:
        with open(joyo_filename, "w", encoding="utf-8") as f:
            f.write(response.text)
        print("ダウンロードしたよ")

chars = []
seen = set()

def add_char(c):
    if c and c not in seen:
        seen.add(c)
        chars.append(c)

with open(joyo_filename, "r", encoding="utf-8") as f:
    for line in f:
        c = line.strip()   # 改行削除(空行は飛ばす)
        if len(c) == 1:    # 1文字のみ採用
            add_char(c)

for c in EXTRA_CHARS:
    add_char(c)

# --- アトラス生成 ---
os.makedirs(OUTPUT_DIR, exist_ok=True)
font = ImageFont.truetype(FONT_PATH, FONT_SIZE)

page_count = (len(chars) + PER_PAGE - 1) // PER_PAGE
pages = [Image.new("RGBA", (COLS * CHAR_SIZE, ROWS * CHAR_SIZE), (0, 0, 0, 0))
         for _ in range(page_count)]

index = {}
for i, c in enumerate(chars):
    page = i // PER_PAGE
    local = i % PER_PAGE
    col = local % COLS
    row = local // COLS

    img = Image.new("RGBA", (CHAR_SIZE, CHAR_SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    bbox = draw.textbbox((0, 0), c, font=font)
    w, h = bbox[2] - bbox[0], bbox[3] - bbox[1]
    draw.text(((CHAR_SIZE - w) / 2, (CHAR_SIZE - h) / 2 - 2), c,
              font=font, fill=(255, 255, 255, 255))

    pages[page].paste(img, (col * CHAR_SIZE, row * CHAR_SIZE))
    index["{:x}".format(ord(c))] = i   # キー: Unicode16進, 値: 通し番号

page_names = []
for p, im in enumerate(pages):
    name = f"{ATLAS_PREFIX}{p}.png"
    im.save(os.path.join(OUTPUT_DIR, name))
    page_names.append(name)

# --- 構成ファイル ---
config = {
    "cell": CHAR_SIZE,
    "cols": COLS,
    "rows": ROWS,
    "pages": page_names,
    "chars": index,
}
with open(INDEX_PATH, "w", encoding="utf-8") as f:
    json.dump(config, f, ensure_ascii=False, separators=(",", ":"))

print(f"生成完了: {len(chars)}文字 / {page_count}ページ")