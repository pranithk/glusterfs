#!/bin/bash

# Truncating a sharded file to a lower size can still grow its last shard,
# if that shard is shorter on disk than the new size.

. $(dirname $0)/../../include.rc
. $(dirname $0)/../../volume.rc

cleanup

TEST glusterd
TEST pidof glusterd
TEST $CLI volume create $V0 replica 3 $H0:$B0/${V0}{0,1,2}
TEST $CLI volume set $V0 features.shard on
TEST $CLI volume start $V0
TEST $GFS --volfile-id=$V0 --volfile-server=$H0 $M0

TEST dd if=/dev/urandom of=$M0/file bs=10 count=1
TEST truncate -s 10M $M0/file
TEST truncate -s 1M $M0/file
EXPECT "1048576" stat -c %s $M0/file
EXPECT "1048576" stat -c %s $B0/${V0}0/file

cleanup
