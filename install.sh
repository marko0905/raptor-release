#!/bin/sh
# Raptor installer (plan 018 step 6, D-117, D-118).
#
#   curl -fsSL https://raw.githubusercontent.com/marko0905/raptor-release/main/install.sh | sh
#
# What it does:
#   1. Finds the newest release of https://github.com/marko0905/raptor-release
#      (or the version in RAPTOR_VERSION, for example RAPTOR_VERSION=0.1.0).
#   2. Downloads raptor-aarch64-macos.zip, SHA256SUMS and SHA256SUMS.sig.
#   3. Checks the signature of SHA256SUMS with ssh-keygen and the Raptor release key below.
#      A bad or missing signature stops the install.
#   4. Checks the SHA-256 of the zip.
#   5. Unpacks Raptor.app and checks it: code signature (codesign), `raptor version` = the release.
#   6. Puts Raptor.app into /Applications (when you can write there) or ~/Applications
#      (or $RAPTOR_APP_DIR). An old Raptor.app is replaced only when the new one is complete.
#   7. Links the `raptor` command: $HOME/.local/bin/raptor (or $RAPTOR_INSTALL_DIR/raptor)
#      → Raptor.app/Contents/MacOS/raptor. `raptor update` then updates the app and the command.
#   8. When that dir is not on your PATH, adds it in ONE shell start file, chosen by your login shell:
#      zsh ${ZDOTDIR:-$HOME}/.zshrc; bash ~/.bash_profile (an existing ~/.bash_login or ~/.profile when
#      there is no ~/.bash_profile); fish ~/.config/fish/conf.d/raptor.fish; any other shell ~/.profile.
#      A line that is already in the file is not added again.
# No sudo. Models are not part of the release: the web UI or `hf download` gets them.
#
# Platform: macOS 14 or later on Apple silicon.
#
# Variables:
#   RAPTOR_VERSION          install this version (X.Y.Z) instead of the newest one
#   RAPTOR_APP_DIR          put Raptor.app into this dir instead of /Applications or ~/Applications
#   RAPTOR_INSTALL_DIR      put the `raptor` link into this dir instead of $HOME/.local/bin
#   RAPTOR_NO_MODIFY_PATH=1 change no shell start file; only print the PATH line to add by hand
#   RAPTOR_RELEASE_API      for tests only: the URL of the release list
#   RAPTOR_RELEASE_BASE     for tests only: the download base URL (<base>/vX.Y.Z/<file>)
#
# POSIX sh. All the work is in main(), which runs on the last line: a cut download runs nothing.

# The Raptor release public key (fingerprint SHA256:VjGuUF3UqKuUo4fPetfi2L9UfTZ4ULunHSKNgsDBJOk).
RAPTOR_RELEASE_KEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHWJEz3Op+hSoRw1cm8OG4p3SnodsDO4KgOWkX35PEa1 raptor-release'
RAPTOR_REPO='marko0905/raptor-release'
RAPTOR_SIG_NAMESPACE='raptor-release'
RAPTOR_ZIP='raptor-aarch64-macos.zip'
RAPTOR_MIN_MACOS=14

say() {
    printf 'raptor install: %s\n' "$*"
}

die() {
    printf 'raptor install: error: %s\n' "$*" >&2
    exit 1
}

has() {
    command -v "$1" >/dev/null 2>&1
}

# fetch URL FILE: download URL into FILE with curl. Returns non-zero on any failure.
fetch() {
    curl -fsSL --retry 2 --connect-timeout 15 -o "$2" "$1"
}

