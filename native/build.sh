#!/usr/bin/env bash
# Builds the C++ part of the game (native/src) into native/bin. Only needed
# after changing the C++ code: the finished library is in git, so another PC
# can run the game without a compiler.
#   bash native/build.sh            the fast version, which the game uses
# Close the Godot editor first: it keeps the library open.
#
# Needs: Visual Studio Build Tools with C++, Python, and once:
#   git clone --depth 1 --branch 10.0.1-stable https://github.com/godotengine/godot-cpp.git ~/godot-cpp-build/godot-cpp
#   python -m venv ~/godot-cpp-build/venv && ~/godot-cpp-build/venv/Scripts/python -m pip install scons
set -e
TOOLS="${GODOT_CPP_BUILD:-$HOME/godot-cpp-build}"
cd "$(dirname "$0")"
# Godot must not look at what the compiler leaves in obj (it takes .obj for a model).
mkdir -p obj && touch obj/.gdignore
# A few cores stay free, so that the computer can be used meanwhile.
JOBS=$(( $(nproc) > 6 ? $(nproc) - 4 : 2 ))
"$TOOLS/venv/Scripts/scons" -j"$JOBS" platform=windows arch=x86_64 target=template_release api_version=4.8 \
	build_profile="$(cygpath -m "$PWD/build_profile.json")" godot_cpp="$(cygpath -m "$TOOLS/godot-cpp")" "$@"
