-- ForeverCDs: shared helpers. Every value read from a unit or spell API may be
-- a secret value on the Forever client, so nothing here compares a value
-- before checking it.
local ADDON, ns = ...
ns.ADDON = ADDON or "ForeverCDs"

-- table.unpack: for Lua 5.2+ outside the client; LuaLS checks against 5.1, where it doesn't exist.
---@diagnostic disable-next-line: undefined-field
local select, type, pcall, unpack = select, type, pcall, unpack or table.unpack

-- True when v is a secret value (only on clients that have issecretvalue).
function ns.isSecret(v)
  local f = issecretvalue
  if not f then return false end
  local ok, r = pcall(f, v)
  return ok and r and true or false
end

local function pack(...) return { n = select("#", ...), ... } end

-- Call fn safely: returns its results, or nothing if fn is missing or errors.
function ns.safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local r = pack(pcall(fn, ...))
  if not r[1] then return nil end
  return unpack(r, 2, r.n)
end

-- v if it is readable and of type t, else nil. A t that is not a type name is
-- ignored, so a stray second return from ns.safe(...) can't reject v.
function ns.plain(v, t)
  if ns.isSecret(v) or v == nil then return nil end
  if type(t) == "string" and type(v) ~= t then return nil end
  return v
end

-- Read a field of a table that may be secret or may error on access.
function ns.field(tbl, key, t)
  if ns.isSecret(tbl) or type(tbl) ~= "table" then return nil end
  local ok, v = pcall(function() return tbl[key] end)
  if not ok then return nil end
  return ns.plain(v, t)
end

-- os.*: the offline tests' fallback; the client has no os table.
function ns.Now()
  ---@diagnostic disable-next-line: undefined-global
  return (GetTime and GetTime()) or os.clock()
end

function ns.Wall()
  ---@diagnostic disable-next-line: undefined-global
  return (time and time()) or os.time()
end

-- "m:ss" at a minute or more, else whole seconds.
function ns.TimeText(sec)
  if not sec or sec <= 0 then return "" end
  if sec >= 60 then
    local s = math.floor(sec + 0.5)
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
  end
  return tostring(math.ceil(sec))
end

-- Readable GUID for a unit token, or nil.
function ns.UnitGUIDSafe(unit)
  return ns.plain(ns.safe(UnitGUID, unit), "string")
end

-- Group unit tokens only: player, party1-4, raid1-40.
function ns.IsGroupUnit(unit)
  if type(unit) ~= "string" or ns.isSecret(unit) then return false end
  if unit == "player" then return true end
  local n = unit:match("^party(%d)$")
  if n then n = tonumber(n); return n >= 1 and n <= 4 end
  n = unit:match("^raid(%d+)$")
  if n then n = tonumber(n); return n >= 1 and n <= 40 end
  return false
end

function ns.ClassColor(class)
  local c = class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS or {})[class]
  if c then return c.r, c.g, c.b end
  return 0.8, 0.8, 0.8
end

function ns.Print(msg)
  local text = "|cff66ccffForeverCDs|r: " .. tostring(msg)
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(text) else print(text) end
end

-- Debug logging (toggled by /fcds debug).
ns.debug = false
-- Debug lines go to chat and to ForeverCDsDB.debugLog, which /reload writes to
-- SavedVariables so they can be read outside the game.
ns.DEBUG_LOG_MAX = 1500
function ns.Debug(msg)
  if not ns.debug then return end
  ns.Print("|cff999999[debug]|r " .. tostring(msg))
  if not ns.db then return end
  local log = ns.db.debugLog
  if type(log) ~= "table" then log = {}; ns.db.debugLog = log end
  local stamp = (date and date("%H:%M:%S ")) or ""
  log[#log + 1] = stamp .. tostring(msg)
  while #log > ns.DEBUG_LOG_MAX do table.remove(log, 1) end
end

-- Normalise a spell key: "Mana Tide Totem" -> "manatidetotem".
function ns.KeyFor(name)
  return (tostring(name):lower():gsub("[^%w]", ""))
end
