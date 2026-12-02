# Shared helpers for the monorepo's tools. Source it; it defines functions and sets:
#   MONOREPO_ROOT  the checkout's top (this repo, or a worktree of it)
#   TOOLS_DIR      MONOREPO_ROOT/tools
# macapp_resolve_root sets APP_ROOT and APP_NAME and loads the app's app.conf.

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
MONOREPO_ROOT="$(cd "$TOOLS_DIR/.." && pwd -P)"

macapp_is_app_dir() {
    [[ -f "$1/project.yml" ]] || compgen -G "$1/*.xcodeproj" >/dev/null
}

# The app folder: MACAPP_ROOT when a wrapper sets it, else the app folder (a direct child of
# the monorepo root) that holds the given directory, default $PWD.
macapp_resolve_root() {
    local dir
    if [[ -n "${MACAPP_ROOT:-}" ]]; then
        dir="$(cd "$MACAPP_ROOT" && pwd -P)" || { echo "error: MACAPP_ROOT $MACAPP_ROOT not found" >&2; return 1; }
    else
        dir="$(cd "${1:-$PWD}" && pwd -P)"
        while [[ "$dir" != "/" && "$(dirname "$dir")" != "$MONOREPO_ROOT" ]]; do dir="$(dirname "$dir")"; done
        [[ "$(dirname "$dir")" == "$MONOREPO_ROOT" ]] || { echo "error: run this inside an app folder of $MONOREPO_ROOT" >&2; return 1; }
    fi
    macapp_is_app_dir "$dir" || { echo "error: $dir has no project.yml or .xcodeproj" >&2; return 1; }
    APP_ROOT="$dir"
    APP_NAME="$(basename "$dir")"
    # app.conf is non-secret bash (KEY=value). Secrets never go in it.
    if [[ -f "$APP_ROOT/app.conf" ]]; then
        # shellcheck disable=SC1091
        source "$APP_ROOT/app.conf"
    fi
}

# Apps in the monorepo, one per line.
macapp_list() {
    local d
    for d in "$MONOREPO_ROOT"/*/; do
        d="${d%/}"
        [[ "$(basename "$d")" == tools || "$(basename "$d")" == Packages ]] && continue
        macapp_is_app_dir "$d" && basename "$d"
    done
}
