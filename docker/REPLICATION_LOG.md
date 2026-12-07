---
venue: IROS
year: 2025
repo: Happy-ZZX__PL-VIWO
url: https://github.com/Happy-ZZX/PL-VIWO
commit: 96115cb
paper: "PL-VIWO: A Lightweight and Robust Point-Line Monocular Visual Inertial Wheel Odometry"
languages: C++
ros: ROS 1 Noetic
upstream_docker: none
replication_files: CLAUDE.md, Dockerfile, docker/run_demo.sh, docker/ate.py, docker/fetch_data.sh, docker/kaist_subset.py, docker/zupt_stub/
base_image: ros:noetic-perception-focal
gpu_required: "no"
data: downloaded KAIST urban26 GT + 220 s window of IMU/wheel/left camera cut from the 15 GB bag (1.6 GB)
demo: PL-VIWO as released, PL-VIWO with camera-update fix and MINS baseline (mono+IMU+wheel) on the same KAIST urban26 window, RMSE ATE vs GT
run_command: docker build -t osrr/happy-zzx__pl-viwo:demo . && docker/fetch_data.sh <data> && docker run --rm --name osrr_plviwo --cpus=3 -e ROS_DOMAIN_ID=394 -v <data>:/data osrr/happy-zzx__pl-viwo:demo
result: partial
result_detail: "urban26 first 216 s / 1.33 km, pos-yaw ATE: PL-VIWO as released 40.6 m (no visual updates), PL-VIWO with 1-line fix 14.5 m / 2.7 deg, MINS ICW 24.5 m / 5.8 deg; full-sequence paper numbers not reproduced"
fixes: pinned MINS to ROS 1 commit e9ce7a0; stub for unreleased OptionsZupt/ZuptUpdater (force-included); xvfb-run for unconditional cv::imshow; patched overlay build removing early return that skips camera updates; range-request subset of KAIST bag (images at end of the topic-ordered bag)
image_size: 8.95 GB
build_minutes: 13
work_minutes: 50
date: "2026-12-07"
---

## Summary

PL-VIWO is a filter-based monocular visual-inertial-wheel odometry built on MINS / OpenVINS, adding fast line
features and point/line handling. The repository is released as a MINS add-on (package `viw` + modified `open_vins`),
with no Docker, no data and no tests. I built it with MINS pinned to its last ROS 1 commit in a Noetic image and ran it
headless on a 220 s window of KAIST Complex Urban urban26, next to the MINS (I,C,W) baseline on the same data.

The release does not compile as published: the ZUPT code it references was never released. With a disabled stub it
compiles and runs. But `SystemManager::feed_measurement_camera` returns before the camera update whenever the filter is
initialized, so the released binary never makes a visual update. On the test window it is the worst of the three
(40.6 m ATE). After a one-line fix that removes this early return (built as a separate overlay, `viwfix`), PL-VIWO
gets 14.5 m / 2.7 deg ATE over 1.33 km, against 24.5 m / 5.8 deg for MINS mono ICW with the same config. That
matches the paper's claim that PL-VIWO beats MINS (I,C,W). The paper's full-sequence numbers (urban26: 28.84 vs
34.87) could not be checked because the full bag is 15 GB. The result is `partial`: the code as released does not do
what the paper describes, and only part of one sequence was evaluated.

## Repository

- `PL-VIWO/`: catkin package `viw`, a fork of MINS' `mins` package. It adds `update/cam/TrackLSD.*` (OpenCV ximgproc
  FastLineDetector, line tracking and classification), `update/cam/linefeat/` (line feature DB, Plücker helpers), a
  point chi2/motion-consistency flag, and `init/Dynamic_Initializer`. It has the KAIST `kaist_C` config only. The
  LiDAR, VICON and simulation code is removed.
- `open_vins/`: modified `ov_core`/`ov_eval` (line undistortion, feature `Chi_test` flags). It replaces
  `MINS/thirdparty/open_vins`.
- The README says to run `roslaunch viw rosbag.launch config:=kaist/kaist_C ...` with 1 camera. The launch file reads
  configs from `$(find mins)`.
- The "benchmark" code for the baselines was announced but never released.
- Issues: #2 reports the missing `OptionsZupt.cpp` (author: ZUPT code not released). #3 reports that the dataset
  links have expired.

## Steps

