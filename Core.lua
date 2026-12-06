-- Auctionator Profit Guide
-- Core: namespace, saved variables, settings, the /apg command, and shared helpers.

-- Globals this addon creates, on purpose (everything else lives on the namespace APG):
--   AuctionatorProfitGuideDB                       saved variables
--   SLASH_AUCTIONATORPROFITGUIDE1/2, SlashCmdList  the /apg command
--   AuctionatorProfitGuideFrame                    the Profit panel (named so Escape closes it)
--   AuctionatorProfitGuideAPI                      read-only price API for other addons (API.lua)

local ADDON, APG = ...

APG.version = C_AddOns and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
APG.name = ADDON

local PREFIX = "|cffffd100Profit Guide|r "

function APG:Print(fmt, ...)
	local msg = select("#", ...) > 0 and string.format(fmt, ...) or fmt
	print(PREFIX .. msg)
end

-- Secret values (Midnight-era addon restrictions, active on Forever) can be passed around
-- but not compared, truth-tested, printed, or used as table keys. Check before using one.
local function isSecret(value)
	return type(issecretvalue) == "function" and issecretvalue(value) == true
end
APG.IsSecret = function(_, value) return isSecret(value) end

-- True when a value exists and can be read.
function APG:IsUsable(value)
	return value ~= nil and not isSecret(value)
end

-- The value itself when readable, otherwise nil.
function APG:Readable(value)
	if isSecret(value) then return nil end
	return value
end

-- A readable number, or nil.
function APG:Number(value)
	value = self:Readable(value)
	return type(value) == "number" and value or nil
end

function APG:Now()
	return time and time() or 0
end

-- 123456 -> "12g 34s 56c". Negative amounts get a minus sign.
-- short: drop the copper once there's gold (for tight table columns).
function APG:Money(copper, short)
	copper = math.floor((copper or 0) + 0.5)
	local sign = copper < 0 and "-" or ""
	copper = math.abs(copper)
	if short and copper >= 10000 then copper = copper - copper % 100 end
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = g .. "g" end
	if s > 0 or (g > 0 and c > 0) then parts[#parts + 1] = s .. "s" end
	if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
	return sign .. table.concat(parts, " ")
end

------------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------------

APG.DEFAULTS = {
	-- The auction house's cut of each sale. Guides say 5% at faction houses and 15% at the
	-- neutral one; the probe measures it from sale invoices. Change with /apg cut.
	cut = { faction = 0.05, neutral = 0.15 },
	deposit = 0,             -- deposit per listing, in copper (reportedly 1 copper on Forever)
	minProfit = 100,         -- hide opportunities worth less than this, in copper
	underpriced = 0.30,      -- "underpriced" = at least this far below the 7-day median
	historyDays = 30,        -- days of price history to keep
	goal = 0,                -- weekly profit goal in copper (0: none). Set with /apg goal.
	-- Craft tab filter: only this character's recipes, and professions to hide by name.
	craft = { mine = true, hide = {} },
	-- Noise filter on every opportunity tab: hide items with no sign of selling (tracked
	-- 2+ days, no listings gone), and anything below this confidence (0 to 1).
	noise = { hideDead = true, minSure = 0 },
}

-- "12g 50s", "50s", "3g", "120c", or a plain number of gold -> copper (or nil).
function APG:ParseMoney(text)
	if type(text) ~= "string" then return nil end
	text = text:lower():gsub("%s", "")
	if text == "" then return nil end
	if text:match("^[%d%.]+$") then return math.floor(tonumber(text) * 10000 + 0.5) end
	local total, rest = 0, text
	for amount, unit in text:gmatch("([%d%.]+)([gsc])") do
		local n = tonumber(amount)
		if not n then return nil end
		total = total + n * (unit == "g" and 10000 or unit == "s" and 100 or 1)
	end
	rest = rest:gsub("[%d%.]+[gsc]", "")
	if rest ~= "" then return nil end
	return math.floor(total + 0.5)
end

local function applyDefaults(target, defaults)
	for k, v in pairs(defaults) do
		if type(v) == "table" then
			if type(target[k]) ~= "table" then target[k] = {} end
			applyDefaults(target[k], v)
		elseif target[k] == nil then
			target[k] = v
		end
	end
end

function APG:Setting(key)
	local s = self.db and self.db.settings
	if s and s[key] ~= nil then return s[key] end
	return self.DEFAULTS[key]
end

------------------------------------------------------------------------------
-- Slash commands: modules add APG.commands[name] = { run = fn(rest), help = "..." }
------------------------------------------------------------------------------

APG.commands = {}
APG.commandOrder = {}

function APG:AddCommand(name, help, run)
	self.commands[name] = { run = run, help = help }
	table.insert(self.commandOrder, name)
end

local function showHelp()
	APG:Print("v%s commands:", APG.version)
	print("  /apg                  open or close the Profit panel")
	for _, name in ipairs(APG.commandOrder) do
		print(string.format("  /apg %-16s %s", name, APG.commands[name].help))
	end
end

SLASH_AUCTIONATORPROFITGUIDE1 = "/apg"
SLASH_AUCTIONATORPROFITGUIDE2 = "/profitguide"
SlashCmdList.AUCTIONATORPROFITGUIDE = function(input)
	if not APG.db then return end
	local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	if cmd == "" and APG.Panel then
		APG.Panel:Toggle()
		return
	end
	local entry = APG.commands[cmd]
	if entry then entry.run(rest) else showHelp() end
end

APG:AddCommand("cut", "faction|neutral <percent>: set the AH cut", function(rest)
	local house, pct = rest:match("^(%a+)%s+([%d%.]+)")
	pct = tonumber(pct)
	if (house == "faction" or house == "neutral") and pct and pct >= 0 and pct < 100 then
		APG.db.settings.cut[house] = pct / 100
		APG:Print("%s AH cut set to %s%%.", house, pct)
	else
		APG:Print("cut: faction %s%%, neutral %s%%. Change with /apg cut neutral 15",
			APG:Setting("cut").faction * 100, APG:Setting("cut").neutral * 100)
	end
end)

APG:AddCommand("goal", "<gold>: set a weekly profit goal (0 to turn it off)", function(rest)
	local copper = APG:ParseMoney(rest)
	if copper then APG.db.settings.goal = copper end
	local goal = APG:Setting("goal")
	if goal > 0 then
		APG:Print("weekly profit goal: %s. Progress is on the ledger's Summary.", APG:Money(goal))
	else
		APG:Print("no weekly goal set. Set one with /apg goal 50g")
	end
end)

APG:AddCommand("minprofit", "<copper>: hide smaller opportunities", function(rest)
	local n = tonumber(rest)
	if n and n >= 0 then APG.db.settings.minProfit = n end
	APG:Print("showing opportunities worth at least %s.", APG:Money(APG:Setting("minProfit")))
end)

------------------------------------------------------------------------------
-- Loading: modules add functions to APG.onLoad; they run once saved variables are ready.
------------------------------------------------------------------------------

APG.onLoad = {}

local frame = CreateFrame("Frame")
local handlers = {}

function handlers.ADDON_LOADED(name)
	if name ~= ADDON then return end
	AuctionatorProfitGuideDB = AuctionatorProfitGuideDB or {}
	local db = AuctionatorProfitGuideDB
	db.settings = db.settings or {}
	applyDefaults(db.settings, APG.DEFAULTS)
	db.probe = db.probe or {}
	APG.db = db
	APG.session = { start = APG:Now() } -- this play session, for profit per hour
	frame:UnregisterEvent("ADDON_LOADED")
	for _, fn in ipairs(APG.onLoad) do fn() end
end

frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)
