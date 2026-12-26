"""Build an offline comparison gallery from the opt-in AppKit captures."""
from pathlib import Path
import plistlib
import shutil
import sys

root = Path(__file__).resolve().parent.parent
with (root / "packaging/Info.plist").open("rb") as plist:
    version = plistlib.load(plist)["CFBundleShortVersionString"]

source = Path(sys.argv[1])
out = Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
groups = {
    "Workspace": "desktop home compact focus conversation draft suggestions no-selection wide resized expanded empty waiting error",
    "Notebooks": "chat-menu large-library welcome-switcher books create library search actions",
    "Sources": "sources add link paste source-menu selection reader citations small-passages nested",
    "Studio": "studio generate saved new-note Note quiz Flashcards Slide-deck Audio-overview Briefing Study-guide FAQ Timeline Mind-map Data-table Custom-report export",
    "Preferences": "first-run models settings chat-settings setup installed compare directory browse-search variants fit-warning downloading retry ready offline data shortcuts",
}
labels = {
    "home": "Notebook", "desktop":"1920 × 1080 workspace", "compact":"Compact notebook", "wide":"Wide reader",
    "resized":"Adjusted reading width", "expanded":"Expanded reader", "empty":"New notebook",
    "waiting":"Waiting for an answer", "error":"Import error", "create":"Name a notebook",
    "books":"Switch notebooks", "actions":"Notebook actions", "add":"Add sources", "link":"Import a link",
    "paste":"Paste text", "source-menu":"Source actions", "selection":"Source selection",
    "reader":"Find in source", "citations":"Active citation", "small-passages":"Compact passage reader",
    "nested":"Passage from a quiz", "generate":"Create flashcards", "note":"Saved note", "new-note":"Note editor",
    "models":"Model picker", "settings":"General", "installed":"Local models", "compare":"Compare sources", "offline":"Ollama offline",
    "chat-settings":"Chat preferences", "setup":"First model", "downloading":"Downloading", "retry":"Retry download", "ready":"Model ready",
    "directory":"Library sample", "browse-search":"Task search", "variants":"Suggested sizes", "fit-warning":"Memory warning",
    "data":"Data and privacy", "shortcuts":"Keyboard shortcuts",
}
shutil.copyfile(root / "website/public/whichbit.png", out / "icon.png")
html = ['''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Whichbit · Appearance review</title><link rel="icon" href="icon.png">
<style>
:root{color-scheme:light dark;--paper:#f2f3f5;--ink:#202125;--dim:#62666d}
@media(prefers-color-scheme:dark){:root{--paper:#141415;--ink:#efeff0;--dim:#adaeb2}}
body{margin:auto;max-width:1730px;padding:3vw;color:var(--ink);background:var(--paper);font:14px -apple-system,system-ui,sans-serif}
header,nav{display:flex;align-items:center;gap:12px}header{margin-bottom:24px}header img{width:70px}
h1,h2{letter-spacing:-.6px;font-weight:600;font-size:25px;margin:0 0 5px}p{margin:0;color:var(--dim)}
nav{position:sticky;top:0;background:var(--paper);padding:16px 0;gap:22px;overflow:auto}nav a{color:var(--ink);text-decoration:none;font-weight:500}nav a:hover{text-decoration:underline}
h2{margin:44px 0 28px;scroll-margin-top:66px}h3{font-size:15px;font-weight:500;margin:25px 0 13px}
section{display:grid;grid-template-columns:1fr 1fr;gap:2vw;margin-bottom:38px}section img{display:block;width:100%;border-radius:12px;box-shadow:0 2px 10px #0001}
@media(max-width:800px){section{grid-template-columns:1fr}}
</style></head><body><header><img src="icon.png" alt=""><div><h1>Whichbit ''' + version + '''</h1>
<p>Sample notebook · Light and dark mode · Select a view for full resolution</p></div></header><nav>''']
html.extend(f'<a href="#{group}">{group}</a>' for group in groups)
html.append('</nav>')
for group, names in groups.items():
    html.append(f'<h2 id="{group}">{group}</h2>')
    for name in names.split():
        label = labels.get(name, name.replace("-", " ").capitalize() if name != "FAQ" else name)
        html.append(f'<h3>{label}</h3><section>')
        for theme in ("light", "dark"):
            path = f"{theme}-{name}.png"
            if (source/path).stat().st_size < 5000:
                raise ValueError(path)
            shutil.copyfile(source/path, out/path)
            html.append(f'<a href="{path}"><img alt="{label} in {theme} mode" loading="lazy" src="{path}"></a>')
        html.append("</section>")
(out/"index.html").write_text("".join(html)+"</body></html>", encoding="utf-8")
