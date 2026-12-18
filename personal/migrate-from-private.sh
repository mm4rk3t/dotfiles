#!/usr/bin/env bash
# One-time sync for a machine set up before 2026-12-18, when:
#   - dotfiles-private was merged into ~/dotfiles/personal (and archived), and
#   - the history of ~/dotfiles and of several ~/personal repos was rewritten
#     on GitHub (personal emails replaced by the noreply address), so a plain
#     `git pull` fails with "divergent branches".
#
# Run it from the new main without pulling first (the old local main may not
# have this file):
#
#   git -C ~/dotfiles fetch origin
#   bash <(git -C ~/dotfiles show origin/main:personal/migrate-from-private.sh)            # do it
#   bash <(git -C ~/dotfiles show origin/main:personal/migrate-from-private.sh) --dry-run  # only show
#
# Other arguments go to install.sh (e.g. --no-packages, which also skips the
# T3 Code download).
#
# It never throws work away: a repo is reset to GitHub only when it has no
# uncommitted changes and its current content already exists somewhere in the
# GitHub history. Anything else is reported and left alone. Safe to re-run.
set -euo pipefail

if [[ $EUID -eq 0 ]]; then
    echo "Run it as your user, not root." >&2
    exit 1
fi

DOTFILES="$HOME/dotfiles"
PRIVATE="$HOME/personal/config/dotfiles-private"
PRIVATE_PACKAGES=(claude codewhale autostart applications i3 polybar bin newsboat zsh)
export PATH="$HOME/.local/bin:$PATH"

DRY_RUN=0
INSTALL_ARGS=()
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        *) INSTALL_ARGS+=("$arg") ;;
    esac
done

