
#!/usr/bin/env bash

set -euo pipefail

REPO_DIR="$HOME/Documents/GitHub/Hyprland-configs"
CONFIG_DIR="$REPO_DIR/configs"
EXTRAS_DIR="$REPO_DIR/extras"
WALLPAPER_SOURCE="$HOME/Pictures/Wallpapers"
DOCKBAR_SOURCE="$HOME/.local/share/dock-bar"
DOCKBAR_TARGET="$REPO_DIR/local/share/dock-bar"
LOCAL_BIN_SOURCE="$HOME/.local/bin"
LOCAL_BIN_TARGET="$REPO_DIR/local/bin"
MAX_NEW_DOCKBAR_ASSET_SIZE_MB=5

LOCAL_BIN_FILES=(
    "dock-bar"
    "hyprquickpaper"
    "settings"
)

CONFIG_FOLDERS=(
    "btop"
    "nvim"
    "cava"
    "fastfetch"
    "fish"
    "hypr"
    "kitty"
    "quickshell"
    "swaync"
    "snappy-switcher"
    "waybar"
    "wlogout"
    "wofi"
    "xdg-desktop-portal"
    "dock-bar"
    "Thunar"
)

EXTRA_FILES=(
    "install-ai-local-1660TI+.sh"
    "install-waydroid-nvidia.sh"
)

LEGACY_ROOT_FILES=(
    "install-ai-local-1660TI+.sh"
    "install-waydroid-nvidia.sh"
)

CONFIG_FILES=(
    "starship.toml"
    "mimeapps.list"
)

msg() {
    printf '\033[1;34m[INFO]\033[0m %s\n' "$1"
}

ok() {
    printf '\033[1;32m[ OK ]\033[0m %s\n' "$1"
}

warn() {
    printf '\033[1;33m[WARN]\033[0m %s\n' "$1"
}

err() {
    printf '\033[1;31m[ERR ]\033[0m %s\n' "$1" >&2
    exit 1
}

# Validate repository.
[[ -d "$REPO_DIR" ]] || err "Repository directory not found: $REPO_DIR"

cd "$REPO_DIR" || err "Cannot access repository directory."

git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || err "Not a valid Git repository."

# Prevent accidentally including unrelated staged changes.
if ! git diff --cached --quiet; then
    err "You already have staged changes. Commit or unstage them before running this script."
fi

msg "Starting synchronization..."

mkdir -p "$CONFIG_DIR" "$EXTRAS_DIR"

# Synchronize wallpapers.
if [[ -d "$WALLPAPER_SOURCE" ]]; then
    mkdir -p "$REPO_DIR/Wallpapers"

    rsync -a --checksum --delete -- \
        "$WALLPAPER_SOURCE/" \
        "$REPO_DIR/Wallpapers/"

    ok "Wallpapers synchronized"
else
    warn "Wallpapers directory not found: $WALLPAPER_SOURCE"
fi

# Synchronize dock-bar, excluding its own Git metadata.
if [[ -d "$DOCKBAR_SOURCE" ]]; then
    mkdir -p "$DOCKBAR_TARGET"

    rsync -a --checksum --delete \
        --exclude='.git' \
        -- "$DOCKBAR_SOURCE/" "$DOCKBAR_TARGET/"

    ok "Dock-bar synchronized to local/share/dock-bar"
else
    warn "Dock-bar directory not found: $DOCKBAR_SOURCE"
fi

# Synchronize selected executables from ~/.local/bin.
# Dereference symlinks to store actual file contents.
mkdir -p "$LOCAL_BIN_TARGET"

for file in "${LOCAL_BIN_FILES[@]}"; do
    source="$LOCAL_BIN_SOURCE/$file"
    target="$LOCAL_BIN_TARGET/$file"

    if [[ -e "$source" ]]; then
        rsync -aL --checksum -- "$source" "$target"
        ok "Local binary: $file"
    else
        warn "File not found: $source"
    fi
done

# Synchronize configuration directories.
msg "Synchronizing configurations..."

for folder in "${CONFIG_FOLDERS[@]}"; do
    source="$HOME/.config/$folder"
    target="$CONFIG_DIR/$folder"

    if [[ -d "$source" ]]; then
        mkdir -p "$target"

        rsync -a --checksum --delete -- \
            "$source/" \
            "$target/"

        ok "Configuration: $folder"
    else
        warn "Configuration directory not found: $source"
    fi
done

