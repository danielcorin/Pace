# Shared helpers for the shared tools. Source it; it defines functions and sets:
#   MONOREPO_ROOT  the folder that holds tools/, Packages/, and the apps beside them
#   TOOLS_DIR      MONOREPO_ROOT/tools
# macapp_resolve_root sets APP_ROOT and APP_NAME and loads the app's app.conf.
#
# Each app folder is its own git repository; this folder's repository holds only tools/ and
# Packages/. An app's worktrees live in <App>-worktrees/<name>, where links named tools and
# Packages point back here, so ../tools and ../Packages resolve from a worktree as they do
# from the app.

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
MONOREPO_ROOT="$(cd "$TOOLS_DIR/.." && pwd -P)"

macapp_is_app_dir() {
    [[ -f "$1/project.yml" ]] || compgen -G "$1/*.xcodeproj" >/dev/null
}

# True when these tools sit beside the folder, as they do for an app and for a worktree of one.
macapp_beside_tools() {
    [[ "$(cd "$1/../tools" 2>/dev/null && pwd -P)" == "$TOOLS_DIR" ]]
}

# The app's name: its folder's, or for a worktree the folder of the checkout it belongs to.
macapp_name() {
    local common git_dir
    if common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
        && git_dir="$(git -C "$1" rev-parse --path-format=absolute --git-dir 2>/dev/null)" \
        && [[ "$git_dir" != "$common" && "$(basename "$common")" == .git ]]; then
        basename "$(dirname "$common")"
    else
        basename "$1"
    fi
}

# The app folder: MACAPP_ROOT when a wrapper sets it, else the folder beside these tools that
# holds the given directory, default $PWD.
macapp_resolve_root() {
    local dir
    if [[ -n "${MACAPP_ROOT:-}" ]]; then
        dir="$(cd "$MACAPP_ROOT" && pwd -P)" || { echo "error: MACAPP_ROOT $MACAPP_ROOT not found" >&2; return 1; }
    else
        dir="$(cd "${1:-$PWD}" && pwd -P)"
        while [[ "$dir" != "/" ]] && ! macapp_beside_tools "$dir"; do dir="$(dirname "$dir")"; done
        [[ "$dir" != "/" ]] || { echo "error: run this inside an app folder of $MONOREPO_ROOT" >&2; return 1; }
    fi
    macapp_is_app_dir "$dir" || { echo "error: $dir has no project.yml or .xcodeproj" >&2; return 1; }
    APP_ROOT="$dir"
    APP_NAME="$(macapp_name "$dir")"
    # app.conf is non-secret bash (KEY=value). Secrets never go in it.
    if [[ -f "$APP_ROOT/app.conf" ]]; then
        # shellcheck disable=SC1091
        source "$APP_ROOT/app.conf"
    fi
}

# The apps beside these tools, one per line.
macapp_list() {
    local d name
    for d in "$MONOREPO_ROOT"/*/; do
        d="${d%/}"
        name="$(basename "$d")"
        [[ "$name" == tools || "$name" == Packages || "$name" == docs || "$name" == *-worktrees ]] && continue
        macapp_is_app_dir "$d" && echo "$name"
    done
}
