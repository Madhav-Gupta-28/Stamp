import json, sys

LIMIT_RUNTIME = 24_576  # EIP-170
LIMIT_INITCODE = 49_152  # EIP-3860
NAMES = ["StampFactory", "SeriesDeployer", "StampSeries", "StampClaim", "StampLens",
         "Observation", "CircuitPin", "PayoffCircuit", "StampTerms", "Decode"]

d = json.load(sys.stdin)
over = []
for n in NAMES:
    v = d.get(n)
    if not v:
        continue
    if v["runtime_size"] > LIMIT_RUNTIME:
        over.append("%s runtime %d" % (n, v["runtime_size"]))
    if v["init_size"] > LIMIT_INITCODE:
        over.append("%s initcode %d" % (n, v["init_size"]))

tight = min(((LIMIT_RUNTIME - d[n]["runtime_size"], n) for n in NAMES if n in d), default=(0, "?"))
print("|".join(over))
print("%s|%d" % (tight[1], tight[0]))