# Synchronize individual configuration files.
for file in "${CONFIG_FILES[@]}"; do
    source="$HOME/.config/$file"
    target="$CONFIG_DIR/$file"

    if [[ -f "$source" ]]; then
        cp -fL -- "$source" "$target"
        ok "Configuration file: $file"
    else
        warn "Configuration file not found: $source"
    fi
done

# Check additional installers inside extras/.
for file in "${EXTRA_FILES[@]}"; do
    extra_file="$EXTRAS_DIR/$file"
    root_file="$REPO_DIR/$file"

    if [[ -f "$extra_file" ]]; then
        ok "Extra installer: $file"
    else
        warn "Extra installer not found: $extra_file"
    fi

    if [[ -e "$root_file" ]]; then
        warn "Legacy installer found in repository root: $file"
        warn "Expected location: extras/$file"
    fi
done

# Check package list.
PACKAGES="$REPO_DIR/packages.txt"

if [[ -f "$PACKAGES" ]]; then
    ok "Package list found"
else
    warn "Package list not found: $PACKAGES"
fi

# Stage only paths managed by this script.
managed_paths=(
    "configs"
    "Wallpapers"
    "extras"
    "local/share/dock-bar"
    "local/bin/dock-bar"
    "local/bin/hyprquickpaper"
    "local/bin/settings"
    "update-dotfiles.sh"
    "install.sh"
    "packages.txt"
)

existing_paths=()

for path in "${managed_paths[@]}"; do
    if [[ -e "$path" ]]; then
        existing_paths+=("$path")
    fi
done

if ((${#existing_paths[@]} > 0)); then
    git add -A -- "${existing_paths[@]}"
else
    warn "No managed paths found."
fi

# Stage deletion of legacy installer paths from the repository root.
# Git will detect the moves into extras/ when creating the commit.
for path in "${LEGACY_ROOT_FILES[@]}"; do
    if git ls-files --error-unmatch -- "$path" >/dev/null 2>&1; then
        git add -A -- "$path"
    fi
done

# Stage removal of the legacy dock-bar directory only if manually deleted.
# This script never deletes the legacy directory itself.
if [[ ! -e "$REPO_DIR/dock-bar" ]] \
    && git ls-files --error-unmatch -- "dock-bar" >/dev/null 2>&1; then
    git add -A -- "dock-bar"
fi

# Unstage oversized new dock-bar assets.
# Existing tracked files and wallpapers are unaffected.
max_bytes=$((MAX_NEW_DOCKBAR_ASSET_SIZE_MB * 1024 * 1024))

if [[ -d "$DOCKBAR_TARGET" ]]; then
    while IFS= read -r -d '' file; do
        [[ -f "$file" ]] || continue

        relpath="${file#"$REPO_DIR"/}"

        if ! git cat-file -e "HEAD:$relpath" 2>/dev/null; then
            size_bytes=$(stat -c '%s' -- "$file")

            if ((size_bytes > max_bytes)); then
                git reset -q -- "$relpath"

                warn "Skipping oversized new dock-bar asset: $relpath (${MAX_NEW_DOCKBAR_ASSET_SIZE_MB} MiB limit)"
            fi
        fi
    done < <(
        find "$DOCKBAR_TARGET" \
            -type f \
            -not -path '*/.git/*' \
            -print0
    )
fi

# Create a commit only when staged changes exist.
if git diff --cached --quiet; then
    warn "No changes to commit."
else
    msg "Changes to be committed:"
    git diff --cached --name-status

    echo

    git diff --cached --stat

    echo

    DATE=$(date '+%Y-%m-%d')
    TIME=$(date '+%H:%M:%S')

    # Count added and deleted lines.
    total_lines=$(
        git diff --cached --numstat |
            awk '{
                if ($1 != "-") add += $1;
                if ($2 != "-") del += $2;
            } END {
                print add + del
            }'
    )

    total_lines=${total_lines:-0}

    # Use a short commit message for small changes.
    # Use a timestamped message for larger changes.
    if ((total_lines <= 15)); then
        COMMIT_MESSAGE="update"
    else
        COMMIT_MESSAGE="update configs - $DATE $TIME"
    fi

    git commit -m "$COMMIT_MESSAGE"

    ok "Commit created: $COMMIT_MESSAGE"
fi

# Pull and push repository changes.
msg "Pulling latest changes from GitHub..."

if git pull --rebase --autostash origin main; then
    msg "Pushing changes to GitHub..."

    git push origin main || err "Push failed."
else
    err "Pull/rebase failed. Review the Git output above. Local changes were preserved where possible."
fi

ok "Synchronization completed successfully."
