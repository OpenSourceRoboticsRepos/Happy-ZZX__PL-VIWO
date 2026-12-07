# PL-VIWO (IROS 2025) -- point-line monocular visual-inertial-wheel odometry, built on MINS (ROS 1 Noetic).
#
# Build:
#   docker build -t osrr/happy-zzx__pl-viwo:demo .
# Data (KAIST Complex Urban urban26 ground truth + a 220 s window of IMU, wheel joint states and the left camera,
# ~1.6 GB, cut with HTTP range requests out of the 15 GB bag on the public HF mirror used by the MINS CI):
#   docker/fetch_data.sh <data>
# Demo (runs PL-VIWO as released, PL-VIWO with the camera-update fix, and the MINS baseline, all mono camera +
# IMU + wheel, on the same bag; prints RMSE ATE of each and a RESULT line):
#   docker run --rm --name osrr_plviwo --cpus=3 -e ROS_DOMAIN_ID=394 -v <data>:/data osrr/happy-zzx__pl-viwo:demo
#
# The workspace follows the upstream README: MINS (pinned to e9ce7a0, last ROS 1-only commit, May 2024) with its
# thirdparty/open_vins replaced by PL-VIWO's modified open_vins, plus the PL-VIWO package `viw`.
FROM ros:noetic-perception-focal

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      python3-catkin-tools git libopencv-contrib-dev libceres-dev libgoogle-glog-dev \
      ros-noetic-pcl-ros ros-noetic-image-transport ros-noetic-cv-bridge python3-numpy \
    && rm -rf /var/lib/apt/lists/*

ARG MINS_COMMIT=e9ce7a01f384b2c6d308fad8a25e410a45c395b8
RUN mkdir -p /catkin_ws/src && cd /catkin_ws/src \
    && git clone https://github.com/rpng/MINS MINS && cd MINS && git checkout ${MINS_COMMIT} \
    && rm -rf thirdparty/open_vins .git

# PL-VIWO: modified open_vins replaces MINS' copy; viw package next to MINS
COPY open_vins /catkin_ws/src/MINS/thirdparty/open_vins
COPY PL-VIWO /catkin_ws/src/PL-VIWO

RUN . /opt/ros/noetic/setup.sh && cd /catkin_ws \
    && catkin config --extend /opt/ros/noetic --cmake-args -DCMAKE_BUILD_TYPE=Release \
    && catkin build -p 1 -j 3 --no-status mins mins_eval ov_eval \
    && test -x /catkin_ws/devel/lib/mins/bag
# Upstream references OptionsZupt.h / ZuptUpdater but never released them (issue #2): force-include a disabled stub.
COPY docker/zupt_stub /opt/zupt_stub
RUN . /opt/ros/noetic/setup.sh && cd /catkin_ws && catkin build -p 1 -j 3 --no-status --no-deps viw \
      --cmake-args -DCMAKE_BUILD_TYPE=Release "-DCMAKE_CXX_FLAGS=-I/opt/zupt_stub -include /opt/zupt_stub/zupt_stub.h" \
    && test -x /catkin_ws/devel/lib/viw/bag

# Second, patched build of viw in an overlay workspace (/ws_fix): as released, SystemManager::feed_measurement_camera
# returns before the camera update whenever the filter is initialized (left-over of the unreleased ZUPT branch), so
# the as-released binary never performs visual (point/line) updates. The overlay removes that early return only.
RUN mkdir -p /ws_fix/src && cp -r /catkin_ws/src/PL-VIWO /ws_fix/src/ \
    && python3 -c "import re;p='/ws_fix/src/PL-VIWO/src/core/SystemManager.cpp';s=open(p).read();a='// First check if curret state is stationary\n  if (state->initialized){';assert s.count(a)==1;open(p,'w').write(s.replace(a,'// First check if curret state is stationary\n  if (false && state->initialized){ // replication fix: ZUPT not released'))" \
    && . /catkin_ws/devel/setup.sh && cd /ws_fix && catkin config --extend /catkin_ws/devel >/dev/null \
    && catkin build -p 1 -j 3 --no-status viw \
      --cmake-args -DCMAKE_BUILD_TYPE=Release "-DCMAKE_CXX_FLAGS=-I/opt/zupt_stub -include /opt/zupt_stub/zupt_stub.h" \
    && test -x /ws_fix/devel/lib/viw/bag

# viw calls cv::imshow() unconditionally in the line tracker (TrackLSD.cpp): run it under a virtual X display
RUN apt-get update && apt-get install -y --no-install-recommends xvfb xauth && rm -rf /var/lib/apt/lists/*

COPY docker/run_demo.sh docker/ate.py docker/kaist_subset.py /opt/demo/
RUN chmod +x /opt/demo/run_demo.sh
WORKDIR /catkin_ws
CMD ["/opt/demo/run_demo.sh"]
