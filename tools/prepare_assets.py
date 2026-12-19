"""Run once from the project folder:  python tools/prepare_assets.py path\to\deskview.ico
Makes assets/deskview.png (for the UI), copies the colour icon and makes the dimmed tray icon."""
import shutil, sys
from PIL import Image

src = sys.argv[1]
shutil.copy(src, "assets/deskview.ico")
ico = Image.open(src)
big = ico.ico.getimage(max(ico.ico.sizes())).convert("RGBA")
big.resize((256, 256), Image.LANCZOS).save("assets/deskview.png")
alpha = big.getchannel("A").point(lambda a: int(a * 0.55))
grey = big.convert("L").convert("RGBA")
grey.putalpha(alpha)
grey.save("assets/deskview_off.ico", sizes=[(16, 16), (32, 32), (48, 48), (64, 64)])
print("assets ready")
