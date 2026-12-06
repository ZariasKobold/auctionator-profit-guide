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

-- The key prices are stored under: ruleset (realm name) plus faction, or plus "Neutral".
function Market:Key(house)
	house = house or self.house
	local realm = APG:Readable(GetRealmName and GetRealmName())
	if type(realm) ~= "string" then realm = "Forever" end
	if house == "neutral" then return realm .. " Neutral" end
	local faction = APG:Readable(UnitFactionGroup and UnitFactionGroup("player"))
	if type(faction) ~= "string" then faction = "Unknown" end
	return realm .. " " .. faction
end

-- The other house's key, for comparing faction and neutral prices.
function Market:OtherKey(house)
	house = house or self.house
	return self:Key(house == "neutral" and "faction" or "neutral")
end

function Market:OtherHouse(house)
	return (house or self.house) == "neutral" and "faction" or "neutral"
end
