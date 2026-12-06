-- Auctionator Profit Guide
-- API: a small public interface for other addons (Adventure Guide Forever uses it to value
-- dungeon loot). One global table, AuctionatorProfitGuideAPI. Read-only; it never changes
-- anything. Returns nil until saved variables have loaded.
--
--   AuctionatorProfitGuideAPI.version         1
--   AuctionatorProfitGuideAPI.ItemValue(id)   copper an item is worth to sell, where to
--       sell it ("ah" or "vendor"), and a note: "new" (AH price unproven: under 2 days of
--       scans) or "slow" (the AH shows no sign of buying it, so it's the vendor price).
--       The AH price is after the cut. Greys are always the vendor price.

local ADDON, APG = ...

local api = { version = 1 }

function api.ItemValue(itemID)
	if not APG.db or type(itemID) ~= "number" then return nil end
	local ok, unit, where, note = pcall(APG.Farm.UnitValue, APG.Farm, itemID)
	if not ok then return nil end
	return unit, where, note
end

AuctionatorProfitGuideAPI = api
