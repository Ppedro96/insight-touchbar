#!/bin/sh
# Insight Touch Bar — hook de ATIVIDADE do Claude Code (PreToolUse/PostToolUse, async).
# Só registra qual ferramenta está rodando, pra Touch Bar mostrar "Editando main.swift · 7s".
# Não imprime nada e sai 0: não aprova, não nega, não altera o fluxo de permissão.
# Grava fora da ponte do notch: ~/.local/share/insight-touchbar/activity/<session_id>.json
dir="$HOME/.local/share/insight-touchbar/activity"
mkdir -p "$dir" 2>/dev/null || exit 0
payload=$(cat)
sid=$(printf '%s' "$payload" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)
[ -n "$sid" ] || exit 0
tmp="$dir/.$sid.$$"
printf '%s' "$payload" > "$tmp" 2>/dev/null && mv -f "$tmp" "$dir/$sid.json" 2>/dev/null
exit 0
