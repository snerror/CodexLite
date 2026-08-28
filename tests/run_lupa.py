"""Run tests/geometry_test.lua without a Lua binary, via the lupa package (LuaJIT, Lua 5.1 semantics).

    PYTHONPATH=<dir containing lupa> python3 tests/run_lupa.py
"""
import os
import sys

from lupa.luajit21 import LuaRuntime  # LuaJIT 2.1 == Lua 5.1 API, same as WoW

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
lua = LuaRuntime()
lua.globals()["arg"] = lua.table_from(sys.argv)
with open("tests/geometry_test.lua", encoding="utf-8") as f:
    lua.execute(f.read())