log() { printf '\033[1;35m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*"; }
run() {
    if (( DRY_RUN )); then echo "   would run: $*"; else "$@"; fi
}

# True when the checkout has no uncommitted changes to tracked files.
is_clean() { [[ -z "$(git -C "$1" status --porcelain --untracked-files=no)" ]]; }

# True when the content (tree) of HEAD, or of every local branch with --all,
# also appears somewhere in the history of $2. Then resetting HEAD (or deleting
# the clone) loses nothing that was committed, even if the hashes differ.
content_on_remote() {
    local repo=$1 ref=$2 trees branch branches=(HEAD)
    [[ "${3:-}" == --all ]] &&
        mapfile -t branches < <(git -C "$repo" for-each-ref --format='%(refname:short)' refs/heads)
    trees="$(git -C "$repo" log --format=%T "$ref")"
    for branch in "${branches[@]}"; do
        grep -qx "$(git -C "$repo" rev-parse "$branch^{tree}")" <<<"$trees" || {
            warn "$repo: $branch has content that is not on $ref"
            return 1
        }
    done
}

# 1. ~/dotfiles onto the rewritten main
sync_dotfiles() {
    log "Syncing ~/dotfiles with origin/main"
    git -C "$DOTFILES" fetch -q --prune origin
    if [[ "$(git -C "$DOTFILES" rev-parse HEAD)" == "$(git -C "$DOTFILES" rev-parse origin/main)" ]]; then
        echo "   already up to date"
        return
    fi
    if ! is_clean "$DOTFILES"; then
        warn "~/dotfiles has uncommitted changes. Commit or stash them, then re-run."
        exit 1
    fi
    if ! content_on_remote "$DOTFILES" origin/main; then
        warn "Push or save that work first (e.g. on a branch on GitHub), then re-run."
        exit 1
    fi
    [[ "$(git -C "$DOTFILES" branch --show-current)" == main ]] || run git -C "$DOTFILES" switch -q main
    run git -C "$DOTFILES" reset -q --keep origin/main
}

# 2. Drop the symlinks that point into the old private clone
unstow_private() {
    [[ -d "$PRIVATE" ]] || return 0
    log "Removing the links into $PRIVATE"
    local pkg
    for pkg in "${PRIVATE_PACKAGES[@]}"; do
        [[ -d "$PRIVATE/$pkg" ]] && run stow -D --no-folding -d "$PRIVATE" -t "$HOME" "$pkg"
    done
    return 0
}

# 3. Reuse a T3 Code AppImage downloaded by hand instead of fetching it again
adopt_t3code() {
    local target="$HOME/Applications/T3-Code.AppImage" found
    [[ -e "$target" ]] && return 0
    found="$(find "$HOME/Software" "$HOME/Downloads" "$HOME/Applications" -maxdepth 1 \
        -iname 'T3-Code*.AppImage' 2>/dev/null | head -1 || true)"
    [[ -n "$found" ]] || return 0
    log "Moving $found to $target"
    run mkdir -p "$HOME/Applications"
    run mv "$found" "$target"
    run chmod +x "$target"
}

# 4. Desktop + personal layer, from the synced repo
run_installer() {
    log "Running install.sh --personal ${INSTALL_ARGS[*]}"
    run "$DOTFILES/install.sh" --personal "${INSTALL_ARGS[@]}" || {
        warn "install.sh failed. Fix the error and run: ~/dotfiles/install.sh --personal"
        exit 1
    }
}

# 5. Delete the old private clone if everything in it is on GitHub
remove_private() {
    [[ -d "$PRIVATE/.git" ]] || return 0
    log "Checking $PRIVATE before deleting it"
    git -C "$PRIVATE" fetch -q origin || { warn "Cannot reach dotfiles-private on GitHub, keeping $PRIVATE"; return 0; }
    local stashes
    stashes="$(git -C "$PRIVATE" stash list | wc -l)"
    if ! is_clean "$PRIVATE" || (( stashes > 0 )) || ! content_on_remote "$PRIVATE" origin/main --all; then
        warn "Keeping $PRIVATE: it has changes, stashes or commits that are not on GitHub."
        return 0
    fi
    run rm -rf "$PRIVATE"
    run rmdir "$HOME/personal/config" 2>/dev/null || true
}

# 6. ~/personal repos whose GitHub history was rewritten
fix_personal_repos() {
    log "Checking ~/personal repos for rewritten history"
    local g dir name upstream
    for g in "$HOME"/personal/*/*/.git; do
        [[ -d "$g" ]] || continue
        dir="${g%/.git}"
        name="${dir#"$HOME"/personal/}"
        upstream="$(git -C "$dir" rev-parse -q --abbrev-ref '@{u}' 2>/dev/null)" || continue
        git -C "$dir" fetch -q origin 2>/dev/null || { warn "$name: fetch failed, skipped"; continue; }
        # Nothing to do when upstream is already in our history (up to date or ahead)
        git -C "$dir" merge-base --is-ancestor "$upstream" HEAD && continue
        # Plain fast-forward: sync-repos handles it
        git -C "$dir" merge-base --is-ancestor HEAD "$upstream" && continue
        if is_clean "$dir" && content_on_remote "$dir" "$upstream"; then
            echo "   reset $name to $upstream"
            run git -C "$dir" reset -q --keep "$upstream"
        else
            warn "$name: diverged and has local work, left alone"
        fi
    done
    if command -v sync-repos >/dev/null; then
        run sync-repos
    fi
}

check_links() {
    log "Looking for broken links into the dotfiles"
    local broken
    broken="$(find "$HOME" -xdev -maxdepth 6 -xtype l -lname '*dotfiles*' 2>/dev/null || true)"
    if [[ -n "$broken" ]]; then
        warn "Broken links (safe to delete if nothing uses them):"
        echo "$broken"
    else
        echo "   none"
    fi
}

(( DRY_RUN )) && log "Dry run: nothing is changed"
sync_dotfiles
unstow_private
adopt_t3code
run_installer
remove_private
fix_personal_repos
check_links
log "Done. Reload i3 (\$mod+Shift+r) or log out and back in."
