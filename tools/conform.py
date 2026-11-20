"""TAP-02 conformance check, run against X Layer (196) for the first time.
Reads netlists + circuitInfo from chain, decodes with the TAP-02 reference
implementation, and compares eval/step against the reference evaluator."""
import json,os,urllib.request,time,random,sys
sys.path.insert(0, __file__.rsplit("/",1)[0] + "/tap02")
import reference as ref

R=os.environ.get("XLAYER_RPC","https://rpc.xlayer.tech")
BLK=hex(int(sys.argv[1])) if len(sys.argv)>1 else hex(76251727)   # the block ARCHITECTURE.md pins
F="0x1f09daefa827f02cbb40967cc91b259763760761"
def rpc(m,p,t=5):
    for _ in range(t):
        try:
            req=urllib.request.Request(R,data=json.dumps({"jsonrpc":"2.0","id":1,"method":m,"params":p}).encode(),headers={"content-type": "application/json", "user-agent": "stamp-verify/1"})
            o=json.load(urllib.request.urlopen(req,timeout=60))
            if "result" in o: return o["result"]
            return ("ERR",o.get("error",{}).get("message"))
        except Exception as e: time.sleep(0.4)
    return None
def call(to,data):
    return rpc("eth_call",[{"to":to,"data":data},BLK])
def enc_u(x): return hex(x)[2:].rjust(64,'0')
def dec_bytes(hexstr):
    b=bytes.fromhex(hexstr[2:]); off=int.from_bytes(b[0:32],'big'); n=int.from_bytes(b[off:off+32],'big')
    return b[off+32:off+32+n]
def circuit_info(cpu,cid):
    r=call(cpu,"0x084d60f1"+enc_u(cid))
    if not r or isinstance(r,tuple): return None
    b=bytes.fromhex(r[2:])
    return tuple(int.from_bytes(b[i*32:(i+1)*32],'big') for i in range(4))
def netlist(cpu,cid):
    r=call(cpu,"0x3fc4be56"+enc_u(cid))
    if not r or isinstance(r,tuple): return None
    return dec_bytes(r)

cache={}
def resolve(cpu_bytes,cid):
    cpu="0x"+cpu_bytes.hex()
    k=(cpu,cid)
    if k in cache: return cache[k]
    info=circuit_info(cpu,cid)
    if info is None: cache[k]=None; return None
    nl=netlist(cpu,cid)
    c=ref.load(nl,info[0],info[1],resolve)
    cache[k]=c; return c

def step_onchain(cpu,cid,state_b,in_b):
    # step(uint256,bytes,bytes)
    def dyn(b):
        n=len(b); pad=(-n)%32
        return enc_u(n)+b.hex()+"00"*pad
    head=enc_u(cid)+enc_u(0x60)+enc_u(0x60+32+len(state_b)+((-len(state_b))%32))
    data="0xe8281a1a"+head+dyn(state_b)+dyn(in_b)
    r=call(cpu,data)
    if r is None or isinstance(r,tuple): return r
    b=bytes.fromhex(r[2:])
    o1=int.from_bytes(b[0:32],'big'); o2=int.from_bytes(b[32:64],'big')
    n1=int.from_bytes(b[o1:o1+32],'big'); v1=b[o1+32:o1+32+n1]
    n2=int.from_bytes(b[o2:o2+32],'big'); v2=b[o2+32:o2+32+n2]
    return v1,v2
def eval_onchain(cpu,cid,in_b):
    def dyn(b):
        n=len(b); pad=(-n)%32
        return enc_u(n)+b.hex()+"00"*pad
    data="0x934d06ea"+enc_u(cid)+enc_u(0x40)+dyn(in_b)
    r=call(cpu,data)
    if r is None or isinstance(r,tuple): return r
    return dec_bytes(r)

CPU="0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF"
nextid=int(call(CPU,"0x61b8ce8c"),16)
print("Cerebr nextId =",nextid)
random.seed(7)
rows=[]
ok_enc=ok_info=ok_eval=ok_step=0; n_eval=n_step=0
for cid in range(1,nextid):
    info=circuit_info(CPU,cid)
    if info is None: print(cid,"no circuit"); continue
    nIn,nOut,nState,nGates=info
    nl=netlist(CPU,cid)
    try:
        c=ref.load(nl,nIn,nOut,resolve)
    except Exception as e:
        print(cid,"DECODE FAIL",e); continue
    re_enc = ref.encode(c.elements)==nl
    info_match = (c.n_state==nState and c.n_gates==nGates)
    ok_enc+=re_enc; ok_info+=info_match
    nrec=len(c.elements); nref=sum(1 for e in c.elements if e.op==ref.REF)
    nnand=sum(1 for e in c.elements if e.op==ref.NAND); nlat=sum(1 for e in c.elements if e.op==ref.LATCH)
    # evaluate
    ev=st=""
    for _ in range(8):
        ins=[random.randint(0,1) for _ in range(nIn)]
        sts=[random.randint(0,1) for _ in range(c.n_state)]
        ns,outs=ref.beat(c,sts,ins)
        if nState==0:
            got=eval_onchain(CPU,cid,ref.pack(ins)); n_eval+=1
            if isinstance(got,bytes) and got==ref.pack(outs): ok_eval+=1
            else: ev="MISMATCH"
        else:
            got=step_onchain(CPU,cid,ref.pack(sts),ref.pack(ins)); n_step+=1
            if isinstance(got,tuple) and len(got)==2 and got[0]==ref.pack(ns) and got[1]==ref.pack(outs): ok_step+=1
            else: st="MISMATCH %r"%(got,)
    rows.append((cid,nIn,nOut,nState,nGates,len(nl),nrec,nnand,nlat,nref,re_enc,info_match,ev,st))
    print(f"#{cid:<3} nIn={nIn:<3} nOut={nOut:<2} nState={nState:<3} gateCount={nGates:<5} bytes={len(nl):<5} records={nrec:<4} NAND={nnand:<4} LATCH={nlat:<3} REF={nref:<4} reenc={re_enc} info={info_match} {ev}{st}")
print()
print(f"re-encode identical: {ok_enc}/{len(rows)}")
print(f"circuitInfo (nState,gateCount) matches decoded netlist: {ok_info}/{len(rows)}")
print(f"eval matches reference: {ok_eval}/{n_eval}")
print(f"step matches reference: {ok_step}/{n_step}")
json.dump(rows, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "conform.json"), "w"))
