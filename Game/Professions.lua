-- Auctionator Profit Guide
-- Professions: reads recipes (and their materials) when a profession window opens, for the
-- crafting finder.
--   db.knownBy[character][recipeID] = true   recipes each of your characters knows
--   db.recipes[recipeID] = { id, name, profession, reagents = {{ item, count }}, creates = { item, min, max } }
-- Someone else's profession (a [Tailoring] link clicked in chat, a guild member's) adds its
-- recipes to db.recipes, for "all recipes", but never marks them as yours.
-- Tries the modern C_TradeSkillUI first, then the older GetTradeSkill* functions.

local ADDON, APG = ...

local Professions = {}
APG.Professions = Professions

-- This character, as a key: "Name - Ruleset".
function Professions:Character()
	local ok, name = pcall(UnitName, "player")
	name = ok and APG:Readable(name)
	if type(name) ~= "string" or name == "" then name = "?" end
	return name .. " - " .. APG.Market:Ruleset()
end

function Professions:CharacterName()
	return (self:Character():match("^(.-) %- ") or self:Character())
end

-- The recipes this character knows (a set), creating it if needed.
function Professions:Known()
	APG.db.knownBy = APG.db.knownBy or {}
	local char = self:Character()
	APG.db.knownBy[char] = APG.db.knownBy[char] or {}
	return APG.db.knownBy[char]
end

-- True when the open profession window is someone else's (a chat link, a guild member, an NPC).
function Professions:IsOthers()
	local TS = C_TradeSkillUI
	if type(TS) ~= "table" then return false end
	for _, fn in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting", "IsTradeSkillGuildMember" }) do
		if type(TS[fn]) == "function" then
			local ok, yes = pcall(TS[fn])
			if ok and APG:Readable(yes) == true then return true end
		end
	end
	return false
end

-- This character's professions: { [name] = skill level }, from GetProfessions.
function Professions:Mine()
	local out = {}
	if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return out end
	local list = { pcall(GetProfessions) }
	if not table.remove(list, 1) then return out end
	for i = 1, 7 do
		local index = APG:Number(list[i])
		if index then
			local ok, name, _, skill = pcall(GetProfessionInfo, index)
			name = ok and APG:Readable(name)
			if type(name) == "string" then out[name] = APG:Number(skill) or 1 end
		end
	end
	return out
end

