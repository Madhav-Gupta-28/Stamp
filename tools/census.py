import json,os,sys,urllib.request,time,collections,subprocess
R=os.environ.get("XLAYER_RPC","https://rpc.xlayer.tech")
# Default to `latest`, so the census covers every processor that exists now -- including
# Stamp's own (section 3.19), whose interpreter prefix must match the other 436. Pass the block
# ARCHITECTURE.md pins (76251727) to reproduce section 3.3's numbers exactly.
BLK=hex(int(sys.argv[1])) if len(sys.argv)>1 else "latest"
OUT=os.path.dirname(os.path.abspath(__file__))
F="0x1f09daefa827f02cbb40967cc91b259763760761"
def rpc(m,p,tries=4):
    for _ in range(tries):
        try:
            req=urllib.request.Request(R,data=json.dumps({"jsonrpc":"2.0","id":1,"method":m,"params":p}).encode(),headers={"content-type": "application/json", "user-agent": "stamp-verify/1"})
            o=json.load(urllib.request.urlopen(req,timeout=40))
            if "result" in o: return o["result"]
        except Exception: time.sleep(0.4)
    return None
# Derived from the factory, not hard-coded: a census of a fixed 430 stops being a census of
# "every processor" the moment someone creates the 431st, and we just created one ourselves.
cnt=rpc("eth_call",[{"to":F,"data":"0xa94da8a7"},BLK])
if cnt is None: sys.exit("could not read cpuCount() -- refusing to census a guessed count")
N=int(cnt,16)
print("cpuCount at",BLK,"=",N)
procs=[]
for i in range(N):
    d="0x4bc7cbbd"+hex(i)[2:].rjust(64,'0')
    r=rpc("eth_call",[{"to":F,"data":d},BLK])
    if r is None: print("FAIL idx",i); continue
    procs.append((i,"0x"+r[-40:]))
print("resolved",len(procs),"/",N)
sizes=collections.Counter(); beacons=collections.Counter(); prefix=collections.Counter(); full=collections.Counter()
bad=[]
for i,a in procs:
    c=rpc("eth_getCode",[a,BLK])
    if not c or c=="0x": sizes["EMPTY"]+=1; bad.append((i,a,"empty")); continue
    b=bytes.fromhex(c[2:]); sizes[len(b)]+=1
    if len(b)>=56 and b[23]==0x7f: beacons["0x"+b[36:56].hex()]+=1
    else: beacons["NOT_BEACON_PROXY"]+=1; bad.append((i,a,"shape"))
    tl=int.from_bytes(b[-2:],'big'); p=b[:len(b)-tl-2]
    prefix[p.hex()]+=1
print("code sizes:",dict(sizes))
print("embedded beacons:",dict(beacons))
print("distinct executable prefixes:",len(prefix))
for k,v in prefix.items():
    h=subprocess.check_output(["cast","keccak","0x"+k]).decode().strip()
    print("  count",v,"len",len(k)//2,"keccak",h)
print("anomalies:",bad[:20])
json.dump([a for _,a in procs], open(os.path.join(OUT, "procs.json"), "w"))
