#!/bin/sh
# Fetch SBCL (official binary) and Quicklisp into coalton/tools
# and coalton/quicklisp. Both are gitignored; nothing is
# installed system-wide. Requires curl and tar (bzip2).
set -eu
cd "$(dirname "$0")"
SBCL_VERSION=${SBCL_VERSION:-2.6.11}

if [ ! -x tools/sbcl/run-sbcl.sh ]; then
  mkdir -p tools
  echo "downloading SBCL $SBCL_VERSION ..."
  curl -fL -o tools/sbcl.tar.bz2 \
    "https://prdownloads.sourceforge.net/sbcl/sbcl-$SBCL_VERSION-x86-64-linux-binary.tar.bz2"
  tar -xjf tools/sbcl.tar.bz2 -C tools
  mv "tools/sbcl-$SBCL_VERSION-x86-64-linux" tools/sbcl
  rm tools/sbcl.tar.bz2
fi

if [ ! -f quicklisp/setup.lisp ]; then
  echo "installing Quicklisp ..."
  curl -fL -o /tmp/quicklisp.lisp https://beta.quicklisp.org/quicklisp.lisp
  sh tools/sbcl/run-sbcl.sh --non-interactive \
    --load /tmp/quicklisp.lisp \
    --eval "(quicklisp-quickstart:install :path \"$PWD/quicklisp/\")"
fi

echo "loading Coalton once (first load takes a while) ..."
sh tools/sbcl/run-sbcl.sh --non-interactive \
  --load quicklisp/setup.lisp \
  --eval '(ql:quickload :coalton :silent t)' \
  --eval '(format t "coalton ready~%")'
