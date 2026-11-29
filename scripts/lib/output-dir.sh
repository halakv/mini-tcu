# Sourced by scripts/build.sh and scripts/flash-sd.sh. Requires ROOT to be set.
# Sets OUT_REL (MTCU_OUTPUT, default "output") and OUT (absolute path), or
# exits 1 if MTCU_OUTPUT is not a non-empty relative path inside the repo.
OUT_REL="${MTCU_OUTPUT-output}"
case "/$OUT_REL/" in
    //*|*/../*|*/./*)
        echo "error: invalid MTCU_OUTPUT='$OUT_REL': must be a non-empty relative path inside the repo (no leading /, no '.' or '..' components)." >&2
        exit 1 ;;
esac
OUT="$ROOT/$OUT_REL"
