-- Auctionator Profit Guide
-- FarmTracker: a small floating box while a farming session runs, so you can see how it's
-- going (and stop it) wherever you are. Drag it anywhere; its spot is saved. Updates every
-- few seconds only while a session runs.
-- Also adds "Profit Guide" to the addons menu by the minimap: click to open the panel,
-- right-click to start or stop farming.

local ADDON, APG = ...

local Tracker = {}
APG.FarmTracker = Tracker

local TICK = 5 -- seconds between updates while farming

local function text(parent, font, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH(justify or "LEFT")
	return fs
end

function Tracker:Build()
	if self.frame then return self.frame end
	local f = CreateFrame("Frame", nil, UIParent)
	self.frame = f
	f:SetSize(230, 62)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(frame)
		frame:StopMovingOrSizing()
		local point, _, relPoint, x, y = frame:GetPoint()
		APG.db.farmTracker = { point = point, relPoint = relPoint, x = x, y = y }
	end)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.7)

	f.title = text(f, "GameFontNormalSmall")
	f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -6)
	f.title:SetWidth(150)
	f.title:SetWordWrap(false)
	f.line1 = text(f)
	f.line1:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
	f.line2 = text(f)
	f.line2:SetPoint("TOPLEFT", f.line1, "BOTTOMLEFT", 0, -3)

	local stop = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	stop:SetSize(60, 20)
	stop:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -5)
	stop:SetText("Stop")
	stop:SetScript("OnClick", function() APG.Farm:Toggle() end)

	local open = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	open:SetSize(60, 20)
	open:SetPoint("TOPRIGHT", stop, "BOTTOMRIGHT", 0, -2)
	open:SetText("Details")
	open:SetScript("OnClick", function() Tracker:ShowReport(nil) end)

	f:SetScript("OnEnter", function(frame)
		if not GameTooltip then return end
		GameTooltip:SetOwner(frame, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Farming session", 1, 0.82, 0)
		GameTooltip:AddLine("Loot is counted at its AH value after the cut, or vendor price if more. Drag to move.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

	local pos = APG.db.farmTracker
	if pos and pos.point then
		f:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
	else
		f:SetPoint("TOP", UIParent, "TOP", 0, -120)
	end
	f:Hide()
	return f
end

-- The three lines of text for a running session.
function Tracker:Lines(now)
	local s = APG.Farm:Current()
	if not s then return nil end
	local st = APG.Farm:Stats(s, now)
	local mins = math.floor(st.secs / 60)
	local time = mins >= 60 and string.format("%dh %dm", math.floor(mins / 60), mins % 60) or (mins .. "m")
	return "Farming: " .. (st.zone or "?"),
		string.format("%s  |  loot %s", time, APG:Money(st.value, true)),
		st.perHour and string.format("%s an hour", APG:Money(st.perHour, true)) or "gold per hour after a minute"
end

function Tracker:Update()
	if not APG.db then return end
	local title, line1, line2 = self:Lines()
	if not title then
		if self.frame then self.frame:Hide() end
		self:StopTicker()
		return
	end
	local f = self:Build()
	f.title:SetText(title)
	f.line1:SetText(line1)
	f.line2:SetText(line2)
	f:Show()
	self:StartTicker()
end

function Tracker:StartTicker()
	if self.ticker or not C_Timer then return end
	if C_Timer.NewTicker then
		self.ticker = C_Timer.NewTicker(TICK, function() Tracker:Update() end)
	end
end

function Tracker:StopTicker()
	if self.ticker and self.ticker.Cancel then self.ticker:Cancel() end
	self.ticker = nil
end

-- Opens the Gather tab's session view: the running session, or a finished one's report
-- (index into db.farm.sessions; nil shows the running or latest one).
function Tracker:ShowReport(index)
	APG.Panel.farmSession = index
	self:OpenGather()
end

function Tracker:OpenGather()
	local P = APG.Panel
	P.filter, P.offset = "gather", 0
	P.view.gather = "session"
	local f = P:Build()
	if not f:IsShown() then f:Show() end
	P:Refresh()
end

-- Addons menu by the minimap (AddonCompartmentFrame, in the modern UI).
function Tracker:RegisterCompartment()
	local acf = AddonCompartmentFrame
	if type(acf) ~= "table" or type(acf.RegisterAddon) ~= "function" then return false end
	return pcall(acf.RegisterAddon, acf, {
		text = "Profit Guide",
		icon = "Interface\\Icons\\INV_Misc_Coin_01",
		notCheckable = true,
		func = function(_, input)
			local button = type(input) == "table" and input.buttonName or nil
			if button == "RightButton" then APG.Farm:Toggle() else APG.Panel:Toggle() end
		end,
		funcOnEnter = function(button)
			if not GameTooltip then return end
			GameTooltip:SetOwner(button, "ANCHOR_LEFT")
			GameTooltip:SetText("Profit Guide", 1, 0.82, 0)
			GameTooltip:AddLine("Click: open the Profit panel", 1, 1, 1)
			GameTooltip:AddLine(APG.Farm:Current() and "Right-click: stop farming" or "Right-click: start a farming session", 1, 1, 1)
			GameTooltip:Show()
		end,
		funcOnLeave = function() if GameTooltip then GameTooltip:Hide() end end,
	})
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("LOOT_CLOSED")
frame:SetScript("OnEvent", function() Tracker:Update() end)

table.insert(APG.onLoad, function()
	Tracker:RegisterCompartment()
	Tracker:Update() -- a session still running from before a reload
end)
