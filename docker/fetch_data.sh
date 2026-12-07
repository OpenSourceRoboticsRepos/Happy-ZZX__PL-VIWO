#!/bin/bash
# Fetch a small KAIST Complex Urban sample from the public Hugging Face mirror used by the MINS CI
# (rosbags converted with kaist2bag, as distributed by the MINS authors; full urban26.bag = 15.3 GB):
#   <data>/urban26.txt      ground truth (5 MB)
#   <data>/urban26_sub.bag  only /imu/data_raw, /joint_states, /stereo/left/image_raw for 220 s (bag time 10..230 s),
#                           ~1.6 GB, cut out of the remote bag with HTTP range requests (docker/kaist_subset.py).
# Usage: docker/fetch_data.sh <data_dir> [seq=26] [skip_s=10] [duration_s=220]   (needs the demo image built)
set -e
D=${1:?usage: fetch_data.sh <data_dir> [seq] [skip] [duration]}; SEQ=${2:-26}; SKIP=${3:-10}; DUR=${4:-220}
IMG=${IMG:-osrr/happy-zzx__pl-viwo:demo}
base=https://huggingface.co/datasets/gladiator7737/kaist-urban-dataset/resolve/main/urban$SEQ
mkdir -p $D; D=$(readlink -f $D)
[ -s $D/urban$SEQ.txt ] || curl -sSfL -o $D/urban$SEQ.txt $base.txt
[ -s $D/urban${SEQ}_sub.bag ] || docker run --rm --cpus=1 --user $(id -u):$(id -g) -v $D:/data $IMG bash -c \
  "source /opt/ros/noetic/setup.bash && python3 /opt/demo/kaist_subset.py $base.bag /data/urban${SEQ}_sub.bag --skip $SKIP --duration $DUR \
   && rosbag info /data/urban${SEQ}_sub.bag"
ls -la $D
