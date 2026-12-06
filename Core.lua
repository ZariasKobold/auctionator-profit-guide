-- Auctionator Profit Guide
-- Core: namespace, saved variables, the /apg command, and secret-value helpers.

-- Globals this addon creates, on purpose (everything else lives on the namespace APG):
--   AuctionatorProfitGuideDB                       saved variables
--   SLASH_AUCTIONATORPROFITGUIDE1/2, SlashCmdList  the /apg command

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

-- Slash subcommands: modules add APG.commands[name] = function(rest) ... end
APG.commands = {}

local function showHelp()
	APG:Print("v%s commands:", APG.version)
	print("  /apg probe            run the probe and show what it has found")
	print("  /apg probe <section>  show one section in full")
	print("  /apg probe reset      clear the probe's results")
end

SLASH_AUCTIONATORPROFITGUIDE1 = "/apg"
SLASH_AUCTIONATORPROFITGUIDE2 = "/profitguide"
SlashCmdList.AUCTIONATORPROFITGUIDE = function(input)
	local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	local handler = APG.commands[cmd]
	if handler then handler(rest) else showHelp() end
end

-- Saved variables, ready from ADDON_LOADED on.
local frame = CreateFrame("Frame")
local handlers = {}

function handlers.ADDON_LOADED(name)
	if name ~= ADDON then return end
	AuctionatorProfitGuideDB = AuctionatorProfitGuideDB or {}
	APG.db = AuctionatorProfitGuideDB
	APG.db.probe = APG.db.probe or {}
	frame:UnregisterEvent("ADDON_LOADED")
	if APG.OnLoaded then APG:OnLoaded() end
end

frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)
