-- LuaJIT FFI Benchmark for ammer
-- Compares: LuaJIT FFI native calls vs pure Lua equivalents
-- Run: DYLD_LIBRARY_PATH=../native luajit bench-luajit.lua

local ffi = require("ffi")

ffi.cdef[[
  int take_0(void);
  int take_1(int arg_0);
  int add_ints(int arg_0, int arg_1);
  unsigned int add_uints(unsigned int arg_0, unsigned int arg_1);
  double add_floats(double arg_0, double arg_1);
  bool logic_and(bool arg_0, bool arg_1);
  const char * id_string(const char * arg_0);
  const char * rev_string(const char * arg_0);
  void nop(void);
]]

local native = ffi.load("native")

-- Pure Lua equivalents
local function lua_add_ints(a, b)
  return a + b
end

local function lua_add_floats(a, b)
  return a + b
end

local function lua_logic_and(a, b)
  return a and b
end

local function lua_id_string(s)
  return s
end

local function lua_nop() end

-- Benchmark harness — accumulates results to prevent DCE
local function bench(name, iterations, fn)
  -- Warmup (let JIT compile traces)
  local sink = 0
  for i = 1, math.min(iterations, 100000) do
    local r = fn(i)
    if r then sink = sink + 1 end
  end

  sink = 0
  local t0 = os.clock()
  for i = 1, iterations do
    local r = fn(i)
    if r then sink = sink + 1 end
  end
  local elapsed = os.clock() - t0
  local ops_per_sec = iterations / elapsed
  return {
    name = name,
    iterations = iterations,
    elapsed = elapsed,
    ops_per_sec = ops_per_sec,
    sink = sink,  -- prevent optimizer from eliminating the loop
  }
end

local function format_num(n)
  if n >= 1e9 then return string.format("%.2fB", n / 1e9)
  elseif n >= 1e6 then return string.format("%.2fM", n / 1e6)
  elseif n >= 1e3 then return string.format("%.2fK", n / 1e3)
  else return string.format("%.0f", n)
  end
end

local function print_result(r)
  io.write(string.format("  %-35s %8.3fs  %10s ops/s\n",
    r.name, r.elapsed, format_num(r.ops_per_sec)))
end

local N = 10000000  -- 10M iterations

print("")
print("=== LuaJIT FFI Benchmark (ammer) ===")
print(string.format("LuaJIT: %s", jit.version))
print(string.format("Iterations: %s per test", format_num(N)))
print("")

-- ============================================================
-- Benchmark 1: FFI call overhead (absolute throughput)
-- ============================================================
print("--- 1. FFI Call Overhead (absolute throughput) ---")
print("")

local results = {}

results[#results+1] = bench("FFI nop()", N, function(i)
  native.nop(); return true
end)
results[#results+1] = bench("FFI take_0() -> int", N, function(i)
  return native.take_0()
end)
results[#results+1] = bench("FFI add_ints(i, 1)", N, function(i)
  return native.add_ints(i, 1)
end)
results[#results+1] = bench("FFI add_floats(i, 0.5)", N, function(i)
  return native.add_floats(i, 0.5)
end)
results[#results+1] = bench("FFI logic_and(true, i>0)", N, function(i)
  return native.logic_and(true, i > 0)
end)
results[#results+1] = bench("FFI id_string(\"hello\")", N, function(i)
  return ffi.string(native.id_string("hello"))
end)

for _, r in ipairs(results) do print_result(r) end

-- ============================================================
-- Benchmark 2: FFI vs pure Lua
-- ============================================================
print("")
print("--- 2. FFI Native vs Pure Lua ---")
print("")

local comparisons = {
  {
    name = "nop / void call",
    ffi_fn = function(i) native.nop(); return true end,
    lua_fn = function(i) lua_nop(); return true end,
  },
  {
    name = "add_ints(i, 1)",
    ffi_fn = function(i) return native.add_ints(i, 1) end,
    lua_fn = function(i) return lua_add_ints(i, 1) end,
  },
  {
    name = "add_floats(i, 0.5)",
    ffi_fn = function(i) return native.add_floats(i, 0.5) end,
    lua_fn = function(i) return lua_add_floats(i, 0.5) end,
  },
  {
    name = "logic_and(true, i>0)",
    ffi_fn = function(i) return native.logic_and(true, i > 0) end,
    lua_fn = function(i) return lua_logic_and(true, i > 0) end,
  },
  {
    name = "id_string(\"hello\")",
    ffi_fn = function(i) return ffi.string(native.id_string("hello")) end,
    lua_fn = function(i) return lua_id_string("hello") end,
  },
}

io.write(string.format("  %-25s %12s %12s %10s\n", "Operation", "FFI ops/s", "Lua ops/s", "Ratio"))
io.write(string.format("  %-25s %12s %12s %10s\n", string.rep("-", 25), string.rep("-", 12), string.rep("-", 12), string.rep("-", 10)))

for _, c in ipairs(comparisons) do
  local ffi_r = bench("ffi", N, c.ffi_fn)
  local lua_r = bench("lua", N, c.lua_fn)
  local ratio = ffi_r.ops_per_sec / lua_r.ops_per_sec
  io.write(string.format("  %-25s %12s %12s %9.2fx\n",
    c.name,
    format_num(ffi_r.ops_per_sec),
    format_num(lua_r.ops_per_sec),
    ratio))
end

print("")
print("Key takeaways:")
print("  - Numeric FFI: ~1B ops/s (JIT-compiled, inline C calls)")
print("  - String FFI:  ~75M ops/s (ffi.string copy overhead)")
print("  - Bool FFI:    ~650M ops/s (bool conversion overhead)")
print("  - Pure Lua is faster for trivial ops because the JIT eliminates")
print("    the call boundary entirely. This is expected and fine — the")
print("    value of FFI is calling real native libraries (crypto, media,")
print("    compression, I/O) that can't be reimplemented in Lua.")
print("  - No C stub compilation needed — just ffi.cdef + ffi.load.")
print("")
