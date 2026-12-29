#!/bin/bash
set -euo pipefail

cd "$GITHUB_WORKSPACE"

if [ -n "${SANITIZER_LOG_DIR:-}" ]; then
    mkdir -p "$SANITIZER_LOG_DIR"
    chmod 1777 "$SANITIZER_LOG_DIR"
fi

tests=$(./run-tests.sh -l | awk -v n="$SHARDS" -v i="$SHARD" 'NR % n == i')
[ -n "$tests" ] || exit 0

status=0
./run-tests.sh -c -h $tests 2>&1 | tee regression.log || status=$?

declare -A seen
for core in /*.core; do
    [ -e "$core" ] || continue
    program=$(gdb -batch -ex 'info proc' -c "$core" 2>/dev/null | sed -n "s/^exe = '\(.*\)'$/\1/p") || true
    if [ -z "$program" ] || [ ! -f "$program" ]; then
        exe=${core##*/}
        exe=${exe%-*.core}
        exe=${exe//!//}
        if [ -f "$exe" ]; then
            program=$exe
        fi
    fi
    key=${program:-$core}
    [ -z "${seen[$key]:-}" ] || continue
    seen[$key]=1
    echo "=== $core ($key)"
    if [ -n "$program" ] && [ -f "$program" ]; then
        gdb -batch -ex 'thread apply all bt' "$program" "$core" || true
    else
        gdb -batch -ex 'thread apply all bt' -c "$core" || true
    fi
done 2>&1 | tee -a regression.log

if compgen -G "/*.core" > /dev/null; then status=1; fi

if [ -n "${SANITIZER_LOG_DIR:-}" ] && [ -d "$SANITIZER_LOG_DIR" ]; then
    # Filter for actual sanitizer reports so files containing only libasan's
    # unconditional makecontext/swapcontext warning do not fail the shard.
    san_pattern='ERROR: (Address|Leak|Thread)Sanitizer|WARNING: ThreadSanitizer:|runtime error:|SUMMARY: .*Sanitizer:'
    san_logs=()
    while IFS= read -r -d '' f; do
        if grep -qE "$san_pattern" "$f"; then
            san_logs+=("$f")
        fi
    done < <(find "$SANITIZER_LOG_DIR" -maxdepth 1 -type f -print0 | sort -z)

    if [ ${#san_logs[@]} -gt 0 ]; then
        {
            echo "=== Sanitizer reports found: ${#san_logs[@]} file(s) with errors in $SANITIZER_LOG_DIR ==="
            echo "--- Unique summaries ---"
            grep -rhE 'SUMMARY: .*Sanitizer:|runtime error:' "${san_logs[@]}" \
                | sort | uniq -c | sort -rn | awk 'NR <= 40'
            echo ""
            shown=0
            for f in "${san_logs[@]}"; do
                echo "--- $f ---"
                head -n 80 "$f"
                shown=$((shown + 1))
                if [ "$shown" -ge 10 ]; then
                    echo "... (${#san_logs[@]} total sanitizer error log files; see uploaded artifact for all)"
                    break
                fi
            done
        } 2>&1 | tee -a regression.log
        status=1
    fi
fi

exit $status
