#!/usr/bin/env bash
set -euo pipefail

# --- Config ---
VERCEL_REPO="$HOME/Code/work/vercel"
TEST_APP="$HOME/Code/test-dotnet-app"

# --- Colors ---
cyan='\033[0;36m'
green='\033[0;32m'
red='\033[0;31m'
reset='\033[0m'

step() { echo -e "\n${cyan}▸ $1${reset}"; }
ok()   { echo -e "${green}✓ $1${reset}"; }
fail() { echo -e "${red}✗ $1${reset}"; exit 1; }

# --- Checks ---
[[ -d "$VERCEL_REPO/packages/dotnet" ]] || fail "packages/dotnet not found in $VERCEL_REPO"
[[ -f "$TEST_APP/Program.cs" ]]         || fail "No Program.cs in $TEST_APP"
command -v dotnet >/dev/null             || fail "dotnet CLI not found"

# --- Rebuild packages ---
step "Building @vercel/frameworks"
(cd "$VERCEL_REPO/packages/frameworks" && pnpm build)
ok "Frameworks compiled"

step "Building @vercel/dotnet"
(cd "$VERCEL_REPO/packages/dotnet" && pnpm build)
ok "Dotnet builder compiled"

# --- Ensure the CLI can find @vercel/dotnet locally ---
BUILDERS_DIR="$TEST_APP/.vercel/builders/node_modules/@vercel"
if [[ ! -L "$BUILDERS_DIR/dotnet" ]]; then
    step "Symlinking @vercel/dotnet into .vercel/builders"
    mkdir -p "$BUILDERS_DIR"
    ln -sf "$VERCEL_REPO/packages/dotnet" "$BUILDERS_DIR/dotnet"
    echo '{"private":true}' > "$TEST_APP/.vercel/builders/package.json"
    ok "Symlinked"
fi

# --- Ensure project.json has framework: dotnet ---
PROJECT_JSON="$TEST_APP/.vercel/project.json"
if [[ ! -f "$PROJECT_JSON" ]] || ! grep -q '"framework"' "$PROJECT_JSON" 2>/dev/null; then
    step "Writing .vercel/project.json"
    mkdir -p "$TEST_APP/.vercel"
    cat > "$PROJECT_JSON" << 'EOF'
{
  "projectId": "test-local",
  "orgId": "test-local",
  "settings": {
    "framework": "dotnet",
    "buildCommand": null,
    "outputDirectory": null
  }
}
EOF
    ok "Project settings written"
fi

# --- Run vercel dev ---
step "Starting vercel dev on $TEST_APP"
echo "  Press Ctrl+C to stop"
echo ""

VERCEL_USE_EXPERIMENTAL_FRAMEWORKS=1 \
    node "$VERCEL_REPO/packages/cli/dist/vc.js" dev --local --cwd "$TEST_APP"
