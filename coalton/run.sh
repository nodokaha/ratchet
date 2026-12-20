#!/bin/sh
# Risk lattice demo.
. "$(dirname "$0")/env.sh"
run_coalton --eval '(ratchet-coalton:run-demo)'
