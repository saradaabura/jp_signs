"""
多言語対応フォント(Noto Sans CJK)から収録文字をすべて抽出し、
テクスチャアトラスと font_index.json を生成するスクリプト
"""
import os
import json
import unicodedata
from PIL import Image, ImageFont, ImageDraw
from fontTools.ttLib import TTFont
import requests

# --- 設定 ---
FONT_URL = "https://github.com/notofonts/noto-cjk/raw/main/Sans/OTC/NotoSansCJK-Regular.ttc"
FONT_PATH = "NotoSansCJK-Regular.ttc"
FONT_INDEX = 0       # 0: Noto Sans CJK JP (日本語字形を優先しつつ中韓文字も網羅)
FONT_SIZE = 14
CHAR_SIZE = 16
COLS = 64            # 1ページの横マス数 (64*16 = 1024px)
ROWS = 64            # 1ページの縦マス数 (64*16 = 1024px)
PER_PAGE = COLS * ROWS
OUTPUT_DIR = "textures"            # modのtextures
INDEX_PATH = "font_index.json"     # modのルートに置く
ATLAS_PREFIX = "jp_f_atlas_"       # jp_f_atlas_0.png, jp_f_atlas_1.png ...

# 追加で必ず入れたい文字(空白など)
EXTRA_CHARS = " 　"

# 除外する Unicode カテゴリ
# Cc: 制御文字, Cf: フォーマット文字, Cs: サロゲート, Co: 私用領域, Cn: 未割り当て
# Mn/Mc/Me: 結合文字(単体では位置がずれるため除外)
EXCLUDE_CATEGORIES = {"Cc", "Cf", "Cs", "Co", "Cn", "Mn", "Mc", "Me"}

# --- フォント取得 ---
if not os.path.exists(FONT_PATH):
    print(f"フォントをダウンロード中: {FONT_URL}")
    response = requests.get(FONT_URL, stream=True)
    response.raise_for_status()
    with open(FONT_PATH, "wb") as f:
        for chunk in response.iter_content(chunk_size=1024 * 1024):
            if chunk:
                f.write(chunk)
    print("ダウンロード完了")

# --- フォントから対応文字を抽出 ---
ttfont = TTFont(FONT_PATH, fontNumber=FONT_INDEX, lazy=True)
cmap = ttfont.getBestCmap() or {}
ttfont.close()

chars = []
seen = set()

def add_char(c):
    if c and c not in seen:
        seen.add(c)
        chars.append(c)

for c in EXTRA_CHARS:
    add_char(c)

for cp in sorted(cmap.keys()):
    if cp < 0x20:
        continue
    c = chr(cp)
    if unicodedata.category(c) in EXCLUDE_CATEGORIES:
        continue
    add_char(c)

# --- アトラス生成 ---
os.makedirs(OUTPUT_DIR, exist_ok=True)
for fname in os.listdir(OUTPUT_DIR):
    if fname.startswith(ATLAS_PREFIX) and fname.endswith(".png"):
        os.remove(os.path.join(OUTPUT_DIR, fname))

font = ImageFont.truetype(FONT_PATH, FONT_SIZE, index=FONT_INDEX)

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
    # ベースライン揃え(y=13)で横中央に描画し、文字種ごとの高さを自然に揃える
    draw.text((CHAR_SIZE / 2, 13), c, font=font,
              fill=(255, 255, 255, 255), anchor="ms")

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
