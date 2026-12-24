#!/bin/sh
# Compiles the engine-free C++ (flight model, mouse steering, model loader) and
# tests it against flights and poses recorded from the Godot game.
set -e
cd "$(dirname "$0")/../.."
out="${TMPDIR:-/tmp}/tf_core_test"
${CXX:-c++} -std=c++20 -O2 -Wall -Wextra -Wshadow -Werror -fno-exceptions \
	-I unreal/TurnFighterUE/Source/TurnFighterUE/Core \
	unreal/tests/core_test.cpp unreal/TurnFighterUE/Source/TurnFighterUE/Core/*.cpp -o "$out"
"$out" unreal
