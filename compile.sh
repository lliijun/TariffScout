export CLANG_MODULE_CACHE_PATH="$PWD/.cache"
swiftc -module-cache-path "$PWD/.cache" -target arm64-apple-macosx14.0 "$@"
