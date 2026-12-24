#!/bin/sh
# Builds and runs the sound core tests on any computer.
set -e
cd "$(dirname "$0")"; mkdir -p build/o
CXX=${CXX:-c++}
F="-O2 -w -DTEST=1 -ICore -IVendor/mutable -IVendor/surge"
for f in $(find Vendor/mutable -name '*.cc') Core/*.cc Tests/core_test.cc; do
  o=build/o/$(echo "$f" | tr / _).o
  case $f in Vendor/*) [ -f "$o" ] && [ "$o" -nt "$f" ] && continue; s=c++17;; *) s=c++20;; esac
  echo "$CXX -std=$s $F -include Core/prefix.h -c $f -o $o"
done | xargs -P 4 -I{} sh -c '{}'
$CXX build/o/*.o -o build/core_test
./build/core_test "$@"
