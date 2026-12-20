# Sourced by the coalton/*.sh scripts. Resolves SBCL and the
# Quicklisp setup file, in this order:
#   $RATCHET_SBCL / $RATCHET_QUICKLISP_SETUP (explicit)
#   coalton/tools + coalton/quicklisp (from setup.sh, gitignored)
#   sbcl on PATH + ~/quicklisp
# Sets SBCL and QL_SETUP, or exits with a hint.
COALTON_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

if [ -n "${RATCHET_SBCL:-}" ]; then
  SBCL=$RATCHET_SBCL
elif [ -x "$COALTON_DIR/tools/sbcl/run-sbcl.sh" ]; then
  SBCL="sh $COALTON_DIR/tools/sbcl/run-sbcl.sh"
elif command -v sbcl >/dev/null 2>&1; then
  SBCL=sbcl
else
  echo "sbcl not found: run coalton/setup.sh or set RATCHET_SBCL" >&2
  exit 1
fi

if [ -n "${RATCHET_QUICKLISP_SETUP:-}" ]; then
  QL_SETUP=$RATCHET_QUICKLISP_SETUP
elif [ -f "$COALTON_DIR/quicklisp/setup.lisp" ]; then
  QL_SETUP=$COALTON_DIR/quicklisp/setup.lisp
elif [ -f "$HOME/quicklisp/setup.lisp" ]; then
  QL_SETUP=$HOME/quicklisp/setup.lisp
else
  echo "quicklisp not found: run coalton/setup.sh or set RATCHET_QUICKLISP_SETUP" >&2
  exit 1
fi

# run_coalton <extra sbcl args...> : loads Coalton + kernel files.
run_coalton() {
  # shellcheck disable=SC2086
  exec $SBCL --non-interactive \
    --load "$QL_SETUP" \
    --eval '(ql:quickload :coalton :silent t)' \
    --load "$COALTON_DIR/risk.lisp" \
    --load "$COALTON_DIR/propagation.lisp" \
    --load "$COALTON_DIR/monotonicity.lisp" \
    --load "$COALTON_DIR/core-demo.lisp" \
    --load "$COALTON_DIR/kernel.lisp" \
    "$@"
}
