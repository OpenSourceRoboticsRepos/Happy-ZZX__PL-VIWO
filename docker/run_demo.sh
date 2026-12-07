#!/bin/bash
# Headless demo: PL-VIWO (viw) and the MINS baseline, both monocular camera + IMU + wheel (ICW), on the same
# KAIST urban bag, then RMSE ATE of each against the ground truth.
# Methods: viw    = PL-VIWO as released (ZUPT stub; camera updates are skipped after init, see CLAUDE.md)
#          viwfix = PL-VIWO with the early return before the camera update removed (/ws_fix overlay)
#          mins   = MINS baseline (same workspace, rpng/MINS e9ce7a0, its own kaist_C config)
# Env: BAG (default /data/urban26_sub.bag), GT (default /data/urban26.txt), OUT (default /data/out),
#      BAG_DURR (seconds to process, default -1 = whole bag), METHODS (default "viw mins"), MIN_POINTS (default 200)
set -u
source /catkin_ws/devel/setup.bash
BAG=${BAG:-/data/urban26_sub.bag}; GT=${GT:-/data/urban26.txt}; OUT=${OUT:-/data/out}
BAG_DURR=${BAG_DURR:--1}; VERBOSITY=${VERBOSITY:-2}; METHODS=${METHODS:-viw viwfix mins}; MIN_POINTS=${MIN_POINTS:-200}
mkdir -p $OUT
for f in $BAG $GT; do [ -f $f ] || { echo "[demo] missing $f (run docker/fetch_data.sh <data>)"; echo "[demo] RESULT: FAIL"; exit 1; }; done
export ROS_MASTER_URI=http://localhost:$((11300 + ${ROS_DOMAIN_ID:-394}))
roscore -p $((11300 + ${ROS_DOMAIN_ID:-394})) > $OUT/roscore.log 2>&1 &
RC=$!; sleep 4

mkcfg() {  # $1 = source config dir, $2 = name
  rm -rf /tmp/cfg_$2; cp -r $1 /tmp/cfg_$2; c=/tmp/cfg_$2
  # monocular (README: "set the camera number to 1"), no GPS, no LiDAR, no online intrinsic calibration (paper Sec. V)
  sed -i 's|^  max_n: 2|  max_n: 1|; s|use_stereo: true|use_stereo: false|; s|do_calib_int: true|do_calib_int: false|' $c/config_camera.yaml
  sed -i '0,/enabled:/s|enabled:.*|enabled: false|' $c/config_gps.yaml
  sed -i '0,/enabled:/s|enabled:.*|enabled: false|' $c/config_lidar.yaml
  sed -i "s|verbosity:.*|verbosity: $VERBOSITY|; s|save_trajectory:.*|save_trajectory: true|; s|path_trajectory:.*|path_trajectory: \"$OUT/$2.txt\"|; \
          s|save_timing:.*|save_timing: true|; s|path_timing:.*|path_timing: \"$OUT/$2.time\"|; s|save_state:.*|save_state: false|; \
          s|path_state:.*|path_state: \"$OUT/state_$2/\"|; s|path_bag:.*|path_bag: \"$BAG\"|; s|bag_durr:.*|bag_durr: $BAG_DURR|" $c/config_system.yaml
  echo $c/config.yaml
}

status=0
for m in $METHODS; do
  case $m in
    viw)    src=/catkin_ws/src/PL-VIWO/config/kaist/kaist_C; ws=/catkin_ws; pkg=viw ;;
    viwfix) src=/catkin_ws/src/PL-VIWO/config/kaist/kaist_C; ws=/ws_fix;    pkg=viw ;;
    mins)   src=/catkin_ws/src/MINS/mins/config/kaist/kaist_C; ws=/catkin_ws; pkg=mins ;;
  esac
  cfg=$(mkcfg $src $m); rm -f $OUT/$m.txt $OUT/$m.time
  echo "[demo] running $m on $(basename $BAG) (config $src, mono ICW)"
  t0=$(date +%s)
  ( source $ws/devel/setup.bash; timeout 3000 xvfb-run -a -s "-screen 0 1280x1024x24" rosrun $pkg bag $cfg ) > $OUT/$m.log 2>&1; rc=$?
  echo "[demo] $m exit $rc, wall $(( $(date +%s) - t0 )) s, $(wc -l < $OUT/$m.txt 2>/dev/null || echo 0) poses"
  grep -a "TIME\|Total\|ERROR\|what()\|Segmentation\|Abort" $OUT/$m.log | tail -n 3 | cut -c1-200 | sed "s/^/[$m] /"
done
kill $RC 2>/dev/null; wait $RC 2>/dev/null

python3 /opt/demo/ate.py --gt $GT --min-points $MIN_POINTS $(for m in $METHODS; do echo $m=$OUT/$m.txt; done)
status=$?
[ $status -eq 0 ] && echo "[demo] RESULT: PASS" || echo "[demo] RESULT: FAIL"
exit $status
