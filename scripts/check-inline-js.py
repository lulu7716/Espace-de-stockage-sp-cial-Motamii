from pathlib import Path
import re
import subprocess
import tempfile

html = Path("index.html").read_text(encoding="utf-8")
scripts = re.findall(r"<script\\b[^>]*>(.*?)</script\\s*>", html, flags=re.IGNORECASE | re.DOTALL)
checked = 0

for number, source in enumerate(scripts, start=1):
    if not source.strip():
        continue
    with tempfile.NamedTemporaryFile(mode="w", suffix=".mjs", encoding="utf-8") as handle:
        handle.write(source)
        handle.flush()
        result = subprocess.run(["node", "--check", handle.name], text=True, capture_output=True)
    if result.returncode:
        print(f"Erreur JavaScript dans le script inline #{number}:")
        print(result.stdout)
        print(result.stderr)
        raise SystemExit(result.returncode)
    checked += 1

print(f"OK : {checked} script(s) JavaScript inline vérifié(s).")
