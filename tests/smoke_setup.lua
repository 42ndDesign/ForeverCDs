-- Run by 42ndDesign/addon-ci's smoke test before ForeverCDs loads.
-- CUSTOM_CLASS_COLORS comes from the optional ClassColors addon. Leave it absent
-- (nil) so ns.ClassColor falls back to RAID_CLASS_COLORS, as it does in game
-- without that addon. Otherwise the fake client hands back a stub with no r/g/b.
AddonCI.noStub.CUSTOM_CLASS_COLORS = true
