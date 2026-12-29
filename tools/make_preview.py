"""Export one local HTML demo with embedded assets and no live service."""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / "web"


def export(path):
    sheet = (WEB / "board.css").read_text(encoding="utf-8")
    js = (WEB / "app.js").read_text(encoding="utf-8")
    html = (WEB / "index.html").read_text(encoding="utf-8")
    html = html.replace('<link rel="stylesheet" href="board.css">', f"<style>{sheet}</style>")
    html = html.replace('<script defer src="app.js"></script>', "")
    policy = ("default-src 'none'; connect-src 'none'; base-uri 'none'; "
              "style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:")
    html = html.replace('<meta name="pulse" content="__LOCAL_KEY__">',
                        '<meta name="pulse" content="__DEMO__">\n'
                        f'  <meta http-equiv="Content-Security-Policy" content="{policy}">')
    if "</script" in js.lower() or "__DEMO__" not in html:
        raise ValueError("Unexpected input")
    html = html.replace("</body>", "<script>\n" + js + "\n</script>\n</body>")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(html, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("path", nargs="?", type=Path, default=ROOT / "dist" / "preview.html")
    export(parser.parse_args().path)