# check_platform: stop unless this is macOS 14+ on Apple silicon, with the tools the install needs.
check_platform() {
    [ "$(uname -s)" = "Darwin" ] || die "Raptor runs only on macOS (Apple silicon). This OS is $(uname -s)."
    cpu=$(uname -m)
    # A shell under Rosetta 2 on Apple silicon reports x86_64.
    if [ "$cpu" = "x86_64" ] && [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = "1" ]; then
        cpu=arm64
    fi
    [ "$cpu" = "arm64" ] || die "this Mac has an Intel CPU ($cpu). Raptor runs only on Apple silicon."
    macos=$(sw_vers -productVersion 2>/dev/null)
    major=${macos%%.*}
    case "$major" in
    '' | *[!0-9]*) die "cannot read the macOS version (sw_vers)." ;;
    esac
    [ "$major" -ge "$RAPTOR_MIN_MACOS" ] ||
        die "Raptor needs macOS $RAPTOR_MIN_MACOS or later. This Mac has macOS $macos."
    for cp_tool in curl ssh-keygen shasum ditto codesign; do
        has "$cp_tool" || die "$cp_tool is not on PATH. It is part of macOS; check your PATH."
    done
}

# check_signature DIR: check DIR/SHA256SUMS.sig against DIR/SHA256SUMS with the release key.
check_signature() {
    printf '%s namespaces="%s" %s\n' "$RAPTOR_SIG_NAMESPACE" "$RAPTOR_SIG_NAMESPACE" \
        "$RAPTOR_RELEASE_KEY" >"$1/allowed_signers"
    if ssh-keygen -Y verify -f "$1/allowed_signers" -I "$RAPTOR_SIG_NAMESPACE" -n "$RAPTOR_SIG_NAMESPACE" \
        -s "$1/SHA256SUMS.sig" <"$1/SHA256SUMS" >"$1/verify.out" 2>&1; then
        say "signature OK (Raptor release key)"
        return 0
    fi
    sed 's/^/  ssh-keygen: /' "$1/verify.out" >&2
    die "the signature of SHA256SUMS is not valid. The download was changed or is broken. Nothing was installed."
}

# app_dir_default: /Applications when this user can write it (admin users can), else ~/Applications.
app_dir_default() {
    if [ -d /Applications ] && [ -w /Applications ]; then
        echo /Applications
    else
        echo "$HOME/Applications"
    fi
}

# install_app NEW DIR: put the checked app NEW into DIR/Raptor.app. The new copy is complete before
# the old app moves away, and the old app comes back when the last rename fails.
install_app() {
    ia_dst=$2/Raptor.app
    ia_part=$2/.Raptor.app.install.$$
    ia_old=$2/.Raptor.app.old.$$
    mkdir -p "$2" || die "cannot make the dir $2."
    rm -rf "$ia_part"
    if ! ditto "$1" "$ia_part" 2>/dev/null; then
        rm -rf "$ia_part"
        die "cannot write into $2. Set RAPTOR_APP_DIR to a dir that you can write."
    fi
    if [ -e "$ia_dst" ] || [ -L "$ia_dst" ]; then
        mv "$ia_dst" "$ia_old" || {
            rm -rf "$ia_part"
            die "cannot move the old $ia_dst. Nothing was changed."
        }
    fi
    if ! mv "$ia_part" "$ia_dst"; then
        [ -e "$ia_old" ] && mv "$ia_old" "$ia_dst"
        rm -rf "$ia_part"
        die "cannot install $ia_dst. The old app was kept."
    fi
    rm -rf "$ia_old"
}

# link_cli APP DIR: DIR/raptor → APP/Contents/MacOS/raptor. An old file there is replaced.
link_cli() {
    lc_target=$1/Contents/MacOS/raptor
    mkdir -p "$2" || die "cannot make the dir $2."
    if [ -e "$2/raptor" ] && [ ! -L "$2/raptor" ]; then
        say "note: $2/raptor was a file (an older install); it is now a link to the app."
    fi
    lc_part=$2/.raptor.link.$$
    rm -f "$lc_part"
    ln -s "$lc_target" "$lc_part" && mv -f "$lc_part" "$2/raptor" || {
        rm -f "$lc_part"
        die "cannot make the link $2/raptor. Set RAPTOR_INSTALL_DIR to a dir that you can write."
    }
}

# path_hint DIR: the line to add by hand.
path_hint() {
    say "$1 is not on your PATH. Add this line to your shell start file (~/.zshrc or ~/.bash_profile):"
    printf '\n    export PATH="%s:$PATH"\n\n' "$1"
}

