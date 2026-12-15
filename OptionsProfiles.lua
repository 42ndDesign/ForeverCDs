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

-- A button that opens a list of names. items() returns the names; onPick(name).
local function Dropdown(parent, w, items, onPick)
  local U = O.ui
  local b = U.Button(parent, "", "secondary", w, 28, nil)
  b.text:ClearAllPoints()
  b.text:SetPoint("LEFT", 10, 0); b.text:SetPoint("RIGHT", -22, 0)
  b.text:SetJustifyH("LEFT")
  local chev = U.Text(b, 10, U.COL.muted); chev:SetPoint("RIGHT", -10, 0); chev:SetText("v")
  local menu = U.Box(parent, U.COL.raised, U.COL.line2)
  menu:SetFrameStrata("DIALOG")
  menu:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
  menu:Hide()
  menu.rows = {}
  local function open()
    local names = items()
    for i, name in ipairs(names) do
      local r = menu.rows[i]
      if not r then
        r = CreateFrame("Button", nil, menu)
        r:SetSize(w - 2, 22)
        r:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 22)
        r.hl = U.Tex(r, U.COL.segOff); r.hl:SetAllPoints(); r.hl:Hide()
        r.text = U.Text(r, 12, U.COL.text); r.text:SetPoint("LEFT", 10, 0)
        r:SetScript("OnEnter", function(self) self.hl:Show() end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() end)
        menu.rows[i] = r
      end
      r.text:SetText(name)
      r:SetScript("OnClick", function() menu:Hide(); onPick(name) end)
      r:Show()
    end
    for i = #names + 1, #menu.rows do menu.rows[i]:Hide() end
    menu:SetSize(w, math.max(1, #names) * 22 + 2)
    menu:Show()
  end
  b:SetScript("OnClick", function() if menu:IsShown() then menu:Hide() else open() end end)
  parent:HookScript("OnHide", function() menu:Hide() end)
  function b:SetValue(v) self.text:SetText(v or "") end
  return b
end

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
  local who = U.Text(c1, 13, U.COL.text); who:SetPoint("LEFT", 14, 0)
  local use = Dropdown(c1, 220, Pr.List, function(name) Pr.Use(name) end)
  use:SetPoint("RIGHT", -14, 0)

  -- 2. New profile | copy another over this one
  local c2 = card(c1, 78)
  local nl = U.SmallLabel(c2, "New profile"); nl:SetPoint("TOPLEFT", 14, -12)
  local newName
  newName = U.Input(c2, 170, 28, "Profile name", function(text)
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if Pr.New(text) then newName:SetText("")
    else ns.Print("A new profile needs a name that isn't used yet.") end
  end)
  newName:SetPoint("TOPLEFT", nl, "BOTTOMLEFT", 0, -4)
  local create = U.Button(c2, "Create", "outline", 70, 28, function()
    newName:GetScript("OnEnterPressed")(newName)
  end)
  create:SetPoint("LEFT", newName, "RIGHT", 8, 0)

  local copySel
  local cl = U.SmallLabel(c2, "Copy another profile over this one")
  cl:SetPoint("TOPLEFT", c2, "TOP", 8, -12)
  local copyFrom
  copyFrom = Dropdown(c2, 160, others, function(name) copySel = name; copyFrom:SetValue(name) end)
  copyFrom:SetPoint("TOPLEFT", cl, "BOTTOMLEFT", 0, -4)
  local copyBtn = U.Button(c2, "Copy", "outline", 64, 28, function()
    if not copySel then return end
    local src, dst = copySel, Pr.name
    confirm(("Copy %s over %s? This replaces all of %s's settings."):format(src, dst, dst), function()
      copySel = nil
      Pr.CopyFrom(src)
    end)
  end)
  copyBtn:SetPoint("LEFT", copyFrom, "RIGHT", 8, 0)

  -- 3. Copy one setup over the other
  local c3 = card(c2, 56)
  local sl = U.Text(c3, 13, U.COL.text); sl:SetPoint("LEFT", 14, 0)
  sl:SetText("Copy a setup within this profile")
  local toParty = U.Button(c3, "Raid to Party", "secondary", 120, 28, function()
    confirm("Replace this profile's Party setup with a copy of its Raid setup?", function() Pr.CopyCtx("raid", "party") end)
  end)
  toParty:SetPoint("RIGHT", -14, 0)
  local toRaid = U.Button(c3, "Party to Raid", "secondary", 120, 28, function()
    confirm("Replace this profile's Raid setup with a copy of its Party setup?", function() Pr.CopyCtx("party", "raid") end)
  end)
  toRaid:SetPoint("RIGHT", toParty, "LEFT", -8, 0)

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
