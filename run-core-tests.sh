#!/bin/sh
# Builds and runs the sound core tests on any computer.
set -e
cd "$(dirname "$0")"; mkdir -p build
c++ -std=c++17 -O2 -DTEST=1 -ICore -IVendor/mutable Core/*.cc Tests/core_test.cc \
  $(find Vendor/mutable -name '*.cc') -o build/core_test
./build/core_test
