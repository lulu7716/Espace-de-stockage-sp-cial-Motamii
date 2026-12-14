from pathlib import Path
import re
import subprocess
import tempfile

checked = 0

for html_path in (Path("index.html"), Path("compte.html")):
    html = html_path.read_text(encoding="utf-8")
    scripts = re.findall(r"<script\\b[^>]*>(.*?)</script\\s*>", html, flags=re.IGNORECASE | re.DOTALL)

    for number, source in enumerate(scripts, start=1):
        if not source.strip():
            continue
        with tempfile.NamedTemporaryFile(mode="w", suffix=".mjs", encoding="utf-8") as handle:
            handle.write(source)
            handle.flush()
            result = subprocess.run(["node", "--check", handle.name], text=True, capture_output=True)
        if result.returncode:
            print(f"Erreur JavaScript dans {html_path}, script inline #{number}:")
            print(result.stdout)
            print(result.stderr)
            raise SystemExit(result.returncode)
        checked += 1

print(f"OK : {checked} script(s) JavaScript inline vérifié(s) dans index.html et compte.html.")
