-- luacheck config for ForeverCDs (WoW client Lua 5.1)
std = "lua51"
max_line_length = false
exclude_files = { "Libs", ".addon-ci", ".lua", ".luarocks", "lua_modules" }

-- Globals the addon defines
globals = {
  "ForeverCDsDB",
  "SlashCmdList",
  "SLASH_FOREVERCDS1",
  "SLASH_FOREVERCDS2",
  "StaticPopupDialogs",
}

-- WoW API the addon reads. Add new API calls here; an unknown global fails CI,
-- which is how typos like UnitIsDeadOrGost get caught.
read_globals = {
  "C_AddOns", "C_ChatInfo", "C_ClassTalents", "C_DamageMeter", "C_EventUtils",
  "C_RestrictedActions", "C_Secrets", "C_SpecializationInfo", "C_Spell",
  "C_Timer", "C_Traits", "C_UnitAuras",
  "Ambiguate", "BackdropTemplateMixin", "CanInspect", "CheckInteractDistance", "CLASS_ICON_TCOORDS",
  "ClearInspectPlayer", "Constants", "CreateFrame", "CUSTOM_CLASS_COLORS",
  "DEFAULT_CHAT_FRAME", "Enum", "EnumerateFrames", "GameTooltip",
  "GetAddOnMetadata", "GetCursorPosition", "GetInspectSpecialization", "GetNumGroupMembers",
  "GetNumSubgroupMembers", "GetNumTalentTabs", "GetNumTalents", "GetRealmName",
  "GetSpecialization", "GetSpecializationInfo", "GetSpecializationInfoByID",
  "GetSpellBaseCooldown", "GetSpellInfo", "GetSpellTexture", "GetTalentInfo",
  "GetTalentTabInfo", "GetTime", "InCombatLockdown", "InspectFrame",
  "InterfaceOptions_AddCategory", "InterfaceOptionsFrame_OpenToCategory",
  "IsInGroup", "IsInInstance", "IsInRaid", "IsPlayerSpell", "IsShiftKeyDown", "IsSpellKnown",
  "LE_PARTY_CATEGORY_HOME", "LE_PARTY_CATEGORY_INSTANCE", "NotifyInspect",
  "PlaySound", "RAID_CLASS_COLORS", "Settings", "SOUNDKIT", "STANDARD_TEXT_FONT", "StaticPopup_Show",
  "UIParent", "UnitAffectingCombat", "UnitClass", "UnitGUID", "UnitIsConnected",
  "UnitIsDeadOrGhost", "UnitIsPlayer", "UnitIsUnit", "UnitLevel", "UnitName",
  "date", "issecretvalue", "YES", "NO",
  -- Util.lua falls back to table.unpack (Lua 5.2+) when unpack is missing.
  table = { fields = { "unpack" } },
}

-- Inner locals that reuse an outer name (secret, S, get, list). Renaming them
-- would touch working code for no behavior change, so allow the shadowing here.
files["Config.lua"] = { ignore = { "421", "431" } }
files["Options.lua"] = { ignore = { "431" } }

-- The test harness fakes the client, so it sets those globals.
files["tests/"] = {
  allow_defined_top = true,
  globals = { "C_ClassTalents", "GetSpellBaseCooldown" }, -- swapped per test
  self = false, -- fake frame methods ignore self
}

-- addon-ci's smoke test hands its fake client to this file as AddonCI.
files["tests/smoke_setup.lua"] = { globals = { "AddonCI" } }
