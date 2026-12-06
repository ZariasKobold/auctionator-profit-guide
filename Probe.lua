-- Auctionator Profit Guide
-- Probe: finds out what Forever's client lets an addon read before we build on it.
--   * which Auctionator.API.v1 calls exist, and what they return
--   * which auction house API is present (C_AuctionHouse or the older query style), and its events
--   * whether auction, merchant, mail, money, item, or profession values come back secret
--   * whether Auctionator keeps a separate price database for the neutral auction house
--   * the real AH cut, from sale invoices in the mailbox
-- Results are saved as plain text in AuctionatorProfitGuideDB.probe, so they can be read
-- from the SavedVariables file after a /reload. Raw values are never stored, only descriptions.

local ADDON, APG = ...

local Probe = {}
APG.Probe = Probe

local TEST_ITEM = 2589 -- Linen Cloth: sold on every AH, has a vendor price
local MAX_FIELDS = 16
local MAX_STRING = 60

-- What we want captured, in order, and what the player does to capture it.
Probe.SECTIONS = {
	{ key = "api",          todo = "type /apg probe" },
	{ key = "values",       todo = "type /apg probe" },
	{ key = "auctionHouse", todo = "open an auction house (a faction one, then a neutral one)" },
	{ key = "scan",         todo = "run Auctionator's full scan, then search for something" },
	{ key = "merchant",     todo = "talk to any vendor" },
	{ key = "mail",         todo = "open a mailbox (best with an AH sale or expired auction in it)" },
	{ key = "professions",  todo = "open a profession window" },
}

-- Events we listen for. Registering one the client doesn't know raises an error,
-- so each is tried on its own; the ones that fail tell us which AH API is present.
Probe.EVENTS = {
	"AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
	"REPLICATE_ITEM_LIST_UPDATE", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
	"COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
	"OWNED_AUCTIONS_UPDATED", "AUCTION_ITEM_LIST_UPDATE", "AUCTION_OWNED_LIST_UPDATE",
	"MERCHANT_SHOW", "MAIL_SHOW", "MAIL_INBOX_UPDATE",
	"TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "CRAFT_SHOW",
	"ITEM_DATA_LOAD_RESULT",
}

------------------------------------------------------------------------------
-- Describing values safely
------------------------------------------------------------------------------

local function isSecret(v) return APG:IsSecret(v) end

