#!/usr/bin/env python3
"""Cut a small time window of selected topics out of a large remote ROS 1 bag using HTTP range requests.

The KAIST urban bags (kaist2bag) are written topic after topic, so the first N bytes of the file contain no camera
images.  This script reads the bag header and the index at the end of the file, picks only the chunks of the
wanted topics that overlap [start+skip, start+skip+duration], downloads those byte ranges, and writes a new,
indexed bag with the rosbag Python API (raw writes, no message classes needed).

usage: kaist_subset.py URL OUT.bag --skip S --duration D [--topics t1,t2,...] [--info]
"""
import argparse, struct, sys, time, urllib.request

def get(url, a, b, tries=6):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={'Range': 'bytes=%d-%d' % (a, b - 1), 'User-Agent': 'osrr-replication'})
            d = urllib.request.urlopen(req, timeout=120).read()
            if len(d) == b - a:
                return d
            print('short read %d/%d, retry' % (len(d), b - a), file=sys.stderr)
        except Exception as e:  # network hiccup
            print('range %d-%d failed (%s), retry %d' % (a, b, e, i + 1), file=sys.stderr)
        time.sleep(5 * (i + 1))
    raise RuntimeError('could not fetch %s [%d,%d)' % (url, a, b))

def size(url):
    req = urllib.request.Request(url, method='HEAD', headers={'User-Agent': 'osrr-replication'})
    return int(urllib.request.urlopen(req, timeout=60).headers['Content-Length'])

def fields(h):
    out, i = {}, 0
    while i < len(h):
        n, = struct.unpack_from('<I', h, i); i += 4
        k, v = h[i:i + n].split(b'=', 1); out[k.decode()] = v; i += n
    return out

def records(buf, pos=0, end=None):
    end = len(buf) if end is None else end
    while pos + 4 <= end:
        hl, = struct.unpack_from('<I', buf, pos)
        if pos + 4 + hl + 4 > end:
            return
        h = fields(buf[pos + 4:pos + 4 + hl])
        dl, = struct.unpack_from('<I', buf, pos + 4 + hl)
        d0 = pos + 8 + hl
        if d0 + dl > end:
            return
        yield h, buf[d0:d0 + dl]
        pos = d0 + dl

def t64(b):
    s, ns = struct.unpack('<II', b)
    return s + ns * 1e-9

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('url'); ap.add_argument('out')
    ap.add_argument('--skip', type=float, default=0.0); ap.add_argument('--duration', type=float, default=120.0)
    ap.add_argument('--topics', default='/imu/data_raw,/joint_states,/stereo/left/image_raw')
    ap.add_argument('--info', action='store_true')
    a = ap.parse_args()
    want = set(a.topics.split(','))
    total = size(a.url)
    head = get(a.url, 0, 8192)
    assert head[:13] == b'#ROSBAG V2.0\n', 'not a ROS bag v2'
    bh, _ = next(records(head, 13))
    index_pos, = struct.unpack('<Q', bh['index_pos'])
    print('[subset] bag %.2f GB, index at %d (%.1f MB)' % (total / 1e9, index_pos, (total - index_pos) / 1e6))
    idx = get(a.url, index_pos, total)
    conns, chunks = {}, []
    for h, d in records(idx):
        op = h['op'][0]
        if op == 7:
            c = fields(d); cid, = struct.unpack('<I', h['conn'])
            conns[cid] = dict(topic=h['topic'].decode(), type=c['type'].decode(), md5=c['md5sum'].decode(),
                              defn=c.get('message_definition', b'').decode())
        elif op == 6:
            pos, = struct.unpack('<Q', h['chunk_pos'])
            cc = [struct.unpack_from('<II', d, 8 * i) for i in range(len(d) // 8)]
            chunks.append(dict(pos=pos, t0=t64(h['start_time']), t1=t64(h['end_time']), conns=dict(cc)))
    chunks.sort(key=lambda c: c['pos'])
    for i, c in enumerate(chunks):
        c['end'] = chunks[i + 1]['pos'] if i + 1 < len(chunks) else index_pos
    tb = min(c['t0'] for c in chunks); te = max(c['t1'] for c in chunks)
    print('[subset] %d connections, %d chunks, %.1f s (%.3f .. %.3f)' % (len(conns), len(chunks), te - tb, tb, te))
    if a.info:
        for cid, c in sorted(conns.items()):
            n = sum(ch['conns'].get(cid, 0) for ch in chunks)
            b = sum(ch['end'] - ch['pos'] for ch in chunks if cid in ch['conns'])
            print('  %-28s %-28s %8d msgs %8.1f MB' % (c['topic'], c['type'], n, b / 1e6))
        return
    w0, w1 = tb + a.skip, tb + a.skip + a.duration
    sel_ids = {cid for cid, c in conns.items() if c['topic'] in want}
    sel = [c for c in chunks if set(c['conns']) & sel_ids and c['t1'] >= w0 and c['t0'] <= w1]
    nbytes = sum(c['end'] - c['pos'] for c in sel)
    print('[subset] window [%.1f, %.1f] s: %d chunks, %.1f MB to download' % (a.skip, a.skip + a.duration, len(sel), nbytes / 1e6))

    import rosbag, rospy
    pytypes = {cid: type('Raw%d' % cid, (object,), dict(_type=conns[cid]['type'], _md5sum=conns[cid]['md5'],
                                                       _full_text=conns[cid]['defn'])) for cid in sel_ids}
    msgs = []
    for k, c in enumerate(sel):
        buf = get(a.url, c['pos'], c['end'])
        h, data = next(records(buf))
        assert h['op'][0] == 5 and h['compression'] == b'none', 'only uncompressed chunks are supported'
        for mh, md in records(data):
            if mh['op'][0] != 2:
                continue
            cid, = struct.unpack('<I', mh['conn'])
            t = t64(mh['time'])
            if cid in sel_ids and w0 <= t <= w1:
                msgs.append((t, mh['time'], cid, md))
        if k % 50 == 0:
            print('[subset] %d/%d chunks' % (k + 1, len(sel)), flush=True)
    msgs.sort(key=lambda m: m[0])
    with rosbag.Bag(a.out, 'w') as ob:
        for t, tb_, cid, md in msgs:
            s, ns = struct.unpack('<II', tb_)
            c = conns[cid]
            ob.write(c['topic'], (c['type'], md, c['md5'], pytypes[cid]), rospy.Time(s, ns), raw=True)
    counts = {}
    for m in msgs:
        counts[conns[m[2]]['topic']] = counts.get(conns[m[2]]['topic'], 0) + 1
    print('[subset] wrote %s: %s' % (a.out, ', '.join('%s=%d' % kv for kv in sorted(counts.items()))))

if __name__ == '__main__':
    main()
