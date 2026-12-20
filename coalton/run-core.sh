#!/bin/sh
# Propagation + monotonicity demo.
. "$(dirname "$0")/env.sh"
run_coalton --eval '(ratchet-coalton:run-core-demo)'
