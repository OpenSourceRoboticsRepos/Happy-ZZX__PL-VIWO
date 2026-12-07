# CLAUDE.md

## What this is

PL-VIWO (IROS 2025, Zhang, Bai, Zhao, Ladosz): a lightweight point-line monocular visual-inertial-wheel odometry.
It is a filter-based (MSCKF-style) estimator built on top of MINS (rpng/MINS) and OpenVINS. On top of MINS it adds
fast line detection (OpenCV ximgproc FastLineDetector) and tracking, line classification / line-feature updates, a
motion-consistency check on point features, and a dynamic IMU-wheel initializer. Evaluated on the KAIST Complex Urban
dataset (urban18-39) against VINS-Mono, PL-VINS, VIW-Fusion and MINS (I,C,W).

## Layout

- `PL-VIWO/` - ROS 1 catkin package `viw` (library `viw_lib`, executable `bag` that reads a rosbag directly).
  - `src/run_bag.cpp` - entry point: `rosrun viw bag <config.yaml>` (bag path from `config_system.yaml: sys.path_bag`).
  - `src/core/SystemManager.*` - measurement dispatch (IMU propagation, camera/wheel/GPS updates).
  - `src/update/cam/TrackLSD.*`, `src/update/cam/linefeat/` - line detection, tracking, line feature database/helpers.
  - `src/update/cam/UpdaterCamera.*` - point + line MSCKF updates.
  - `src/init/Dynamic_Initializer.*`, `src/init/imu_wheel/` - initialization.
  - `config/kaist/kaist_C/` - KAIST configs (same as MINS' kaist_C except outputs). README: use 1 camera (mono).
  - `launch/rosbag.launch` - uses `$(find mins)/config/...`, i.e. needs the MINS package in the same workspace.
- `open_vins/` - modified OpenVINS `ov_core`/`ov_eval` (adds line undistortion, feature chi2 flags); it replaces
  `MINS/thirdparty/open_vins`.
- No tests, no sample data. The "Benchmark" code mentioned in the README was never released.

## Build (upstream instructions)

Ubuntu 20.04 + ROS Noetic, OpenCV 4.2 (+ contrib for ximgproc), Eigen 3.3, Ceres. Clone MINS into a catkin workspace,
replace `MINS/thirdparty/open_vins` by `open_vins/` from this repo, put `PL-VIWO/` next to it, `catkin build`.
MINS must be a ROS 1 era commit (master moved to ROS 2 / ROS-free builds); e9ce7a0 (May 2024) works.

## Run

`roslaunch viw rosbag.launch config:=kaist/kaist_C path_gt:=urban26.txt path_bag:=urban26.bag` (needs roscore,
reads the config from the MINS package), or directly `rosrun viw bag /path/to/config.yaml`.

## Known problems in the release

- `src/options/OptionsEstimator.cpp` includes `OptionsZupt.h` and `core/SystemManager.cpp` constructs `ZuptUpdater`,
  but the ZUPT code was never released (issue #2). The package does not compile as is.
- `SystemManager::feed_measurement_camera` returns before `up_cam->try_update()` whenever the filter is initialized
  (left-over of the unreleased ZUPT "stationary" check), so the released code never performs visual updates and
  behaves as IMU+wheel odometry with feature tracking only.
- `TrackLSD.cpp` calls `cv::imshow` unconditionally (needs an X display; use xvfb-run headless).
- All `bag` executables (MINS too) abort at exit with a class_loader `LibraryUnloadException` after the run; the
  trajectory file is complete by then.

## Docker (replication)

- `Dockerfile` (root): `ros:noetic-perception-focal` + opencv-contrib + ceres + xvfb; clones MINS @ e9ce7a0, swaps in
  this repo's `open_vins`, adds `PL-VIWO`; builds `mins` (baseline) and `viw` (as released, with the disabled ZUPT stub
  from `docker/zupt_stub/` force-included), plus a second `viw` in the overlay workspace `/ws_fix` where only the early
  return before the camera update is removed. `catkin build -p1 -j3`.
- `docker/fetch_data.sh <data>` - downloads KAIST urban26 ground truth and cuts a 220 s window (bag time 10-230 s) of
  `/imu/data_raw`, `/joint_states`, `/stereo/left/image_raw` (~1.6 GB) out of the 15 GB remote bag on the public HF
  mirror used by MINS CI, with HTTP range requests (`docker/kaist_subset.py`, reads the bag index at the end of the file;
  the kaist2bag files are written topic by topic, so a plain head of the file has no images).
- `docker/run_demo.sh` (default CMD) - roscore on port 11300+ROS_DOMAIN_ID, mono (1 camera) / no GPS / no LiDAR /
  no online intrinsic calibration copies of the kaist_C configs, runs `viw` (as released), `viwfix` (patched) and `mins`
  on the same bag under xvfb-run, then `docker/ate.py` computes RMSE ATE (pos+yaw and SE(3) alignment) vs ground
  truth and prints `[demo] RESULT: PASS|FAIL`. Env: `BAG`, `GT`, `OUT`, `BAG_DURR`, `METHODS`, `VERBOSITY`.
- `docker build -t osrr/happy-zzx__pl-viwo:demo . && docker/fetch_data.sh <data> &&
  docker run --rm --name osrr_plviwo --cpus=3 -e ROS_DOMAIN_ID=394 -v <data>:/data osrr/happy-zzx__pl-viwo:demo`
- CPU only; no GPU needed. ~4 min for the three runs on 3 cores.
