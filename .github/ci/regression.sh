#!/bin/bash
set -euo pipefail

cd "$GITHUB_WORKSPACE"

tests=$(./run-tests.sh -l | awk -v n="$SHARDS" -v i="$SHARD" 'NR % n == i')

./run-tests.sh -c -h $tests 2>&1 | tee regression.log
