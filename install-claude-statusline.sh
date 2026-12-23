#!/usr/bin/env bash
# Installs the Claude Code status line for the current user.
# Usage: bash install-claude-statusline.sh   (needs python3; safe to re-run)
set -euo pipefail

command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }
dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
mkdir -p "$dir"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

cat > "$tmp" <<'STATUSLINE_PY'
#!/usr/bin/env python3
"""Claude Code status line: usage on line 1, model/effort/dir on line 2."""
import json
import sys
import time

BOLD = "\033[1m"
GRAY = "\033[90m"
GREEN = "\033[32m"
CYAN = "\033[36m"
ORANGE = "\033[38;5;214m"
RESET = "\033[0m"


def until(epoch):
    secs = max(0, int(epoch - time.time()))
    days, rem = divmod(secs, 86400)
    hours, rem = divmod(rem, 3600)
    mins = rem // 60
    return f"{days}d {hours}h" if days else f"{hours}h {mins}m"

WARN = "\033[38;5;208m"
CRIT = "\033[38;5;196m"


def level(value, warn, crit, default):
    if value >= crit:
        return CRIT
    if value >= warn:
        return WARN
    return default

def segment(label, pct, resets_at=None):
    vc = level(pct, 75, 90, GREEN)
    s = f"{BOLD}{label}:{RESET} {vc}{round(pct)}%{RESET}"
    if resets_at:
        s += f" {GRAY}resets in{RESET} {level(pct, 75, 90, CYAN)}{until(resets_at)}{RESET}"
    return s

try:
    d = json.loads(sys.stdin.read() or "{}")
except json.JSONDecodeError:
    d = {}

segments = []
limits = d.get("rate_limits") or {}
for key, label in (("five_hour", "5h"), ("seven_day", "7d")):
    lim = limits.get(key)
    if lim and lim.get("used_percentage") is not None:
        segments.append(segment(label, lim["used_percentage"], lim.get("resets_at")))

ctx = (d.get("context_window") or {}).get("total_input_tokens")
if ctx is not None:
    segments.append(f"{BOLD}ctx:{RESET} {level(ctx, 150000, 250000, GREEN)}{ctx / 1000:.1f}k{RESET}")

model = (d.get("model") or {}).get("display_name") or "?"
effort = (d.get("effort") or {}).get("level") or ""
cwd = (d.get("workspace") or {}).get("current_dir") or d.get("cwd") or ""

if segments:
    print(f"  {GRAY}|{RESET}  ".join(segments))
line2 = f"{ORANGE}{model}{RESET}"
if effort:
    line2 += f" {GRAY}{effort}{RESET}"
if cwd:
    line2 += f" {GRAY}·{RESET} {GREEN}{cwd}{RESET}"
print(line2)
STATUSLINE_PY

python3 - "$dir" "$tmp" <<'INSTALL_PY'
import json, os, shlex, shutil, sys, time

folder, source = os.path.abspath(sys.argv[1]), sys.argv[2]
script = os.path.join(folder, "statusline.py")
settings = os.path.join(folder, "settings.json")
stamp = time.strftime("%Y%m%d-%H%M%S")


def read(path):
    if not os.path.exists(path):
        return ""
    with open(path, encoding="utf-8") as f:
        return f.read()


def save(path, text):
    old = read(path)
    if old == text:
        print(f"unchanged  {path}")
        return
    if old:
        shutil.copy2(path, f"{path}.bak-{stamp}")
        print(f"backed up  {path}.bak-{stamp}")
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"wrote      {path}")


# Check the settings before changing anything.
current = read(settings)
try:
    data = json.loads(current) if current.strip() else {}
except json.JSONDecodeError as e:
    sys.exit(f"{settings} is not valid JSON ({e}); nothing changed")
if not isinstance(data, dict):
    sys.exit(f"{settings} is not a JSON object; nothing changed")

save(script, read(source))
wanted = {"type": "command", "command": f"python3 {shlex.quote(script)}"}
if data.get("statusLine") == wanted:
    print(f"unchanged  {settings}")
else:
    data["statusLine"] = wanted
    save(settings, json.dumps(data, indent=2, ensure_ascii=False) + "\n")
INSTALL_PY

echo "Test output:"
echo '{"model":{"display_name":"Test"},"cwd":"/tmp"}' | python3 "$dir/statusline.py"
echo "Done. Restart Claude Code if the status line does not appear."
