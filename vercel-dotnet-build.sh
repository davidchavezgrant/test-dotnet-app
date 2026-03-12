#!/usr/bin/env bash
set -euo pipefail

# --- Config ---
VERCEL_REPO="$HOME/Code/work/vercel"
TEST_APP="$HOME/Code/test-dotnet-app"

# --- Colors ---
cyan='\033[0;36m'
green='\033[0;32m'
red='\033[0;31m'
yellow='\033[0;33m'
reset='\033[0m'

step() { echo -e "\n${cyan}▸ $1${reset}"; }
ok()   { echo -e "${green}✓ $1${reset}"; }
warn() { echo -e "${yellow}⚠ $1${reset}"; }
fail() { echo -e "${red}✗ $1${reset}"; exit 1; }

# --- Checks ---
[[ -d "$VERCEL_REPO/packages/dotnet" ]] || fail "packages/dotnet not found in $VERCEL_REPO"
[[ -f "$TEST_APP/Program.cs" ]]         || fail "No Program.cs in $TEST_APP"
command -v dotnet >/dev/null             || fail "dotnet CLI not found"

# --- Rebuild packages that the CLI loads at runtime ---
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

# --- Clean previous build output ---
rm -rf "$TEST_APP/.vercel/output"

# --- Run vercel build via the CLI ---
step "Running vercel build --cwd $TEST_APP"
VERCEL_USE_EXPERIMENTAL_FRAMEWORKS=1 \
    node "$VERCEL_REPO/packages/cli/dist/vc.js" build --cwd "$TEST_APP"
ok "Build complete"

# --- Inspect output ---
OUTPUT="$TEST_APP/.vercel/output"
FUNC_DIR="$OUTPUT/functions/Program.func"

step "Build output structure"
if [[ ! -d "$OUTPUT" ]]; then
    fail "No output at $OUTPUT"
fi

find "$OUTPUT" -type f | sort | while read -r f; do
    size=$(stat -f%z "$f" 2>/dev/null || stat -c%s "$f" 2>/dev/null)
    printf "  %-60s %s\n" "${f#$OUTPUT/}" "${size} bytes"
done

echo ""
step "Lambda config"
if [[ -f "$FUNC_DIR/.vc-config.json" ]]; then
    cat "$FUNC_DIR/.vc-config.json" | sed 's/^/    /'
else
    warn "No .vc-config.json found"
fi

echo ""
step "Binary check"
for name in executable user-server; do
    bin="$FUNC_DIR/$name"
    if [[ -f "$bin" ]]; then
        printf "  %-15s " "$name:"
        file "$bin" | sed 's/.*: //'
    else
        warn "Missing $name"
    fi
done

echo ""
ok "Done"
