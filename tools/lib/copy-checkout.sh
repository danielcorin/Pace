# Private copies of one app's checkout, for gate runs and clean installs that mustn't collide with
# other chats' edits or builds. Source it, then call:
#
#   copy_checkout APP_DIR COPY_DIR
#
# COPY_DIR (empty) becomes a monorepo checkout of its own: a --shared clone (objects borrowed,
# nothing copied) at APP_DIR's HEAD, sparse to the app plus tools/ and Packages/, with APP_DIR's
# working files laid over it as APFS clones. So the copy has the working tree's edits, untracked
# files, and ignored build inputs (Vendor/, Local.xcconfig, resolved packages), but no build
# output and no generated .xcodeproj. Its git is its own: a reset or checkout there never touches
# the real index, even when APP_DIR is in a worktree (whose .git is only a pointer file).
# Sets COPY_APP to the app's folder inside the copy.

copy_checkout() {
    local app_dir="$1" copy="$2" top rel common head entry name path
    top="$(git -C "$app_dir" rev-parse --show-toplevel)"
    rel="$(git -C "$app_dir" rev-parse --show-prefix)"; rel="${rel%/}"
    [[ -n "$rel" ]] || { echo "copy_checkout: $app_dir is the repository's top, not an app folder" >&2; return 1; }
    common="$(git -C "$app_dir" rev-parse --path-format=absolute --git-common-dir)"
    head="$(git -C "$app_dir" rev-parse HEAD)"

    git clone -q --shared --no-checkout --no-tags "$common" "$copy"
    git -C "$copy" sparse-checkout set --cone "$rel" tools Packages .agents .claude
    git -C "$copy" checkout -q --detach "$head"
    COPY_APP="$copy/$rel"
    # mise trusts the copy's mise.toml (its [env] section needs trust) from the start, where a fresh copy is untrusted
    # and one gate run failed with "Config files in .../mise.toml are not trusted" (2026-11-26). Both spellings,
    # since /tmp is /private/tmp.
    export MISE_TRUSTED_CONFIG_PATHS="$copy:$(cd "$copy" && pwd -P)${MISE_TRUSTED_CONFIG_PATHS:+:$MISE_TRUSTED_CONFIG_PATHS}"

    # The working tree on top: the app's files, then the shared folders and the root's own files.
    for entry in "$app_dir"/* "$app_dir"/.[!.]*; do
        [[ -e "$entry" ]] || continue
        name="$(basename "$entry")"
        case "$name" in build|build-*|*.xcodeproj|.DS_Store|dist) continue ;; esac
        /bin/cp -cR "$entry" "$COPY_APP/"
    done
    for entry in "$top"/tools "$top"/Packages; do
        [[ -d "$entry" ]] && /bin/cp -cR "$entry" "$copy/"
    done
    for entry in "$top"/* "$top"/.[!.]*; do
        # A worktree's .git is a file pointing at the real repository; the copy keeps its own.
        [[ -f "$entry" && "$(basename "$entry")" != .git ]] && /bin/cp -c "$entry" "$copy/"
    done
    # Files deleted in the working tree stay deleted in the copy.
    while IFS= read -r path; do
        [[ -n "$path" ]] && rm -f "$copy/$path"
    done < <(git -C "$top" ls-files --deleted -- "$rel" tools Packages)
    # Resolved packages, so nothing downloads again.
    for path in build/SourcePackages build-ios/SourcePackages build/iphone/SourcePackages; do
        if [[ -d "$app_dir/$path" ]]; then mkdir -p "$COPY_APP/$(dirname "$path")"; /bin/cp -cR "$app_dir/$path" "$COPY_APP/$path"; fi
    done
}
