# Private copies of one app's checkout, for gate runs and clean installs that mustn't collide with
# other chats' edits or builds. Source it, then call:
#
#   copy_checkout APP_DIR COPY_DIR
#
# APP_DIR is the app's repository (or a worktree of it), with tools/ and Packages/ beside it.
# COPY_DIR (empty) gets the same layout: the app as a --shared clone (objects borrowed, nothing
# copied) at APP_DIR's HEAD with APP_DIR's working files laid over it as APFS clones, and
# tools/ and Packages/ cloned beside it as they are now. So the copy has the working tree's
# edits, untracked files, and ignored build inputs (Vendor/, Local.xcconfig, resolved packages),
# but no build output and no generated .xcodeproj. Its git is its own: a reset or checkout there
# never touches the real index, even when APP_DIR is a worktree (whose .git is only a pointer).
# Sets COPY_APP to the app's folder inside the copy.

copy_checkout() {
    local app_dir="$1" copy="$2" top common git_dir head name shared entry path
    top="$(git -C "$app_dir" rev-parse --show-toplevel)"
    [[ -z "$(git -C "$app_dir" rev-parse --show-prefix)" ]] || { echo "copy_checkout: $app_dir is not the top of the app's repository" >&2; return 1; }
    common="$(git -C "$app_dir" rev-parse --path-format=absolute --git-common-dir)"
    git_dir="$(git -C "$app_dir" rev-parse --path-format=absolute --git-dir)"
    head="$(git -C "$app_dir" rev-parse HEAD)"
    # The app's name is its main checkout's folder, also when APP_DIR is a worktree.
    if [[ "$git_dir" != "$common" && "$(basename "$common")" == .git ]]; then name="$(basename "$(dirname "$common")")"; else name="$(basename "$top")"; fi
    # tools/ and Packages/ sit beside the app; beside a worktree they are links to the real ones.
    shared="$(cd -P "$top/../tools" 2>/dev/null && cd .. && pwd -P)" || { echo "copy_checkout: no tools/ beside $top" >&2; return 1; }

    mkdir -p "$copy"
    git clone -q --shared --no-checkout --no-tags "$common" "$copy/$name"
    git -C "$copy/$name" checkout -q --detach "$head"
    COPY_APP="$copy/$name"
    # mise trusts the copy's mise.toml (its [env] section needs trust) from the start, where a fresh copy is untrusted
    # and one gate run failed with "Config files in .../mise.toml are not trusted" (2026-11-26). Both spellings,
    # since /tmp is /private/tmp.
    export MISE_TRUSTED_CONFIG_PATHS="$copy:$(cd "$copy" && pwd -P)${MISE_TRUSTED_CONFIG_PATHS:+:$MISE_TRUSTED_CONFIG_PATHS}"

    # The working tree on top: the app's files, then the shared folders.
    for entry in "$top"/* "$top"/.[!.]*; do
        [[ -e "$entry" ]] || continue
        case "$(basename "$entry")" in .git|build|build-*|*.xcodeproj|.DS_Store|dist) continue ;; esac
        /bin/cp -cR "$entry" "$COPY_APP/"
    done
    for entry in tools Packages; do
        [[ -d "$shared/$entry" ]] && /bin/cp -cR "$shared/$entry" "$copy/$entry"
    done
    # Files deleted in the working tree stay deleted in the copy.
    while IFS= read -r path; do
        [[ -n "$path" ]] && rm -f "$COPY_APP/$path"
    done < <(git -C "$top" ls-files --deleted)
    # Resolved packages, so nothing downloads again.
    for path in build/SourcePackages build-ios/SourcePackages build/iphone/SourcePackages; do
        if [[ -d "$top/$path" ]]; then mkdir -p "$COPY_APP/$(dirname "$path")"; /bin/cp -cR "$top/$path" "$COPY_APP/$path"; fi
    done
}