# start_file: the one shell start file for the PATH line, by the login shell $SHELL.
start_file() {
    case "${SHELL##*/}" in
    zsh) printf '%s/.zshrc\n' "${ZDOTDIR:-$HOME}" ;;
    bash)
        # Terminal starts bash as a login shell: it reads the first of these that exists.
        for sf_name in .bash_profile .bash_login .profile; do
            if [ -f "$HOME/$sf_name" ]; then
                printf '%s/%s\n' "$HOME" "$sf_name"
                return 0
            fi
        done
        printf '%s/.bash_profile\n' "$HOME"
        ;;
    fish) printf '%s/fish/conf.d/raptor.fish\n' "${XDG_CONFIG_HOME:-$HOME/.config}" ;;
    *) printf '%s/.profile\n' "$HOME" ;;
    esac
}

# add_to_path DIR: add DIR to PATH in the start file of the login shell. Never stops the install:
# when the file cannot be written, it prints the hint.
add_to_path() {
    ap_dir=$1
    case "${RAPTOR_NO_MODIFY_PATH:-0}" in
    "" | 0) ;;
    *)
        path_hint "$ap_dir"
        say "RAPTOR_NO_MODIFY_PATH is set: no shell start file was changed."
        return 0
        ;;
    esac
    # A dir with a quote, $, backslash or backquote cannot go safely into the line: the hint only.
    case "$ap_dir" in
    *[\"\\\`\$]*)
        path_hint "$ap_dir"
        return 0
        ;;
    esac
    # The line keeps $HOME as text, so it stays right when the home dir moves.
    case "$ap_dir" in
    "$HOME"/*) ap_expr="\$HOME/${ap_dir#"$HOME"/}" ;;
    *) ap_expr=$ap_dir ;;
    esac
    ap_file=$(start_file)
    case "$ap_file" in
    */fish/conf.d/*) ap_line="contains -- \"$ap_expr\" \$PATH; or set -gx PATH \"$ap_expr\" \$PATH" ;;
    *) ap_line="export PATH=\"$ap_expr:\$PATH\"" ;;
    esac
    case "$ap_file" in
    "$HOME"/*) ap_show="~/${ap_file#"$HOME"/}" ;;
    *) ap_show=$ap_file ;;
    esac

    if [ -f "$ap_file" ] && grep -qF -- "$ap_line" "$ap_file" 2>/dev/null; then
        say "$ap_show already adds $ap_dir to PATH. Open a new terminal to use raptor."
        return 0
    fi
    mkdir -p "${ap_file%/*}" 2>/dev/null
    if printf '\n# Added by the Raptor installer (set RAPTOR_NO_MODIFY_PATH=1 to skip this)\n%s\n' "$ap_line" \
        >>"$ap_file" 2>/dev/null; then
        say "added $ap_dir to PATH in $ap_show."
        say "Open a new terminal, or run this line to use raptor in this terminal now:"
        printf '\n    %s\n\n' "$ap_line"
    else
        say "cannot write $ap_show."
        path_hint "$ap_dir"
    fi
}

# register_app APP: tell Launch Services about the app (Spotlight, Finder "Open With"). Only for the
# standard Applications dirs; a failure changes nothing.
register_app() {
    case "$1" in
    /Applications/Raptor.app | "$HOME"/Applications/Raptor.app) ;;
    *) return 0 ;;
    esac
    ra_tool=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    [ -x "$ra_tool" ] && "$ra_tool" -f "$1" >/dev/null 2>&1
    return 0
}

main() {
    if [ "$(id -u)" = "0" ]; then
        die "do not run the installer as root. Run it as your own user; it needs no sudo."
    fi
    check_platform

    api=${RAPTOR_RELEASE_API:-https://api.github.com/repos/$RAPTOR_REPO/releases?per_page=10}
    base=${RAPTOR_RELEASE_BASE:-https://github.com/$RAPTOR_REPO/releases/download}
    app_dir=${RAPTOR_APP_DIR:-$(app_dir_default)}
    bin_dir=${RAPTOR_INSTALL_DIR:-$HOME/.local/bin}

    tmp=$(mktemp -d 2>/dev/null || mktemp -d -t raptor-install) || die "cannot make a temp dir."
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    if [ -n "${RAPTOR_VERSION:-}" ]; then
        version=${RAPTOR_VERSION#v}
    else
        fetch "$api" "$tmp/releases.json" ||
            die "cannot read the release list from GitHub ($api). Check the network. GitHub allows 60 requests per hour per address; RAPTOR_VERSION=X.Y.Z skips this step."
        # The list is newest first; take the first tag_name.
        version=$(tr ',' '\n' <"$tmp/releases.json" | grep '"tag_name"' | head -n 1 |
            sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"v\{0,1\}\([^"]*\)".*/\1/')
        [ -n "$version" ] || die "the release list has no release."
    fi
    if ! printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
        die "not a version number: '$version' (expected X.Y.Z)."
    fi

    url="$base/v$version"
    say "installing Raptor $version"

    fetch "$url/$RAPTOR_ZIP" "$tmp/$RAPTOR_ZIP" || die "cannot download $url/$RAPTOR_ZIP. Is $version a Raptor release?"
    fetch "$url/SHA256SUMS" "$tmp/SHA256SUMS" || die "cannot download $url/SHA256SUMS."
    fetch "$url/SHA256SUMS.sig" "$tmp/SHA256SUMS.sig" || die "cannot download $url/SHA256SUMS.sig."

    check_signature "$tmp"

    want=$(grep "  $RAPTOR_ZIP\$" "$tmp/SHA256SUMS" | head -n 1 | cut -d ' ' -f 1)
    [ -n "$want" ] || die "SHA256SUMS has no line for $RAPTOR_ZIP."
    got=$(shasum -a 256 "$tmp/$RAPTOR_ZIP" | cut -d ' ' -f 1)
    if [ "$got" != "$want" ]; then
        die "the SHA-256 of $RAPTOR_ZIP does not match SHA256SUMS. The download is broken or was changed. Nothing was installed."
    fi
    say "SHA-256 OK"

    mkdir -p "$tmp/x"
    ditto -x -k "$tmp/$RAPTOR_ZIP" "$tmp/x" 2>/dev/null || die "cannot unpack $RAPTOR_ZIP. Nothing was installed."
    new=$tmp/x/Raptor.app
    [ -x "$new/Contents/MacOS/raptor" ] || die "the zip has no Raptor.app. Nothing was installed."
    codesign --verify --strict "$new" >/dev/null 2>&1 ||
        die "the code signature of Raptor.app is not valid. Nothing was installed."
    line=$("$new/Contents/MacOS/raptor" version </dev/null 2>/dev/null) ||
        die "the downloaded app does not run on this Mac. Nothing was installed."
    case "$line" in
    "raptor $version ("*) ;;
    *) die "the downloaded app says '$line', not Raptor $version. Nothing was installed." ;;
    esac

    if pgrep -f "$app_dir/Raptor.app/Contents/MacOS/raptor" >/dev/null 2>&1; then
        say "note: Raptor is running. Quit it (menu bar: Quit Raptor) and start it again to use $version."
    fi
    install_app "$new" "$app_dir"
    register_app "$app_dir/Raptor.app"
    say "installed $app_dir/Raptor.app ($line)"

    link_cli "$app_dir/Raptor.app" "$bin_dir"
    say "linked $bin_dir/raptor → $app_dir/Raptor.app/Contents/MacOS/raptor"

    case ":$PATH:" in
    *":$bin_dir:"*)
        found=$(command -v raptor 2>/dev/null)
        if [ -n "$found" ] && [ "$found" != "$bin_dir/raptor" ]; then
            say "note: another raptor comes first on your PATH: $found"
        fi
        ;;
    *)
        add_to_path "$bin_dir"
        ;;
    esac
    say "start Raptor from Spotlight or $app_dir (menu bar icon), or run 'raptor serve' in a terminal."
    say "'raptor update' gets new versions."
}

main "$@"
