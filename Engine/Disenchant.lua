-- Auctionator Profit Guide
-- Disenchant: what disenchanting an item gives, and what that's worth.

local ADDON, APG = ...

local Disenchant = {}
APG.Disenchant = Disenchant

local WEAPON, ARMOR = 2, 4

function Disenchant:CanDisenchant(info)
	return info and (info.classID == WEAPON or info.classID == ARMOR)
		and info.quality and info.quality >= 2 and info.quality <= 4
		and info.ilvl and info.ilvl > 0
end

-- List of { item, chance, min, max } for an item, or nil.
function Disenchant:Results(info)
	if not self:CanDisenchant(info) then return nil end
	local bands = APG.Data.Disenchant[info.quality]
	if not bands then return nil end
	for _, band in ipairs(bands) do
		if info.ilvl <= band.maxLevel then
			local out = {}
			local weapon = info.classID == WEAPON
			for _, r in ipairs(band.results) do
				local chance = r.chance
				-- Weapons swap the dust and essence chances.
				if weapon and info.quality == 2 then
					if r.kind == "dust" then chance = 0.20 elseif r.kind == "essence" then chance = 0.75 end
				end
				out[#out + 1] = { item = r.item, chance = chance, min = r.min, max = r.max }
			end
			return out
		end
	end
	return nil
end

-- Expected value in copper, using price(itemID) for each material.
-- nil when a likely material (10%+ chance) has no price.
function Disenchant:Value(info, price)
	local results = self:Results(info)
	if not results then return nil end
	local total = 0
	for _, r in ipairs(results) do
		local p = price(r.item)
		if p then
			total = total + r.chance * (r.min + r.max) / 2 * p
		elseif r.chance >= 0.10 then
			return nil
		end
	end
	return total > 0 and total or nil
end
