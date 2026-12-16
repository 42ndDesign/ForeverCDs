-- ForeverCDs: options panel, Profiles tab. Uses the widgets Options.lua shares
-- on ns.Options.ui. Each character uses one profile; see Profiles.lua.
local _, ns = ...
local O = ns.Options
local Pr = ns.Profiles

-- Yes/No popup; runs fn on Yes. Without StaticPopup (test clients), runs fn at once.
local function confirm(text, fn)
  if not StaticPopupDialogs or not StaticPopup_Show then fn(); return end
  if not StaticPopupDialogs.FOREVERCDS_CONFIRM then
    StaticPopupDialogs.FOREVERCDS_CONFIRM = {
      text = "%s", button1 = YES, button2 = NO,
      OnAccept = function(_, data) if data then data() end end,
      timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
  end
  StaticPopup_Show("FOREVERCDS_CONFIRM", text, nil, fn)
end

local function Dropdown(...) return O.ui.Dropdown(...) end

local function others()
  local out = {}
  for _, n in ipairs(Pr.List()) do
    if n ~= Pr.name then out[#out + 1] = n end
  end
  return out
end

function O.BuildProfiles(p, refreshers)
  local U = O.ui
  local h = U.Heading(p, "Profiles"); h:SetPoint("TOPLEFT")
  local sub = U.Muted(p, "Each character uses one profile. A profile holds a Party setup and a Raid setup "
    .. "(spells shown, their order, the window and frame settings) plus alerts. The spell list and "
    .. "cooldown overrides are shared by every profile.")
  sub:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -6); sub:SetPoint("RIGHT", p, "RIGHT")
  sub:SetSpacing(3)

  local function card(anchor, height)
    local c = U.Card(p)
    c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12); c:SetPoint("RIGHT", p, "RIGHT")
    c:SetHeight(height)
    return c
  end

  -- 1. This character's profile
  local c1 = card(sub, 56)
  local use = Dropdown(c1, 180, Pr.List, function(name) Pr.Use(name) end)
  use:SetPoint("RIGHT", -14, 0)
  local who = U.Text(c1, 13, U.COL.text)
  who:SetPoint("LEFT", 14, 0); who:SetPoint("RIGHT", use, "LEFT", -12, 0)

  -- 2. New profile | copy another over this one
  -- Labels are 14 tall at y -12; controls start at y -30 (centre -44).
  local c2 = card(c1, 78)
  local nl = U.SmallLabel(c2, "New profile")
  nl:SetPoint("TOPLEFT", 14, -12); nl:SetPoint("RIGHT", c2, "TOP", -10, 0)
  nl:SetHeight(14); nl:SetWordWrap(false)
  local newName
  newName = U.Input(c2, 170, 28, "Profile name", function(text)
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if Pr.New(text) then newName:SetText("")
    else ns.Print("A new profile needs a name that isn't used yet.") end
  end)
  local create = U.Button(c2, "Create", "outline", 70, 28, function()
    newName:GetScript("OnEnterPressed")(newName)
  end)
  create:SetPoint("TOPRIGHT", c2, "TOP", -10, -30)
  newName:SetPoint("LEFT", c2, "TOPLEFT", 14, -44)
  newName:SetPoint("RIGHT", create, "LEFT", -8, 0)

  local copySel
  local cl = U.SmallLabel(c2, "Copy another profile over this one")
  cl:SetPoint("TOPLEFT", c2, "TOP", 10, -12); cl:SetPoint("RIGHT", -14, 0)
  cl:SetHeight(14); cl:SetWordWrap(false)
  local copyFrom
  copyFrom = Dropdown(c2, 160, others, function(name) copySel = name; copyFrom:SetValue(name) end)
  local copyBtn = U.Button(c2, "Copy", "outline", 64, 28, function()
    if not copySel then return end
    local src, dst = copySel, Pr.name
    confirm(("Copy %s over %s? This replaces all of %s's settings."):format(src, dst, dst), function()
      copySel = nil
      Pr.CopyFrom(src)
    end)
  end)
  copyBtn:SetPoint("TOPRIGHT", -14, -30)
  copyFrom:SetPoint("LEFT", c2, "TOP", 10, -44)
  copyFrom:SetPoint("RIGHT", copyBtn, "LEFT", -8, 0)

  -- 3. Copy one setup over the other
  local c3 = card(c2, 56)
  local toParty = U.Button(c3, "Raid to Party", "secondary", 104, 28, function()
    confirm("Replace this profile's Party setup with a copy of its Raid setup?", function() Pr.CopyCtx("raid", "party") end)
  end)
  toParty:SetPoint("RIGHT", -14, 0)
  local toRaid = U.Button(c3, "Party to Raid", "secondary", 104, 28, function()
    confirm("Replace this profile's Raid setup with a copy of its Party setup?", function() Pr.CopyCtx("party", "raid") end)
  end)
  toRaid:SetPoint("RIGHT", toParty, "LEFT", -8, 0)
  local sl = U.Text(c3, 13, U.COL.text)
  sl:SetPoint("LEFT", 14, 0); sl:SetPoint("RIGHT", toRaid, "LEFT", -12, 0)
  sl:SetText("Copy a setup within this profile")

  -- 4. Reset | delete
  local c4 = card(c3, 56)
  local reset = U.Button(c4, "Reset this profile", "ghost", 150, 28, function()
    confirm(("Reset %s? Both setups and its alerts go back to the defaults. The spell list is kept."):format(Pr.name),
      function() Pr.Reset() end)
  end)
  reset:SetPoint("LEFT", 14, 0)
  local delSel
  local delPick
  delPick = Dropdown(c4, 160, function()
    local out = {}
    for _, n in ipairs(others()) do
      if n ~= Pr.DEFAULT then out[#out + 1] = n end
    end
    return out
  end, function(name) delSel = name; delPick:SetValue(name) end)
  local del = U.Button(c4, "Delete", "ghost", 70, 28, function()
    if not delSel then return end
    local name = delSel
    confirm(("Delete profile %s? Characters using it switch to Default."):format(name), function()
      delSel = nil
      Pr.Delete(name)
      O.Refresh()
    end)
  end)
  del:SetPoint("RIGHT", -14, 0)
  delPick:SetPoint("RIGHT", del, "LEFT", -8, 0)

  refreshers.profiles = function()
    if copySel and (copySel == Pr.name or not ns.db.profiles[copySel]) then copySel = nil end
    if delSel and (delSel == Pr.name or not ns.db.profiles[delSel]) then delSel = nil end
    who:SetText(("This character (%s) uses"):format(Pr.key or "name not loaded yet"))
    use:SetValue(Pr.name)
    copyFrom:SetValue(copySel or "Pick a profile")
    delPick:SetValue(delSel or "Pick a profile")
  end
end
