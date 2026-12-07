#!/usr/bin/env python3
"""RMSE ATE (position m, orientation deg) of MINS/PL-VIWO trajectories (t x y z qx qy qz qw ...) vs a TUM-style GT.
Alignment: 4-DOF position+yaw (as the upstream launch's live_align_trajectory 'posyaw') and full SE(3)."""
import argparse, sys
import numpy as np

def load(p):
    rows = []
    for line in open(p):
        s = line.split()
        if len(s) >= 8 and not line.startswith('#'):
            try: rows.append([float(v) for v in s[:8]])
            except ValueError: pass
    return np.array(rows)

def qmat(q):  # x y z w, Hamilton convention -> rotation matrix
    x, y, z, w = q / np.linalg.norm(q)
    return np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)],
                     [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)],
                     [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])

def align(pe, pg, yaw_only):
    me, mg = pe.mean(0), pg.mean(0)
    E, G = pe - me, pg - mg
    if yaw_only:
        a = np.sum(G[:, 1]*E[:, 0] - G[:, 0]*E[:, 1]); b = np.sum(G[:, 0]*E[:, 0] + G[:, 1]*E[:, 1])
        th = np.arctan2(a, b); c, s = np.cos(th), np.sin(th)
        R = np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])
    else:
        U, _, Vt = np.linalg.svd(G.T @ E); D = np.eye(3); D[2, 2] = np.sign(np.linalg.det(U @ Vt)); R = U @ D @ Vt
    return R, mg - R @ me

def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--gt', required=True); ap.add_argument('--min-points', type=int, default=200)
    ap.add_argument('est', nargs='+'); a = ap.parse_args()
    gt = load(a.gt); ok = True
    print('[ate] method      N    dur[s]  len[m]  posyaw_pos[m]  posyaw_ori[deg]  se3_pos[m]  se3_ori[deg]')
    for spec in a.est:
        name, path = spec.split('=', 1)
        try: est = load(path)
        except OSError: est = np.zeros((0, 8))
        if len(est) == 0:
            print('[ate] %-8s no trajectory' % name); ok = False; continue
        idx = np.clip(np.searchsorted(gt[:, 0], est[:, 0]), 1, len(gt)-1)
        idx = np.where(np.abs(gt[idx-1, 0]-est[:, 0]) < np.abs(gt[idx, 0]-est[:, 0]), idx-1, idx)
        m = np.abs(gt[idx, 0]-est[:, 0]) < 0.02
        e, g = est[m], gt[idx[m]]
        if len(e) < a.min_points:
            print('[ate] %-8s only %d associated poses' % (name, len(e))); ok = False; continue
        length = np.sum(np.linalg.norm(np.diff(g[:, 1:4], axis=0), axis=1))
        res = []
        for yaw in (True, False):
            R, t = align(e[:, 1:4], g[:, 1:4], yaw)
            dp = (e[:, 1:4] @ R.T + t) - g[:, 1:4]
            pos = np.sqrt(np.mean(np.sum(dp**2, 1)))
            ang = []
            for i in range(len(e)):
                Re = R @ qmat(e[i, 4:8])  # JPL q_GtoI coefficients == Hamilton q_ItoG coefficients
                Rg = qmat(g[i, 4:8])
                c = (np.trace(Rg.T @ Re) - 1) / 2
                ang.append(np.degrees(np.arccos(np.clip(c, -1, 1))))
            res += [pos, np.sqrt(np.mean(np.square(ang)))]
        print('[ate] %-8s %5d %8.1f %7.1f %12.3f %14.3f %13.3f %12.3f' % (name, len(e), e[-1, 0]-e[0, 0], length, *res))
        if not np.all(np.isfinite(res)) or res[0] > 0.1 * max(length, 1.0): ok = False
    sys.exit(0 if ok else 1)

if __name__ == '__main__':
    main()