local function readModern(known)
	local TS = C_TradeSkillUI
	if type(TS) ~= "table" or type(TS.GetAllRecipeIDs) ~= "function" then return 0 end
	local ok, ids = pcall(TS.GetAllRecipeIDs)
	if not ok or APG:IsSecret(ids) or type(ids) ~= "table" then return 0 end
	local profession
	if type(TS.GetBaseProfessionInfo) == "function" then
		local okP, info = pcall(TS.GetBaseProfessionInfo)
		profession = okP and type(info) == "table" and APG:Readable(info.professionName) or nil
	end
	local count = 0
	for _, id in ipairs(ids) do
		id = APG:Number(id)
		local okI, info = pcall(TS.GetRecipeInfo, id)
		if id and okI and type(info) == "table" and APG:Readable(info.learned) == true then
			local okS, s = pcall(TS.GetRecipeSchematic, id, false)
			if okS and type(s) == "table" then
				local reagents = {}
				for _, slot in ipairs(s.reagentSlotSchematics or {}) do
					local r = slot.reagents and slot.reagents[1]
					local item, need = r and APG:Number(r.itemID), APG:Number(slot.quantityRequired)
					-- Basic reagents only (type 1); optional and finishing reagents are skipped.
					if item and need and (slot.reagentType == nil or slot.reagentType == 1) then
						reagents[#reagents + 1] = { item = item, count = need }
					end
				end
				local product = APG:Number(s.outputItemID)
				if known then known[id] = true end
				APG.db.recipes[id] = {
					id = id, name = APG:Readable(info.name), profession = profession, reagents = reagents,
					creates = product and { item = product, min = APG:Number(s.quantityMin) or 1,
						max = APG:Number(s.quantityMax) or APG:Number(s.quantityMin) or 1 } or nil,
				}
				count = count + 1
			end
		end
	end
	return count
end

local function readLegacy(known)
	if type(GetNumTradeSkills) ~= "function" then return 0 end
	local ok, n = pcall(GetNumTradeSkills)
	n = ok and APG:Number(n) or 0
	local profession
	if type(GetTradeSkillLine) == "function" then
		local okL, name = pcall(GetTradeSkillLine)
		profession = okL and APG:Readable(name) or nil
	end
	local count = 0
	for i = 1, n do
		local okI, name, kind = pcall(GetTradeSkillInfo, i)
		name, kind = okI and APG:Readable(name), okI and APG:Readable(kind)
		if type(name) == "string" and kind ~= "header" then
			local okLink, link = pcall(GetTradeSkillItemLink, i)
			local product = okLink and APG.Items:IDFromLink(link)
			local okM, min, max = pcall(GetTradeSkillNumMade, i)
			local reagents = {}
			local okN, numReagents = pcall(GetTradeSkillNumReagents, i)
			for j = 1, (okN and APG:Number(numReagents) or 0) do
				local okR, _, _, need = pcall(GetTradeSkillReagentInfo, i, j)
				local okRL, rlink = pcall(GetTradeSkillReagentItemLink, i, j)
				local item = okRL and APG.Items:IDFromLink(rlink)
				need = okR and APG:Number(need)
				if item and need then reagents[#reagents + 1] = { item = item, count = need } end
			end
			if product then
				local id = "trade:" .. product
				if known then known[id] = true end
				APG.db.recipes[id] = {
					id = id, name = name, profession = profession, reagents = reagents,
					creates = { item = product, min = okM and APG:Number(min) or 1, max = okM and APG:Number(max) or 1 },
				}
				count = count + 1
			end
		end
	end
	return count
end

function Professions:Read()
	APG.db.recipes = APG.db.recipes or {}
	local known = not self:IsOthers() and self:Known() or nil
	local count = readModern(known)
	if count == 0 then count = readLegacy(known) end
	return count
end

------------------------------------------------------------------------------
-- Crafting and the ledger: each craft turns materials into the product (Ledger:Craft).
-- On the modern client a recipe's ID is the spell you cast to make it.
------------------------------------------------------------------------------

function Professions:Recipe(id)
	if type(id) ~= "number" then return nil end
	local r = APG.db.recipes and APG.db.recipes[id]
	if r then return r end
	for _, d in ipairs(APG.Data.Recipes or {}) do
		if d.id == id then return d end
	end
	return nil
end

local function made(r)
	return ((r.creates.min or 1) + (r.creates.max or r.creates.min or 1)) / 2
end

-- Materials of this character's recipes (all known recipes if it knows none yet): a set.
function Professions:Materials()
	local known, out = self:Known(), {}
	local any = next(known) ~= nil
	for _, r in ipairs(APG.Analyze:Recipes()) do
		if not any or known[r.id] then
			for _, reagent in ipairs(r.reagents or {}) do out[reagent.item] = true end
		end
	end
	return out
end

-- What one of a material costs now: its cheapest AH price, else what a vendor sells it for.
function Professions:MaterialPrice(itemID)
	local e = APG.History:Get(APG.Market:Key(), itemID)
	if e and e.last then return e.last end
	local v = APG.Analyze:VendorItems()[itemID]
	if v and v.price and v.price > 0 then return v.price / (v.per or 1) end
	return nil
end

-- What one crafted item costs in materials now (a recipe you know first), or nil.
function Professions:CraftCost(product)
	local known, best = self:Known(), nil
	for _, r in ipairs(APG.Analyze:Recipes()) do
		if r.creates and r.creates.item == product and (not best or known[r.id]) then best = r end
	end
	if not best then return nil end
	local cost = 0
	for _, reagent in ipairs(best.reagents or {}) do
		local unit = self:MaterialPrice(reagent.item)
		if not unit then return nil end
		cost = cost + unit * reagent.count
	end
	return cost / made(best)
end

function Professions:OnCast(spellID, now)
	local r = self:Recipe(spellID)
	if not (r and r.creates and r.creates.item) then return nil end
	return APG.Ledger:Craft(r.creates.item, made(r), r.reagents, now)
end

-- A recipe one of your characters knows that makes product, as { made, reagents }, or nil.
-- Crafts can happen on an alt and be sold on this character.
function Professions:YourRecipeFor(product)
	if type(product) ~= "number" then return nil end
	local mine = {}
	for _, known in pairs(APG.db.knownBy or {}) do
		for id in pairs(known) do mine[id] = true end
	end
	for _, r in ipairs(APG.Analyze:Recipes()) do
		if mine[r.id] and r.creates and r.creates.item == product and r.reagents and r.reagents[1] then
			return { made = made(r), reagents = r.reagents }
		end
	end
	return nil
end

-- How many of an item you have in your bags and bank, or nil.
function Professions:HeldCount(itemID)
	if not (C_Item and type(C_Item.GetItemCount) == "function") then return nil end
	local ok, n = pcall(C_Item.GetItemCount, itemID, true)
	return ok and APG:Number(n) or nil
end

APG.Ledger.inferRecipe = function(itemID) return Professions:YourRecipeFor(itemID) end
APG.Ledger.heldCount = function(itemID) return Professions:HeldCount(itemID) end
APG.Ledger.estimateMaterial = function(itemID) return Professions:MaterialPrice(itemID) end
APG.Ledger.estimateCost = function(itemID) return Professions:CraftCost(itemID) end

local frame = CreateFrame("Frame")
local handlers = {}
local queued = false

function handlers.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
	if APG.db and APG:Readable(unit) == "player" then
		spellID = APG:Number(spellID)
		if spellID then Professions:OnCast(spellID) end
	end
end

local function readSoon()
	if queued or not APG.db then return end
	queued = true
	C_Timer.After(0.5, function()
		queued = false
		local count = Professions:Read()
		if count > 0 then APG.Analyze:Run() end
	end)
end

handlers.TRADE_SKILL_SHOW = readSoon
handlers.TRADE_SKILL_LIST_UPDATE = readSoon

for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)

-- v0.2.1: recipes used to be one list for the whole account, and chat links added other
-- players' recipes to it. Start each character's list fresh; recipes stay for "all".
table.insert(APG.onLoad, function()
	if APG.db.known then
		APG.db.known = nil
		APG:Print("crafting now keeps each character's recipes apart. Open your profession windows once to relearn yours.")
	end
end)
