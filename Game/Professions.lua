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

local frame = CreateFrame("Frame")
local handlers = {}
local queued = false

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