local function describe(v, depth)
	depth = depth or 0
	if isSecret(v) then
		local ok, t = pcall(type, v)
		return "SECRET<" .. (ok and tostring(t) or "?") .. ">"
	end
	local t = type(v)
	if t == "nil" then return "nil" end
	if t == "number" or t == "boolean" then return tostring(v) end
	if t == "string" then
		if #v > MAX_STRING then v = v:sub(1, MAX_STRING - 3) .. "..." end
		return '"' .. v:gsub("\n", " "):gsub("|", "||") .. '"'
	end
	if t == "table" then
		if depth >= 1 then return "table" end
		local keys = {}
		for k in pairs(v) do
			if not isSecret(k) then keys[#keys + 1] = k end
		end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		local parts = {}
		for i, k in ipairs(keys) do
			if i > MAX_FIELDS then
				parts[#parts + 1] = "+" .. (#keys - MAX_FIELDS) .. " more"
				break
			end
			parts[#parts + 1] = tostring(k) .. "=" .. describe(v[k], depth + 1)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return t
end
Probe.Describe = describe

-- Describes pcall's results without putting the values in a table.
local function results(ok, ...)
	if not ok then return "ERROR " .. describe((...)) end
	local n = select("#", ...)
	if n == 0 then return "(nothing)" end
	local parts = {}
	for i = 1, n do parts[i] = describe((select(i, ...))) end
	return table.concat(parts, ", ")
end

-- Calls fn safely and describes what came back.
local function call(fn, ...)
	if type(fn) ~= "function" then return "MISSING" end
	return results(pcall(fn, ...))
end
Probe.Call = call

local function readableNumber(v)
	v = APG:Readable(v)
	return type(v) == "number" and v or nil
end

local function functionNames(tbl)
	if type(tbl) ~= "table" or isSecret(tbl) then return "MISSING" end
	local names = {}
	for k, v in pairs(tbl) do
		if type(k) == "string" and type(v) == "function" then names[#names + 1] = k end
	end
	table.sort(names)
	return #names .. ": " .. table.concat(names, " ")
end

local function whichExist(names)
	local have, missing = {}, {}
	for _, name in ipairs(names) do
		if type(_G[name]) == "function" then have[#have + 1] = name else missing[#missing + 1] = name end
	end
	return "have " .. table.concat(have, " ") .. " | missing " .. table.concat(missing, " ")
end

local function priceDbKeys()
	local db = AUCTIONATOR_PRICE_DATABASE
	if type(db) ~= "table" or isSecret(db) then return "MISSING" end
	local keys = {}
	for k in pairs(db) do
		if type(k) == "string" then keys[#keys + 1] = '"' .. k .. '"' end
	end
	table.sort(keys)
	return table.concat(keys, ", ")
end

local function where()
	return describe(GetZoneText and GetZoneText()) .. " / " .. describe(GetSubZoneText and GetSubZoneText())
end

------------------------------------------------------------------------------
-- Saved sections: plain text lines, replaced by label
------------------------------------------------------------------------------

local function section(name, fresh)
	local probe = APG.db.probe
	local s = probe[name]
	if fresh or not s then
		s = { lines = {} }
		probe[name] = s
	end
	s.time = time and time() or 0
	s.where = where()
	s.combat = describe(InCombatLockdown and InCombatLockdown())
	return s
end

local function put(s, label, text)
	local line = label .. ": " .. text
	local prefix = label .. ": "
	for i, existing in ipairs(s.lines) do
		if existing:sub(1, #prefix) == prefix then
			s.lines[i] = line
			return
		end
	end
	s.lines[#s.lines + 1] = line
end
Probe.Put = put

function Probe:CountSecrets(s)
	local n = 0
	for _, line in ipairs(s.lines) do
		n = n + select(2, line:gsub("SECRET<", ""))
	end
	return n
end

------------------------------------------------------------------------------
-- Captures
------------------------------------------------------------------------------

local function testLink()
	if not (C_Item and C_Item.GetItemInfo) then return nil end
	local ok, _, link = pcall(C_Item.GetItemInfo, TEST_ITEM)
	link = ok and APG:Readable(link)
	return type(link) == "string" and link or nil
end

function Probe:CaptureApi()
	local s = section("api", true)
	put(s, "client", call(GetBuildInfo))
	put(s, "faction", call(UnitFactionGroup, "player"))
	put(s, "realm", call(GetRealmName))

	-- Auctionator's public API. Only lookups are called; nothing that changes lists or settings.
	local api = type(Auctionator) == "table" and type(Auctionator.API) == "table" and Auctionator.API.v1
	put(s, "Auctionator", describe(type(Auctionator)))
	put(s, "Auctionator.API.v1", functionNames(api))
	if type(api) == "table" then
		local link = testLink()
		local names = {}
		for k, v in pairs(api) do
			if type(k) == "string" and type(v) == "function" then names[#names + 1] = k end
		end
		table.sort(names)
		for _, name in ipairs(names) do
			if name:match("ByItemID$") then
				put(s, "v1." .. name .. "(Linen Cloth)", call(api[name], ADDON, TEST_ITEM))
			elseif name:match("ByItemLink$") and link then
				put(s, "v1." .. name .. "(Linen Cloth)", call(api[name], ADDON, link))
			end
		end
	end
	put(s, "Auctionator price DB keys", priceDbKeys())

	put(s, "C_AuctionHouse", functionNames(C_AuctionHouse))
	put(s, "legacy AH", whichExist({ "QueryAuctionItems", "GetAuctionItemInfo", "GetNumAuctionItems",
		"CanSendAuctionQuery", "GetAuctionItemLink", "CalculateAuctionDeposit", "GetAuctionDeposit",
		"StartAuction", "PlaceAuctionBid" }))
	put(s, "C_MerchantFrame", functionNames(C_MerchantFrame))
	put(s, "legacy merchant", whichExist({ "GetMerchantNumItems", "GetMerchantItemInfo",
		"GetMerchantItemLink", "GetMerchantItemID", "GetMerchantItemMaxStack", "BuyMerchantItem" }))
	put(s, "C_Mail", functionNames(C_Mail))
	put(s, "legacy mail", whichExist({ "GetInboxNumItems", "GetInboxHeaderInfo", "GetInboxInvoiceInfo",
		"GetInboxItem", "GetInboxItemLink" }))
	put(s, "C_TradeSkillUI", functionNames(C_TradeSkillUI))
	put(s, "legacy professions", whichExist({ "GetProfessions", "GetProfessionInfo", "GetNumTradeSkills",
		"GetTradeSkillInfo", "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo", "GetNumCrafts", "GetCraftInfo" }))
	put(s, "events ok", table.concat(self.eventsOk, " "))
	put(s, "events unknown", table.concat(self.eventsFailed, " "))
end

function Probe:CaptureValues()
	local s = section("values", true)
	put(s, "GetMoney", call(GetMoney))
	put(s, "InCombatLockdown", call(InCombatLockdown))
	local info = call(C_Item and C_Item.GetItemInfo, TEST_ITEM)
	put(s, "C_Item.GetItemInfo(Linen Cloth)", info)
	put(s, "GetItemInfo(Linen Cloth)", call(GetItemInfo, TEST_ITEM))
	put(s, "GetItemCount(Linen Cloth)", call(C_Item and C_Item.GetItemCount or GetItemCount, TEST_ITEM))
	if info:match("^nil") or info == "(nothing)" then
		put(s, "note", "item not cached yet; it will be filled in when it loads")
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, TEST_ITEM) end
	end

	put(s, "GetProfessions", call(GetProfessions))
	if type(GetProfessions) == "function" then
		local ok, a, b, c, d, e, f = pcall(GetProfessions)
		if ok then
			for i, index in ipairs({ readableNumber(a) or 0, readableNumber(b) or 0, readableNumber(c) or 0,
				readableNumber(d) or 0, readableNumber(e) or 0, readableNumber(f) or 0 }) do
				if index > 0 then put(s, "GetProfessionInfo #" .. i, call(GetProfessionInfo, index)) end
			end
		end
	end
end

function Probe:CaptureAuctionHouse()
	local s = section("auctionHouse", true)
	put(s, "faction", call(UnitFactionGroup, "player"))
	put(s, "map", call(C_Map and C_Map.GetBestMapForUnit, "player"))
	put(s, "AuctionHouseFrame", describe(type(AuctionHouseFrame)))
	put(s, "AuctionFrame (legacy)", describe(type(AuctionFrame)))
	put(s, "GetNumReplicateItems", call(C_AuctionHouse and C_AuctionHouse.GetNumReplicateItems))
	put(s, "Auctionator price DB keys", priceDbKeys())
	put(s, "GetMoney", call(GetMoney))

	-- One line per visit, so a faction and a neutral house can be compared.
	local probe = APG.db.probe
	probe.ahVisits = probe.ahVisits or { lines = {} }
	local visits = probe.ahVisits
	visits.time, visits.where = s.time, s.where
	table.insert(visits.lines, s.where .. " -> price DB keys " .. priceDbKeys())
	while #visits.lines > 10 do table.remove(visits.lines, 1) end
end

local function scanSection() return section("scan") end

function Probe:CaptureReplicate()
	local s = scanSection()
	local AH = C_AuctionHouse or {}
	put(s, "GetNumReplicateItems", call(AH.GetNumReplicateItems))
	put(s, "GetReplicateItemInfo(0)", call(AH.GetReplicateItemInfo, 0))
	put(s, "GetReplicateItemInfo(1)", call(AH.GetReplicateItemInfo, 1))
	put(s, "GetReplicateItemLink(0)", call(AH.GetReplicateItemLink, 0))
end

function Probe:CaptureBrowse()
	local s = scanSection()
	local AH = C_AuctionHouse or {}
	put(s, "GetNumBrowseResults", call(AH.GetNumBrowseResults))
	if type(AH.GetBrowseResults) == "function" then
		local ok, list = pcall(AH.GetBrowseResults)
		if ok and not isSecret(list) and type(list) == "table" then
			put(s, "browse result 1", describe(list[1]))
		else
			put(s, "browse result 1", ok and describe(list) or ("ERROR " .. describe(list)))
		end
	end
end

function Probe:CaptureCommodity(itemID)
	local s = scanSection()
	local AH = C_AuctionHouse or {}
	put(s, "commodity itemID", describe(itemID))
	put(s, "GetNumCommoditySearchResults", call(AH.GetNumCommoditySearchResults, itemID))
	put(s, "GetCommoditySearchResultInfo(1)", call(AH.GetCommoditySearchResultInfo, itemID, 1))
end

function Probe:CaptureItemSearch(itemKey)
	local s = scanSection()
	local AH = C_AuctionHouse or {}
	put(s, "item search key", describe(itemKey))
	put(s, "GetNumItemSearchResults", call(AH.GetNumItemSearchResults, itemKey))
	put(s, "GetItemSearchResultInfo(1)", call(AH.GetItemSearchResultInfo, itemKey, 1))
end

function Probe:CaptureLegacyList()
	local s = scanSection()
	put(s, "GetNumAuctionItems(list)", call(GetNumAuctionItems, "list"))
	put(s, "GetAuctionItemInfo(list, 1)", call(GetAuctionItemInfo, "list", 1))
	put(s, "GetAuctionItemLink(list, 1)", call(GetAuctionItemLink, "list", 1))
end

function Probe:CaptureOwned()
	local s = scanSection()
	put(s, "GetNumOwnedAuctions", call(C_AuctionHouse and C_AuctionHouse.GetNumOwnedAuctions))
	put(s, "GetOwnedAuctionInfo(1)", call(C_AuctionHouse and C_AuctionHouse.GetOwnedAuctionInfo, 1))
	put(s, "GetNumAuctionItems(owner)", call(GetNumAuctionItems, "owner"))
end

function Probe:CaptureMerchant()
	local s = section("merchant", true)
	put(s, "vendor", call(UnitName, "npc"))
	put(s, "GetMerchantNumItems", call(GetMerchantNumItems))
	local count = 3
	if type(GetMerchantNumItems) == "function" then
		local ok, n = pcall(GetMerchantNumItems)
		count = math.min(3, ok and readableNumber(n) or 3)
	end
	for i = 1, count do
		put(s, "GetMerchantItemInfo(" .. i .. ")", call(GetMerchantItemInfo, i))
		put(s, "C_MerchantFrame.GetItemInfo(" .. i .. ")", call(C_MerchantFrame and C_MerchantFrame.GetItemInfo, i))
		put(s, "GetMerchantItemID(" .. i .. ")", call(GetMerchantItemID, i))
		put(s, "GetMerchantItemLink(" .. i .. ")", call(GetMerchantItemLink, i))
		put(s, "GetMerchantItemMaxStack(" .. i .. ")", call(GetMerchantItemMaxStack, i))
	end
	put(s, "GetMoney", call(GetMoney))
end

function Probe:CaptureMail()
	local s = section("mail", true)
	put(s, "GetInboxNumItems", call(GetInboxNumItems))
	local count = 5
	if type(GetInboxNumItems) == "function" then
		local ok, n = pcall(GetInboxNumItems)
		count = math.min(5, ok and readableNumber(n) or 0)
	end
	for i = 1, count do
		put(s, "GetInboxHeaderInfo(" .. i .. ")", call(GetInboxHeaderInfo, i))
		put(s, "GetInboxInvoiceInfo(" .. i .. ")", call(GetInboxInvoiceInfo, i))
		-- A sale invoice gives the price and the house's cut: that's the real fee.
		if type(GetInboxInvoiceInfo) == "function" then
			local ok, kind, _, _, bid, _, deposit, consignment = pcall(GetInboxInvoiceInfo, i)
			kind, bid, consignment = ok and APG:Readable(kind), readableNumber(bid), readableNumber(consignment)
			deposit = readableNumber(deposit)
			if kind == "seller" and bid and bid > 0 and consignment then
				put(s, "AH cut (mail " .. i .. ")", string.format("%.1f%% of %d copper, deposit %s",
					consignment / bid * 100, bid, tostring(deposit)))
			end
		end
	end
end

function Probe:CaptureProfessions()
	local s = section("professions", true)
	put(s, "GetProfessions", call(GetProfessions))
	local TS = C_TradeSkillUI
	if type(TS) == "table" then
		put(s, "GetBaseProfessionInfo", call(TS.GetBaseProfessionInfo))
		put(s, "GetChildProfessionInfo", call(TS.GetChildProfessionInfo))
		if type(TS.GetAllRecipeIDs) == "function" then
			local ok, ids = pcall(TS.GetAllRecipeIDs)
			if ok and not isSecret(ids) and type(ids) == "table" then
				put(s, "recipe count", tostring(#ids))
				local id = ids[1]
				if id ~= nil then
					put(s, "first recipe id", describe(id))
					put(s, "GetRecipeInfo", call(TS.GetRecipeInfo, id))
					put(s, "GetRecipeSchematic", call(TS.GetRecipeSchematic, id, false))
				end
			else
				put(s, "GetAllRecipeIDs", ok and describe(ids) or ("ERROR " .. describe(ids)))
			end
		end
	end
	-- The older tradeskill API, in case that's what Forever uses.
	put(s, "GetNumTradeSkills", call(GetNumTradeSkills))
	for i = 1, 2 do
		put(s, "GetTradeSkillInfo(" .. i .. ")", call(GetTradeSkillInfo, i))
		put(s, "GetTradeSkillItemLink(" .. i .. ")", call(GetTradeSkillItemLink, i))
		put(s, "GetTradeSkillNumReagents(" .. i .. ")", call(GetTradeSkillNumReagents, i))
		put(s, "GetTradeSkillReagentInfo(" .. i .. ", 1)", call(GetTradeSkillReagentInfo, i, 1))
	end
end

function Probe:CaptureCraft()
	local s = section("professions")
	put(s, "GetNumCrafts", call(GetNumCrafts))
	put(s, "GetCraftInfo(1)", call(GetCraftInfo, 1))
end

------------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
Probe.frame = frame
Probe.eventsOk, Probe.eventsFailed = {}, {}

local handlers = {}
local function capture(method, ...)
	if not APG.db then return end
	local ok, err = pcall(Probe[method], Probe, ...)
	if not ok then
		local s = section("errors")
		put(s, method, describe(err))
	end
end

handlers.AUCTION_HOUSE_SHOW = function() capture("CaptureAuctionHouse") end
handlers.REPLICATE_ITEM_LIST_UPDATE = function() capture("CaptureReplicate") end
handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function() capture("CaptureBrowse") end
handlers.COMMODITY_SEARCH_RESULTS_UPDATED = function(itemID) capture("CaptureCommodity", itemID) end
handlers.ITEM_SEARCH_RESULTS_UPDATED = function(itemKey) capture("CaptureItemSearch", itemKey) end
handlers.AUCTION_ITEM_LIST_UPDATE = function() capture("CaptureLegacyList") end
handlers.OWNED_AUCTIONS_UPDATED = function() capture("CaptureOwned") end
handlers.AUCTION_OWNED_LIST_UPDATE = function() capture("CaptureOwned") end
handlers.MERCHANT_SHOW = function() capture("CaptureMerchant") end
handlers.MAIL_INBOX_UPDATE = function() capture("CaptureMail") end
handlers.TRADE_SKILL_SHOW = function() capture("CaptureProfessions") end
handlers.TRADE_SKILL_LIST_UPDATE = function() capture("CaptureProfessions") end
handlers.CRAFT_SHOW = function() capture("CaptureCraft") end
handlers.ITEM_DATA_LOAD_RESULT = function(itemID)
	if APG:Readable(itemID) == TEST_ITEM and APG.db and APG.db.probe.values then capture("CaptureValues") end
end

for _, event in ipairs(Probe.EVENTS) do
	if pcall(frame.RegisterEvent, frame, event) then
		table.insert(Probe.eventsOk, event)
	else
		table.insert(Probe.eventsFailed, event)
	end
end
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)

------------------------------------------------------------------------------
-- /apg probe
------------------------------------------------------------------------------

local function printLong(line)
	for i = 1, #line, 230 do print("  " .. line:sub(i, i + 229)) end
end

function Probe:Summary()
	local probe = APG.db.probe
	APG:Print("probe results:")
	for _, info in ipairs(self.SECTIONS) do
		local s = probe[info.key]
		if s then
			print(string.format("  |cff33ff99done|r %s: %d lines, %d secret values (%s)",
				info.key, #s.lines, self:CountSecrets(s), s.where or "?"))
		else
			print(string.format("  |cffff9933todo|r %s: %s", info.key, info.todo))
		end
	end
	if probe.ahVisits then print("  AH visits: " .. #probe.ahVisits.lines .. " (see /apg probe ahVisits)") end
	if probe.errors then print("  |cffff3333errors|r: see /apg probe errors") end
	print("  Details: /apg probe <section>. When everything is done, /reload to save the results.")
end

function Probe:Show(name)
	local s = APG.db.probe[name]
	if not s then
		APG:Print("no section %q yet.", name)
		return
	end
	APG:Print("%s (%s, combat %s):", name, s.where or "?", s.combat or "?")
	for _, line in ipairs(s.lines) do printLong(line) end
end

APG.commands.probe = function(rest)
	if not APG.db then return end
	rest = (rest or ""):match("^(%S*)") or ""
	if rest == "reset" then
		wipe(APG.db.probe)
		APG:Print("probe results cleared.")
	elseif rest ~= "" then
		Probe:Show(rest)
	else
		capture("CaptureApi")
		capture("CaptureValues")
		Probe:Summary()
	end
end

function APG:OnLoaded()
	self:Print("v%s loaded. This build is a probe: type /apg probe to start.", self.version)
end
