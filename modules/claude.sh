# Module claude: Claude Code, from the official native installer. The native
# install updates itself, so a re-run changes nothing once it is installed.

step "Installing Claude Code (skipped if present)..."
if ! command -v claude >/dev/null; then
  curl -fsSL https://claude.ai/install.sh | bash
fi
