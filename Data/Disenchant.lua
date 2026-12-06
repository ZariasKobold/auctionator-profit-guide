-- Auctionator Profit Guide
-- Disenchant results for armor and weapons, by quality and item level.
-- These are the classic (1.x) tables. Forever may have changed them: check against
-- Wowhead's Forever item pages before trusting a borderline flip.
-- Chances are for armor. For weapons, the dust and essence chances swap (weapons give
-- mostly essence). Each result: item ID, chance (0-1), and the min-max count.

local ADDON, APG = ...

APG.Data = APG.Data or {}

local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204
local LMAGIC, GMAGIC, LASTRAL, GASTRAL = 10938, 10939, 10998, 11082
local LMYSTIC, GMYSTIC, LNETHER, GNETHER = 11134, 11135, 11174, 11175
local LETERNAL, GETERNAL = 16202, 16203
local SGLIMMER, LGLIMMER, SGLOW, LGLOW = 10978, 11084, 11138, 11139
local SRADIANT, LRADIANT, SBRILLIANT, LBRILLIANT, NEXUS = 11177, 11178, 14343, 14344, 20725

local function dust(item, min, max) return { item = item, kind = "dust", chance = 0.75, min = min, max = max } end
local function essence(item, min, max) return { item = item, kind = "essence", chance = 0.20, min = min, max = max } end
local function shard(item, chance, min, max) return { item = item, kind = "shard", chance = chance, min = min or 1, max = max or 1 } end

APG.Data.Disenchant = {
	-- Uncommon (green). Bands go up to maxLevel (item level).
	[2] = {
		{ maxLevel = 15, results = { { item = STRANGE, kind = "dust", chance = 0.80, min = 1, max = 2 }, essence(LMAGIC, 1, 2) } },
		{ maxLevel = 20, results = { dust(STRANGE, 2, 3), essence(GMAGIC, 1, 2), shard(SGLIMMER, 0.05) } },
		{ maxLevel = 25, results = { dust(STRANGE, 4, 6), { item = LASTRAL, kind = "essence", chance = 0.15, min = 1, max = 2 }, shard(SGLIMMER, 0.10) } },
		{ maxLevel = 30, results = { dust(SOUL, 1, 2), essence(GASTRAL, 1, 2), shard(LGLIMMER, 0.05) } },
		{ maxLevel = 35, results = { dust(SOUL, 2, 5), essence(LMYSTIC, 1, 2), shard(SGLOW, 0.05) } },
		{ maxLevel = 40, results = { dust(VISION, 1, 2), essence(GMYSTIC, 1, 2), shard(LGLOW, 0.05) } },
		{ maxLevel = 45, results = { dust(VISION, 2, 5), essence(LNETHER, 1, 2), shard(SRADIANT, 0.05) } },
		{ maxLevel = 50, results = { dust(DREAM, 1, 2), essence(GNETHER, 1, 2), shard(LRADIANT, 0.05) } },
		{ maxLevel = 55, results = { dust(DREAM, 2, 5), essence(LETERNAL, 1, 2), shard(SBRILLIANT, 0.05) } },
		{ maxLevel = 60, results = { dust(ILLUSION, 1, 2), essence(GETERNAL, 1, 2), shard(LBRILLIANT, 0.05) } },
		{ maxLevel = 70, results = { dust(ILLUSION, 2, 5), essence(GETERNAL, 2, 3), shard(LBRILLIANT, 0.05) } },
	},
	-- Rare (blue): mostly shards.
	[3] = {
		{ maxLevel = 25, results = { shard(SGLIMMER, 1) } },
		{ maxLevel = 30, results = { shard(LGLIMMER, 1) } },
		{ maxLevel = 35, results = { shard(SGLOW, 1) } },
		{ maxLevel = 40, results = { shard(LGLOW, 1) } },
		{ maxLevel = 45, results = { shard(SRADIANT, 1) } },
		{ maxLevel = 50, results = { shard(LRADIANT, 1) } },
		{ maxLevel = 55, results = { shard(SBRILLIANT, 1) } },
		{ maxLevel = 70, results = { shard(LBRILLIANT, 0.995), shard(NEXUS, 0.005) } },
	},
	-- Epic (purple).
	[4] = {
		{ maxLevel = 45, results = { shard(SRADIANT, 1, 2, 4) } },
		{ maxLevel = 50, results = { shard(LRADIANT, 1, 2, 4) } },
		{ maxLevel = 55, results = { shard(SBRILLIANT, 1, 2, 4) } },
		{ maxLevel = 60, results = { shard(NEXUS, 1, 1, 1) } },
		{ maxLevel = 94, results = { shard(NEXUS, 1, 1, 2) } },
	},
}
