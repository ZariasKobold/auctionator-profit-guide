-- Auctionator Profit Guide
-- Professions: reads the recipes you know (and their materials) when you open a profession
-- window, for the crafting finder.
--   db.known[recipeID] = true
--   db.recipes[recipeID] = { id, name, profession, reagents = {{ item, count }}, creates = { item, min, max } }
-- Tries the modern C_TradeSkillUI first, then the older GetTradeSkill* functions.

local ADDON, APG = ...

local Professions = {}
APG.Professions = Professions

local function readModern()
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
				APG.db.known[id] = true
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

local function readLegacy()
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
				APG.db.known[id] = true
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
	APG.db.known = APG.db.known or {}
	APG.db.recipes = APG.db.recipes or {}
	local count = readModern()
	if count == 0 then count = readLegacy() end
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
