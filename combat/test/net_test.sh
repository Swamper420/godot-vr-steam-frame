#!/usr/bin/env bash
# Two headless processes over ENet: proves exactly one machine applies each hit. net_test.sh [lag_ms]
cd "$(dirname "$0")/../.."; P=$((20000 + RANDOM % 20000)); O=$(mktemp -d); L=${1:-60}
T=60 tools/run.sh --headless --scene res://combat/test/net_test.tscn -- --server "--set=net/port:$P;net/discoverable:false" > $O/h 2>&1 &
sleep 1.5
T=60 tools/run.sh --headless --scene res://combat/test/net_test.tscn -- --port=$P --lag=$L > $O/c 2>&1; wait
grep -h "ERROR\|error:" $O/h $O/c | head
python3 -I - $O/h $O/c <<'P'
import json,sys
def load(f):
    l=[x for x in open(f) if x.startswith("NET {")]
    if not l: print(open(f).read()[-3000:]); sys.exit("no result from "+f)
    return json.loads(l[0][4:])["out"]
h,c=load(sys.argv[1]),load(sys.argv[2]); bad=0
def ck(ok,s):
    global bad; bad+=not ok; print(("ok   " if ok else "FAIL ")+s)
def far(a,b):
    m=0
    for x in a:            # a boulder has two impacts under one id: compare with the closest
        l=[sum((p-q)**2 for p,q in zip(x[2:],y[2:]))**.5 for y in b if y[0]==x[0]]
        m=max(m,min(l) if l else 1e9)
    return m
ck(c["direct"]["my_damage"]==96 and c["direct"]["my_calls"]==8, f'defender took 8 x 12 = {c["direct"]["my_damage"]} from {c["direct"]["my_calls"]} dispatches')
ck(h["direct"]["proxy_calls"]==0, f'thrower never dispatched to the remote proxy ({h["direct"]["proxy_calls"]})')
ck(len(h["direct"]["impacts"])==8 and len(c["direct"]["impacts"])==8, f'each side drew every hit once ({len(h["direct"]["impacts"])}, {len(c["direct"]["impacts"])}), apart by {far(h["direct"]["impacts"],c["direct"]["impacts"]):.3f} m')
ck(len(h["miss_wall"]["impacts"])==len(c["miss_wall"]["impacts"]) and far(h["miss_wall"]["impacts"],c["miss_wall"]["impacts"])<.02, f'static hits agree within {far(h["miss_wall"]["impacts"],c["miss_wall"]["impacts"]):.3f} m, {len(h["miss_wall"]["impacts"])} impacts')
ck(h["bomb"]["proxy_calls"]==0 and c["bomb"]["proxy_calls"]==0 and c["bomb"]["my_calls"]==1, f'bomb: client applied {c["bomb"]["my_damage"]} once; proxies untouched')
ck(c["snowman"]["man"]==12 and h["snowman"]["man"]==0, f'snowman hit counted by its thrower only (client {c["snowman"]["man"]}, host {h["snowman"]["man"]})')
ck(c["disagree"]["my_calls"]==0 and h["disagree"]["proxy_calls"]==0, 'dodged on the defender\'s machine: nobody is hurt')
ck(c["deflect"]["my_calls"]==1 and h["deflect"]["my_calls"]==1 and h["deflect"]["my_damage"]==12 and c["deflect"]["proxy_calls"]==0, f'deflected ball hit the thrower on his own machine ({h["deflect"]["my_damage"]})')
ck(len(h["cluster"]["impacts"])==6 and len(c["cluster"]["impacts"])==6 and far(h["cluster"]["impacts"],c["cluster"]["impacts"])<.02, f'cluster: 6 children land within {far(h["cluster"]["impacts"],c["cluster"]["impacts"]):.3f} m of each other')
ck(all(v["alive"]==0 for k in (h,c) for v in k.values()), 'no ball left hanging on either side')
print("RESULT","PASS" if not bad else f"FAIL {bad}"); sys.exit(bad>0)
P
