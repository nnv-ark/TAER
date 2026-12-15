#!/bin/zsh
# Installs a pre-commit hook that runs `scripts/check.sh --fast` (lint + TaerKit tests).
set -euo pipefail

root="${0:A:h:h}"
cd "$root"

hooks_dir="$(git rev-parse --git-path hooks)"
hook="$hooks_dir/pre-commit"

cat > "$hook" <<'EOF'
#!/bin/zsh
set -euo pipefail
exec "$(git rev-parse --show-toplevel)/scripts/check.sh" --fast
EOF
chmod +x "$hook"

echo "Installed pre-commit hook at $hook"
