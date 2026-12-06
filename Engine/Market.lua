-- Auctionator Profit Guide
-- Market: which auction house you're at, its cut, and the key its prices are stored under.
-- Forever has rulesets instead of realms: each ruleset plus faction is one market, and the
-- neutral (goblin) auction houses are a market of their own with a bigger cut.

local ADDON, APG = ...

local Market = {}
APG.Market = Market

-- Zones and subzones with a neutral auction house (English client names).
Market.NEUTRAL_ZONES = {
	["Booty Bay"] = true,
	["Gadgetzan"] = true,
	["Everlook"] = true,
}

Market.house = "faction" -- the house you're at, or were at last

local function zoneText(fn)
	if type(fn) ~= "function" then return nil end
	local ok, text = pcall(fn)
	text = ok and APG:Readable(text)
	return type(text) == "string" and text or nil
end

-- "neutral" in a goblin town, otherwise "faction".
function Market:DetectHouse()
	local zone, sub = zoneText(GetZoneText), zoneText(GetSubZoneText)
	if (zone and self.NEUTRAL_ZONES[zone]) or (sub and self.NEUTRAL_ZONES[sub]) then
		return "neutral"
	end
	return "faction"
end

function Market:Cut(house)
	local cuts = APG:Setting("cut")
	return cuts[house or self.house] or cuts.faction
end

local function faction()
	local ok, f = pcall(UnitFactionGroup, "player")
	f = ok and APG:Readable(f)
	return type(f) == "string" and f ~= "" and f or "Unknown"
end

-- The ruleset name ("PvP", "Normal"...). Forever's GetRealmName() returns "" (probe, Dec 5,
-- 2026), so it's read from the key Auctionator stores this faction's prices under
-- ("PvP Alliance"), when there's exactly one. Otherwise "Forever".
function Market:Ruleset()
	local ok, realm = pcall(GetRealmName)
	realm = ok and APG:Readable(realm)
	if type(realm) == "string" and realm ~= "" then return realm end
	local db = AUCTIONATOR_PRICE_DATABASE
	local found
	if type(db) == "table" and not APG:IsSecret(db) then
		local suffix = " " .. faction()
		for k in pairs(db) do
			if type(k) == "string" and #k > #suffix and k:sub(-#suffix) == suffix then
				if found then return "Forever" end -- more than one ruleset: can't tell
				found = k:sub(1, #k - #suffix)
			end
		end
	end
	return found or "Forever"
end

-- The key prices are stored under: ruleset plus faction, or plus "Neutral".
function Market:Key(house)
	house = house or self.house
	local ruleset = self:Ruleset()
	if house == "neutral" then return ruleset .. " Neutral" end
	return ruleset .. " " .. faction()
end

-- The other house's key, for comparing faction and neutral prices.
function Market:OtherKey(house)
	house = house or self.house
	return self:Key(house == "neutral" and "faction" or "neutral")
end

function Market:OtherHouse(house)
	return (house or self.house) == "neutral" and "faction" or "neutral"
end