1. Read the README, CMake and sources. The repo needs MINS. MINS master (2026) has moved to ROS 2 and ROS-free
   builds, so I pinned `rpng/MINS@e9ce7a0` (May 2024, last commit before the ROS 2 port). Its open_vins differs from
   PL-VIWO's only by additions.
2. Data: the KAIST dataset needs registration, and the MINS Google Drive links are dead (issue #3). The MINS CI
   (`.github/workflows/kaist.yml`) downloads the same kaist2bag rosbags from a public Hugging Face mirror
   (`gladiator7737/kaist-urban-dataset`). urban26.bag is 15.3 GB and the GT is 5 MB.
   - First try: download the first 2 GB and run `rosbag reindex`. This gave 326 s of data but **no camera topics**.
     kaist2bag writes the bag topic by topic, so the images are at the end of the file.
   - Fix: `docker/kaist_subset.py` reads the bag header and the 1.4 MB index at the end of the remote file with
     HTTP range requests. It then downloads only the chunks of `/imu/data_raw`, `/joint_states` and
     `/stereo/left/image_raw` inside a time window, and writes a new indexed bag (rosbag raw writes). Window
     10–230 s gives 1122 chunks and a 1.6 GB bag (22001 IMU, 21999 wheel, 2200 images).
3. Dockerfile (`ros:noetic-perception-focal`, plus `libopencv-contrib-dev` for ximgproc, `libceres-dev`, and
   catkin_tools). First build: MINS, libpointmatcher, libnabo, ov_core and mins all built. `viw` failed:
   `OptionsEstimator.cpp:7:10: fatal error: OptionsZupt.h: No such file or directory`. `SystemManager.cpp` also
   calls `make_shared<ZuptUpdater>` on a type that is declared but never defined.
   - Fix: `docker/zupt_stub/` contains `OptionsZupt` (`enabled=false`) and a `ZuptUpdater` that throws if constructed.
     It is force-included through `-DCMAKE_CXX_FLAGS=-I/opt/zupt_stub -include /opt/zupt_stub/zupt_stub.h`.
     `viw` then builds.
4. First run: `viw` aborted at once with `Gtk-WARNING: cannot open display`. `TrackLSD.cpp` calls `cv::imshow`
   unconditionally, so all methods now run under `xvfb-run`. All `bag` executables, MINS included, abort at exit with
   `class_loader::LibraryUnloadException` (compressed_depth_image_transport). This is harmless because the
   trajectory is already written.
5. Debug-verbosity check: as-released `viw` prints no `UpdaterCamera::try_update` line, against 145 for MINS in 15 s.
   In `feed_measurement_camera`, the code after `// First check if curret state is stationary` does
   `if (state->initialized) { ...; return; }` before `up_cam->try_update(...)`. This looks like a leftover of the
   unreleased ZUPT branch.
   - Fix: a second build of `viw` in an overlay workspace `/ws_fix` with only that condition disabled
     (`if (false && state->initialized)`). It then performs camera updates (145 `try_update` lines in 15 s, the same
     as MINS). It sometimes prints `[CAM0] Got NAN during check` (29 times in 15 s); those updates are skipped by the
     guard. The as-released build is kept in the demo for transparency.
6. Configs: the same `kaist_C` files are used for both PL-VIWO and MINS (they are identical apart from output
   paths), set to mono (`max_n: 1`, `use_stereo: false`, as the README says), GPS off, LiDAR off, and no online
   intrinsic calibration (paper Sec. V). Evaluation (`docker/ate.py`): nearest-timestamp association (<20 ms), RMSE
   ATE with 4-DOF pos+yaw alignment (as in the upstream `live_align_trajectory posyaw`) and with SE(3) alignment.
7. Two full runs of the demo gave identical numbers (deterministic).

## Result

`docker run ... osrr/happy-zzx__pl-viwo:demo` (host load average ~1.0–1.6 from other jobs, `--cpus=3`):

```
[demo] running viw on urban26_sub.bag (config /catkin_ws/src/PL-VIWO/config/kaist/kaist_C, mono ICW)
[demo] viw exit 134, wall 132 s, 2782 poses
[viw] Avg processing time(Curr Intr 3:20 Hz | Avg Intr 3:14 Hz): CAM: 46ms IMU: 0ms WHL: 0ms Total: 46ms / 69ms (1.5X)
[demo] running viwfix on urban26_sub.bag (config /catkin_ws/src/PL-VIWO/config/kaist/kaist_C, mono ICW)
[demo] viwfix exit 134, wall 53 s, 2839 poses
[viwfix] Avg processing time(Curr Intr 3:20 Hz | Avg Intr 3:14 Hz): CAM: 17ms IMU: 0ms WHL: 0ms Total: 17ms / 69ms (3.9X)
[demo] running mins on urban26_sub.bag (config /catkin_ws/src/MINS/mins/config/kaist/kaist_C, mono ICW)
[demo] mins exit 134, wall 28 s, 2831 poses
[mins] Avg processing time(Curr Intr 3:20 Hz | Avg Intr 3:14 Hz): CAM: 8ms IMU: 0ms WHL: 0ms Total: 9ms / 69ms (7.6X)
[ate] method      N    dur[s]  len[m]  posyaw_pos[m]  posyaw_ori[deg]  se3_pos[m]  se3_ori[deg]
[ate] viw       1994    216.3  1328.0       40.627         10.427        40.611       10.346
[ate] viwfix    1996    216.2  1327.6       14.539          2.725        13.059        1.845
[ate] mins      1997    216.2  1327.6       24.505          5.812        24.359        5.874
[demo] RESULT: PASS
```

(exit 134 is the class_loader abort at shutdown; the trajectories are complete.)

Comparison with paper Table II (urban26, full 4.0 km sequence, RMSE ATE; the table header says mm, but the values
read like metres): PL-VIWO 28.84 / 2.27 deg, MINS(I,C,W) 34.87, VINS-Mono 35.43 / 3.58, VIW-Fusion 23.86 / 3.31. On the
first 1.33 km window, the fixed PL-VIWO beats MINS by ~40% in position and ~2x in orientation, which matches the ranking
in the paper. Absolute values can't be compared because the window is a third of the sequence. The as-released code is
worse than MINS.

Timing: the paper reports PL-VIWO as lightweight (Table III, feature front end 15 ms vs 42 ms for PL-VINS). Here the
fixed PL-VIWO's camera step averages 17 ms per frame against 8 ms for MINS. This includes the unconditional `imshow`
calls rendered to Xvfb. The as-released binary spends 46 ms with no updates, probably because of the display windows
and growing feature/line databases. No PL-VINS / VINS-Mono / VIW-Fusion baselines were run: the authors' benchmark
versions were not released, and they would need separate builds and KAIST configs.

## How to reproduce

```
git clone -b osrr-replication https://github.com/OpenSourceRoboticsRepos/Happy-ZZX__PL-VIWO.git
cd Happy-ZZX__PL-VIWO
docker build -t osrr/happy-zzx__pl-viwo:demo .          # ~13 min with 3 jobs
docker/fetch_data.sh <data>                              # urban26.txt + urban26_sub.bag (1.6 GB, range requests)
docker run --rm --name osrr_plviwo --cpus=3 -e ROS_DOMAIN_ID=394 -v <data>:/data osrr/happy-zzx__pl-viwo:demo
```

Options: `-e METHODS="viwfix mins"`, `-e BAG_DURR=60` (seconds), `-e VERBOSITY=1` (shows per-update debug output).
Outputs (trajectories, timing, logs) go to `<data>/out/`. `docker/fetch_data.sh <data> 27 10 200` fetches another
sequence or window. Most bags on the mirror are one file, but urban28 and urban38 are split into parts, which
`kaist_subset.py` does not handle.

## Limitations / notes

- Only 216 s (1.33 km) of urban26 was evaluated, to keep the download under 2 GB. The paper evaluates 21 full sequences.
- The released code cannot reproduce the paper as is: the ZUPT module is missing, and camera updates are skipped after
  initialization. The `viwfix` result depends on my one-line interpretation of the intended control flow. With ZUPT
  unavailable, the fixed binary simply always updates.
- The data comes from a third-party Hugging Face mirror of the MINS kaist2bag rosbags (the one used by MINS CI), not
  from the authors.
- The SE(3) orientation metric is ill-conditioned on short, nearly straight runs. Pos+yaw is the primary metric.
- The image is large (8.95 GB) because the upstream CMake adds `-g3` and the build trees are kept.
- CPU only; the GPU was not used.
