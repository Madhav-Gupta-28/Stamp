# Stamp -- payoffs, stamped into silicon.
#
# `make` on its own runs what a reviewer should run: the build, the suite, and the exhaustive
# proof that every circuit computes what it claims. `make verify` adds every pinned fact about
# X Layer. Nothing here signs a transaction or spends anything; see `make help` for the
# mainnet targets, which require an explicit account and are the only ones that broadcast.

.DEFAULT_GOAL := check
.PHONY: help check build test fmt sizes circuits verify verify-full verify-offline \
        selectors termsheet fixtures clean deploy-tapeout deploy-stamp deploy-series

RPC ?= $(or $(XLAYER_RPC),https://rpc.xlayer.tech)
PY  := python3 -I
COMPILE := $(PY) tools/compile_instruments.py

help:
	@echo 'Stamp -- make targets'
	@echo
	@echo '  check            build, suite, sizes, and every circuit proved exhaustively  (default)'
	@echo '  verify           ./verify.sh -- the above plus every pinned X Layer fact'
	@echo '  verify-full      adds the every-processor census and TAP-02 conformance'
	@echo '  verify-offline   local proofs only, no RPC'
	@echo
	@echo '  build test fmt sizes      the usual foundry steps'
	@echo '  circuits                  prove every instrument on every input it can be given'
	@echo '  fixtures                  regenerate the committed netlists (then review the diff)'
	@echo '  selectors                 check every hard-coded selector against cast sig'
	@echo '  termsheet SERIES=0x..     render a term sheet from chain and verify its digest'
	@echo
	@echo '  deploy-tapeout / deploy-stamp / deploy-series   BROADCAST to X Layer mainnet.'
	@echo '    Each needs ACCOUNT=<foundry account>. Run with no ACCOUNT for a dry run.'

# ------------------------------------------------------------------ the default review path

check: build sizes test circuits
	@echo
	@echo 'ok -- the build is clean, the suite passes, and every circuit is proved on every input.'
	@echo '     run `make verify` to re-check the chain facts too.'

build:
	forge build --force

test:
	forge test

fmt:
	forge fmt --check

sizes:
	@forge build --sizes --json 2>/dev/null | $(PY) tools/sizes_check.py | \
	  { read -r over; read -r tight; \
	    if [ -n "$$over" ]; then echo "FAIL: over an EVM size limit: $$over"; exit 1; fi; \
	    echo "ok -- every contract inside EIP-170 and EIP-3860 (tightest: $${tight%%|*}, $${tight##*|} bytes)"; }

# ------------------------------------------------------------------ the circuits

# Exhaustive, not sampled: a payoff is a function of its input bits, so for 24 bits all
# 16,777,216 inputs are checked against a model derived independently of the compiler.
circuits:
	$(COMPILE) selfcheck --bits 12
	$(COMPILE) verify --circuit collar  --strike 22000    --bits 24
	$(COMPILE) verify --circuit collar  --strike 5000000  --bits 24 --fixture collar_btc_vectors.json
	$(COMPILE) verify --circuit digital --strike 5000000  --bits 24
	$(COMPILE) verify --circuit digital --strike 10000000 --bits 24 --fixture digital_otm_vectors.json
	$(COMPILE) verify --circuit minof2  --half 12
	$(COMPILE) verify --circuit cmp     --half 12
	$(COMPILE) verify --circuit mux     --half 12
	$(COMPILE) verify --circuit barrier --bits 17 --points 4 --barrier 45000 --strike 50000 --fixture barrier_alive_vectors.json
	$(COMPILE) verify --circuit barrier --bits 17 --points 4 --barrier 62700 --strike 50000 --fixture barrier_ko_vectors.json

fixtures:
	$(COMPILE) fixture --circuit collar  --strike 22000    --bits 24
	$(COMPILE) fixture --circuit collar  --strike 5000000  --bits 24 --fixture collar_btc_vectors.json
	$(COMPILE) fixture --circuit digital --strike 5000000  --bits 24
	$(COMPILE) fixture --circuit digital --strike 10000000 --bits 24 --fixture digital_otm_vectors.json
	$(COMPILE) fixture --circuit minof2  --half 12
	$(COMPILE) fixture --circuit cmp     --half 12
	$(COMPILE) fixture --circuit mux     --half 12
	$(COMPILE) fixture --circuit cmp     --half 24
	$(COMPILE) fixture --circuit mux     --half 24
	$(COMPILE) fixture --circuit barrier --bits 17 --points 4 --barrier 45000 --strike 50000 --fixture barrier_alive_vectors.json
	$(COMPILE) fixture --circuit barrier --bits 17 --points 4 --barrier 62700 --strike 50000 --fixture barrier_ko_vectors.json
	@echo
	@echo 'regenerated -- review `git diff tools/*.json` before committing.'

# ------------------------------------------------------------------ verification

verify:
	./verify.sh

verify-full:
	./verify.sh --full

verify-offline:
	./verify.sh --offline

selectors:
	bash tools/selectors.sh

termsheet:
	@test -n "$(SERIES)" || { echo 'usage: make termsheet SERIES=0x...'; exit 1; }
	$(PY) tools/termsheet.py render --series $(SERIES)
	$(PY) tools/termsheet.py verify --series $(SERIES)

# ------------------------------------------------------------------ mainnet

# These broadcast. Without ACCOUNT they simulate against a fork of mainnet head and send nothing.
BROADCAST := $(if $(ACCOUNT),--broadcast --account $(ACCOUNT),)
SCRIPT := forge script script/DeployXLayer.s.sol:DeployXLayer --rpc-url $(RPC) $(BROADCAST)

deploy-tapeout:
	PHASE=tapeout $(SCRIPT)

deploy-stamp:
	PHASE=stamp $(SCRIPT)

# needs FACTORY, PROCESSOR, CIRCUIT_ID, OBSERVE_AT in the environment
deploy-series:
	PHASE=series $(SCRIPT)

clean:
	forge clean
