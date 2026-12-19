copy_app() {
    cp -cR "$1" "$2" 2>/dev/null || { rm -rf "$2"; cp -R "$1" "$2"; }
}

restore_app() {
    CACHE_KEY=
    if [ -n "${HARNESS_APP_CACHE:-}" ] && [ -z "$2" ]; then
        CACHE_KEY="$HARNESS_APP_CACHE/${3:-$(basename "$1")}"
        if [ -d "$CACHE_KEY" ]; then
            mkdir -p "$(dirname "$1")"
            copy_app "$CACHE_KEY" "$1"
            echo "cached $1"
            exit 0
        fi
    fi
}

cache_app() {
    if [ -n "$CACHE_KEY" ] && [ ! -e "$CACHE_KEY" ]; then
        mkdir -p "$HARNESS_APP_CACHE"
        tmp=$(mktemp -d "$HARNESS_APP_CACHE/.app.XXXXXX")
        copy_app "$1" "$tmp/app"
        mv "$tmp/app" "$CACHE_KEY"
        rmdir "$tmp"
    fi
}
