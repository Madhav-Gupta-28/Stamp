# tools

Every factual claim in `../ARCHITECTURE.md` §3 is produced by one of these, against
X Layer mainnet (chain 196) over the public endpoint. No keys, no wallet, no gas.

| File | Produces |
| --- | --- |
| `census.py` | §3.3 — all 430 processors: code size, embedded beacon, distinct executable prefixes |
| `conform.py` | §3.4 and Appendix A — the TAP-02 conformance run, and the measured cost model |
| `tap02/reference.py` | TAP-02's own reference implementation, **unmodified**. MIT, from `github.com/TapeOutProtocol/TAPs`, `assets/tap-02/reference.py`. Used as the independent oracle for every evaluation comparison, so that a disagreement means the chain and the specification disagree, not that our decoder is wrong. |
| `tap02/vectors.json` | TAP-02's published test vectors, unmodified |

```sh
python3 tools/census.py      # 430/430, 1 prefix, 1 beacon, 0 anomalies
python3 tools/conform.py     # 37/37, 37/37, 280/280, 16/16
```

`reference.py` and `vectors.json` are third-party files kept byte-identical to
upstream on purpose. Do not edit them; if upstream changes, re-copy and re-run.
