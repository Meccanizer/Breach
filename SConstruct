"""Builds two things from the same core sources:
  build/core_tests.exe   the C++ tests, without Godot
  game/bin/core.*.dll    the Godot extension
Release build of the extension: scons target=template_release
"""
import os

CORE_FLAGS = ["/std:c++17", "/W4", "/wd4100"]
if os.name != "nt":
    CORE_FLAGS = ["-std=c++17", "-O2"]

# --- C++ tests -------------------------------------------------------------
tests = Environment(TARGET_ARCH="x86_64", CPPPATH=["core/include", "third_party"])
tests.Append(CCFLAGS=CORE_FLAGS + (["/O2", "/EHsc", "/MD"] if os.name == "nt" else []))
tests.VariantDir("build/tests/src", "core/src", duplicate=0)
tests.VariantDir("build/tests/tests", "core/tests", duplicate=0)
core_tests = tests.Program("build/core_tests", Glob("build/tests/src/*.cpp") + Glob("build/tests/tests/*.cpp"))

# --- Godot extension -------------------------------------------------------
if os.name != "nt":
    ARGUMENTS.setdefault("use_static_cpp", "no")
env = SConscript("extension/godot-cpp/SConstruct", {"api_version": "4.8"})
ext = env.Clone()
if ext["platform"] == "windows" and ext.get("use_mingw") and ext.get("use_llvm"):
    # LLVM-MinGW otherwise drops the static initializers for godot-cpp's instance bindings.
    ext.Append(LINKFLAGS=["-Wl,--no-gc-sections"])
ext.Append(CPPPATH=["core/include", "extension/src"])
variant = "build/ext/" + ext["target"]
ext.VariantDir(variant + "/core", "core/src", duplicate=0)
ext.VariantDir(variant + "/src", "extension/src", duplicate=0)
name = "game/bin/core{}{}".format(ext["suffix"], ext["SHLIBSUFFIX"])
extension = ext.SharedLibrary(name, SHLIBPREFIX="", source=Glob(variant + "/core/*.cpp") + Glob(variant + "/src/*.cpp"))

# godot-cpp picks its own library as the default target, so name ours explicitly.
Default(None)
Default(core_tests, extension)
