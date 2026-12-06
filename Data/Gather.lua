-- Auctionator Profit Guide
-- What each gathering profession can gather, and at what skill. Hand-written from the
-- classic (1.x) tables; Forever may differ. Items you loot while a farming session runs
-- are added on top (db.farm.seen), so the list fills in from your own play too.
-- skill: the skill needed to gather it at all. Skinning skill comes from the mob's level
-- (level 1-10: 1, 11-20: (level - 10) x 10, above 20: level x 5). Fishing skill is
-- approximate: fish depend on the zone more than the skill.

local ADDON, APG = ...

APG.Data = APG.Data or {}

APG.Data.Gather = {
	Skinning = {
		{ item = 2934, skill = 1 },    -- Ruined Leather Scraps
		{ item = 2318, skill = 1 },    -- Light Leather
		{ item = 783, skill = 1 },     -- Light Hide
		{ item = 2319, skill = 100 },  -- Medium Leather
		{ item = 4232, skill = 100 },  -- Medium Hide
		{ item = 4234, skill = 150 },  -- Heavy Leather
		{ item = 4235, skill = 150 },  -- Heavy Hide
		{ item = 4304, skill = 200 },  -- Thick Leather
		{ item = 8169, skill = 200 },  -- Thick Hide
		{ item = 8170, skill = 250 },  -- Rugged Leather
		{ item = 8171, skill = 250 },  -- Rugged Hide
	},
	Mining = {
		{ item = 2770, skill = 1 },    -- Copper Ore
		{ item = 2835, skill = 1 },    -- Rough Stone
		{ item = 2771, skill = 65 },   -- Tin Ore
		{ item = 2836, skill = 65 },   -- Coarse Stone
		{ item = 2775, skill = 75 },   -- Silver Ore
		{ item = 2772, skill = 125 },  -- Iron Ore
		{ item = 2838, skill = 125 },  -- Heavy Stone
		{ item = 2776, skill = 155 },  -- Gold Ore
		{ item = 3858, skill = 175 },  -- Mithril Ore
		{ item = 7912, skill = 175 },  -- Solid Stone
		{ item = 7911, skill = 230 },  -- Truesilver Ore
		{ item = 10620, skill = 245 }, -- Thorium Ore
		{ item = 12365, skill = 245 }, -- Dense Stone
	},
	Herbalism = {
		{ item = 2447, skill = 1 },    -- Peacebloom
		{ item = 765, skill = 1 },     -- Silverleaf
		{ item = 2449, skill = 15 },   -- Earthroot
		{ item = 785, skill = 50 },    -- Mageroyal
		{ item = 2450, skill = 70 },   -- Briarthorn
		{ item = 3820, skill = 85 },   -- Stranglekelp
		{ item = 2453, skill = 100 },  -- Bruiseweed
		{ item = 3355, skill = 115 },  -- Wild Steelbloom
		{ item = 3369, skill = 120 },  -- Grave Moss
		{ item = 3356, skill = 125 },  -- Kingsblood
		{ item = 3357, skill = 150 },  -- Liferoot
		{ item = 3818, skill = 160 },  -- Fadeleaf
		{ item = 3821, skill = 170 },  -- Goldthorn
		{ item = 3358, skill = 185 },  -- Khadgar's Whisker
		{ item = 3819, skill = 195 },  -- Wintersbite
		{ item = 4625, skill = 205 },  -- Firebloom
		{ item = 8831, skill = 210 },  -- Purple Lotus
		{ item = 8836, skill = 220 },  -- Arthas' Tears
		{ item = 8838, skill = 230 },  -- Sungrass
		{ item = 8839, skill = 235 },  -- Blindweed
		{ item = 8845, skill = 245 },  -- Ghost Mushroom
		{ item = 8846, skill = 250 },  -- Gromsblood
		{ item = 13464, skill = 260 }, -- Golden Sansam
		{ item = 13463, skill = 270 }, -- Dreamfoil
		{ item = 13465, skill = 280 }, -- Mountain Silversage
		{ item = 13466, skill = 285 }, -- Plaguebloom
		{ item = 13467, skill = 290 }, -- Icecap
		{ item = 13468, skill = 300 }, -- Black Lotus
	},
	Fishing = {
		{ item = 6291, skill = 1 },    -- Raw Brilliant Smallfish
		{ item = 6303, skill = 1 },    -- Raw Slitherskin Mackerel
		{ item = 6289, skill = 1 },    -- Raw Longjaw Mud Snapper
		{ item = 6361, skill = 1 },    -- Raw Rainbow Fin Albacore
		{ item = 6317, skill = 25 },   -- Raw Loch Frenzy
		{ item = 6308, skill = 75 },   -- Raw Bristle Whisker Catfish
		{ item = 6358, skill = 75 },   -- Oily Blackmouth
		{ item = 6359, skill = 75 },   -- Firefin Snapper
		{ item = 6522, skill = 75 },   -- Deviate Fish
		{ item = 6362, skill = 150 },  -- Raw Rockscale Cod
		{ item = 8365, skill = 175 },  -- Raw Mithril Head Trout
		{ item = 4603, skill = 175 },  -- Raw Spotted Yellowtail
		{ item = 13754, skill = 225 }, -- Raw Glossy Mightfish
		{ item = 13758, skill = 225 }, -- Raw Redgill
		{ item = 13422, skill = 250 }, -- Stonescale Eel
		{ item = 13759, skill = 250 }, -- Raw Nightfin Snapper
		{ item = 13760, skill = 250 }, -- Raw Sunscale Salmon
		{ item = 13756, skill = 250 }, -- Raw Summer Bass
		{ item = 13755, skill = 250 }, -- Winter Squid
		{ item = 13889, skill = 250 }, -- Raw Whitescale Salmon
	},
}
