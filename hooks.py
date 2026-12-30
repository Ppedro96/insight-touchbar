#!/usr/bin/env python3
"""Liga/desliga o hook de atividade do Insight Touch Bar no ~/.claude/settings.json.

Só adiciona entradas novas em PreToolUse/PostToolUse (async). Não toca nos hooks do
PedroAgentBridgeHook.js nem em nada mais. Backup antes de gravar.
Uso: hooks.py install | uninstall | status
"""
import json
import os
import shutil
import sys
import time

SETTINGS = os.path.expanduser("~/.claude/settings.json")
HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "activity-hook.sh")
EVENTS = ("PreToolUse", "PostToolUse")


def is_ours(entry):
    return any(HOOK in (h.get("command") or "") for h in entry.get("hooks", []))


def load():
    with open(SETTINGS, encoding="utf-8") as f:
        return json.load(f)


def save(data):
    backup = f"{SETTINGS}.bak-touchbar-{time.strftime('%Y%m%d-%H%M%S')}"
    shutil.copy2(SETTINGS, backup)
    tmp = SETTINGS + ".tmp-touchbar"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    json.load(open(tmp, encoding="utf-8"))  # valida antes de trocar
    os.replace(tmp, SETTINGS)
    print("backup:", backup)


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "status"
    data = load()
    hooks = data.setdefault("hooks", {})
    if action == "install":
        changed = False
        for event in EVENTS:
            entries = hooks.setdefault(event, [])
            if not any(is_ours(e) for e in entries):
                entries.append({"hooks": [{"type": "command", "command": HOOK, "async": True}]})
                changed = True
        if changed:
            save(data)
        print("instalado" if changed else "já estava instalado")
    elif action == "uninstall":
        changed = False
        for event in EVENTS:
            before = hooks.get(event, [])
            after = [e for e in before if not is_ours(e)]
            if len(after) != len(before):
                changed = True
                if after:
                    hooks[event] = after
                else:
                    hooks.pop(event, None)
        if changed:
            save(data)
        print("removido" if changed else "não estava instalado")
    else:
        for event in EVENTS:
            print(event, "ok" if any(is_ours(e) for e in hooks.get(event, [])) else "ausente")


if __name__ == "__main__":
    main()
