local function Secret(v) -- chat hidden by the game (or faked by /cc secret)
  if CopyCatFakeSecret and CopyCatFakeSecret > GetTime() then return true end
  return issecretvalue ~= nil and issecretvalue(v) == true
end
-- Postmark: pending AH sale mail tracker for WoW Forever
local ADDON = ...
local DELAY = 3600          -- AH sale mail arrives after 1 hour
local CUT = 0.05            -- standard faction AH cut

local f = CreateFrame("Frame")
local db
local postedDeposits = {}   -- [itemName] = deposit per auction, captured at post time
local ownerSnapshot = {}    -- [itemName] = { price=, exact= } from owner list

-- ---------- helpers ----------
local function money(c)
  c = floor(c or 0)
  local g, s, cc = floor(c / 10000), floor(c / 100) % 100, c % 100
  local G = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
  local S = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
  local C = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
  local out = {}
  if g > 0 then out[#out + 1] = g .. G end
  if g > 0 or s > 0 then out[#out + 1] = s .. S end
  out[#out + 1] = cc .. C
  return table.concat(out, " ")
end

local function prune()
  local now = time()
  for i = #db.pending, 1, -1 do
    if db.pending[i].arrives <= now then table.remove(db.pending, i) end
  end
end

local function totals()
  local sum, estimate = 0, false
  for _, p in ipairs(db.pending) do
    sum = sum + p.amount
    if not p.exact then estimate = true end
  end
  return sum, estimate
end

-- Build pattern from the game's own string: "A buyer has been found for your auction of %s."
local soldPattern
do
  local s = ERR_AUCTION_SOLD_S or "A buyer has been found for your auction of %s."
  s = s:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)")
  soldPattern = "^" .. s .. "$"
end

-- ---------- icon ----------
local btn = CreateFrame("Button", "PostmarkMinimapButton", Minimap)
btn:SetSize(24, 20)
btn:SetFrameStrata("HIGH")
btn:SetFrameLevel(Minimap:GetFrameLevel() + 8)
local icon = btn:CreateTexture(nil, "ARTWORK")
icon:SetPoint("CENTER")
-- match WoW Forever's own mail icon (envelope with red wax seal)
local okAtlas = icon.SetAtlas and pcall(icon.SetAtlas, icon, "ui-hud-minimap-mail-up", true)
if okAtlas and icon:GetAtlas() then
  icon:SetSize(21, 16)
else
  icon:SetTexture("Interface\\Icons\\INV_Letter_15")
  icon:SetSize(18, 18)
end
icon:SetAlpha(0.5)
local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
label:SetPoint("TOP", btn, "BOTTOM", 0, 1)
label:SetText("")
label:SetTextColor(0.8, 0.8, 0.8)
btn:Hide()

local function realMailFrame()
  local ic = MinimapCluster and MinimapCluster.IndicatorFrame
  return (ic and ic.MailFrame) or MiniMapMailFrame or (MinimapCluster and MinimapCluster.MailFrame)
end

-- copy the exact texture the game's own mail button uses
local function copyRealIcon(real)
  local tex = real.Icon or real.MailIcon or real.icon
  if not (tex and tex.GetTexture) then
    for _, r in ipairs({ real:GetRegions() }) do
      if r.GetObjectType and r:GetObjectType() == "Texture" and (r:GetAtlas() or r:GetTexture()) then
        tex = r; break
      end
    end
  end
  if not tex then return end
  local atlas = tex.GetAtlas and tex:GetAtlas()
  if atlas then
    icon:SetAtlas(atlas)
  else
    icon:SetTexture(tex:GetTexture())
    icon:SetTexCoord(tex:GetTexCoord())
  end
  local w, h = tex:GetSize()
  if w and w > 0 then icon:SetSize(w, h) end
end

local function anchorIcon()
  btn:ClearAllPoints()
  local real = realMailFrame()
  if real then pcall(copyRealIcon, real) end
  if real then
    local realShowing = (HasNewMail and HasNewMail()) or (real.IsShown and real:IsShown())
    if realShowing then
      -- real mail is waiting: sit just to the right of the real envelope
      btn:SetPoint("LEFT", real, "RIGHT", 2, 0)
    else
      -- sit exactly where WoW Forever's own mail icon shows
      btn:SetPoint("CENTER", real, "CENTER", 0, 0)
    end
    return
  end
  -- fallback: just under the zone name above the minimap
  local zone = (MinimapCluster and MinimapCluster.ZoneTextButton) or MinimapZoneTextButton
  if zone then btn:SetPoint("TOPLEFT", zone, "BOTTOMLEFT", 4, -2)
  else btn:SetPoint("TOPLEFT", Minimap, "TOPLEFT", 0, 18) end
end

local function nextArrival()
  local soonest
  for _, p in ipairs(db.pending) do
    if not soonest or p.arrives < soonest then soonest = p.arrives end
  end
  return soonest and max(soonest - time(), 0)
end

local function timeText(sec)
  if sec >= 60 then return format("%dm", ceil(sec / 60)) end
  return format("%ds", sec)
end

-- Colossus Bar shows Postmark in its bar; hide the minimap ghost while that module is on
local function colossusShowsPostmark()
  local cb = _G.ColossusBar
  if not cb then return false end
  local b = cb.buttons and cb.buttons["Colossus: Postmark"]
  if b then return b:IsShown() end
  local cfg = ColossusBarDB and ColossusBarDB.plugins and ColossusBarDB.plugins["Colossus: Postmark"]
  if cfg then return cfg.show and true or false end
  return false
end

local function refresh()
  if not db then return end
  prune()
  local left = nextArrival()
  label:SetText(left and timeText(left) or "")
  if #db.pending > 0 and not colossusShowsPostmark() then
    anchorIcon()
    btn:Show()
  else
    btn:Hide()
  end
end

btn:SetScript("OnEnter", function(self)
  local sum, est = totals()
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
  GameTooltip:AddLine("Pending AH mail")
  GameTooltip:AddLine((est and "~" or "") .. money(sum), 1, 1, 1)
  local left = nextArrival()
  if left then GameTooltip:AddLine("Next mail in " .. timeText(left), 0.9, 0.8, 0.5) end
  GameTooltip:AddLine("Right-click: sales history", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end)
btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
btn:SetScript("OnClick", function(_, button)
  if button == "RightButton" and PostmarkToggleHistory then PostmarkToggleHistory() end
end)


-- ---------- AH data capture ----------
local AH = C_AuctionHouse

local function itemNameFromKeyOrLink(a)
  if a.itemLink then
    local n = a.itemLink:match("%[(.-)%]")
    if n then return n end
  end
  if a.itemKey and a.itemKey.itemID then
    return (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(a.itemKey.itemID))
      or (GetItemInfo and GetItemInfo(a.itemKey.itemID))
  end
end

local function recordSnapshot(name, price, exact)
  ownerSnapshot[name] = { price = price, exact = exact }
  if exact then
    local now = time()
    for _, h in ipairs(db.history) do
      if h.item == name and not h.exact and h.arrives > now then
        h.amount = price - floor(price * CUT) + (db.deposits[name] or 0)
        h.exact = db.deposits[name] ~= nil
        break
      end
    end
    for _, p in ipairs(db.pending) do
      if p.item == name and not p.exact then
        p.amount = price - floor(price * CUT) + (p.deposit or 0)
        p.exact = p.deposit ~= nil
        break
      end
    end
  end
end

local function scanOwner()
  if AH and AH.GetNumOwnedAuctions and AH.GetOwnedAuctionInfo then
    local n = AH.GetNumOwnedAuctions() or 0
    for i = 1, n do
      local a = AH.GetOwnedAuctionInfo(i)
      if a then
        local name = itemNameFromKeyOrLink(a)
        if name then
          local qty = a.quantity or 1
          if a.status == 1 then
            -- on a sold auction the game already gives the TOTAL for that sale
            -- (Auctionator's "Incoming Amount"); don't multiply by quantity
            local price = (a.buyoutAmount and a.buyoutAmount > 0 and a.buyoutAmount)
              or (a.bidAmount and a.bidAmount > 0 and a.bidAmount) or 0
            if PostmarkApplySold then PostmarkApplySold(name, a.auctionID, price, qty) end
          else
            local price = (a.buyoutAmount and a.buyoutAmount > 0 and a.buyoutAmount * qty) or a.bidAmount or 0
            recordSnapshot(name, price, false)
          end
        end
      end
    end
    return
  end
  if not (GetNumAuctionItems and GetAuctionItemInfo) then return end
  local n = GetNumAuctionItems("owner") or 0
  for i = 1, n do
    local name, _, count, _, _, _, _, minBid, _, buyout, bid, _, _, _, _, saleStatus =
      GetAuctionItemInfo("owner", i)
    if name then
      if saleStatus == 1 then
        local price = (bid and bid > 0) and bid or buyout or 0
        ownerSnapshot[name] = { price = price, exact = true }
        -- upgrade an already-recorded estimate for this item to exact
        for _, p in ipairs(db.pending) do
          if p.item == name and not p.exact then
            p.amount = price - floor(price * CUT) + (p.deposit or 0)
            p.exact = p.deposit ~= nil
            break
          end
        end
      else
        local price = (buyout and buyout > 0) and buyout or (bid and bid > 0 and bid) or minBid or 0
        ownerSnapshot[name] = { price = price, exact = false }
      end
    end
  end
end

-- capture deposit at post time
local function captureDeposit(runTime, stackSize, numStacks)
  if not GetAuctionSellItemInfo then return end
  local name = GetAuctionSellItemInfo()
  if not name then return end
  local dep
  if CalculateAuctionDeposit then
    local ok, d = pcall(CalculateAuctionDeposit, runTime, stackSize, numStacks)
    if ok and d then dep = d / max(numStacks or 1, 1) end
  end
  if dep then postedDeposits[name] = dep; db.deposits[name] = dep end
end
local function saveDep(name, dep)
  if name and dep then postedDeposits[name] = dep; db.deposits[name] = dep end
end
if AH and AH.PostItem then
  hooksecurefunc(AH, "PostItem", function(loc, duration, quantity, bid, buyout)
    pcall(function()
      local name = C_Item.GetItemName(loc)
      local price = (buyout and buyout > 0 and buyout) or bid
      if name and price and price > 0 then db.prices[name] = price end
      saveDep(name, AH.CalculateItemDeposit(loc, duration, quantity))
    end)
  end)
end
if AH and AH.PostCommodity then
  hooksecurefunc(AH, "PostCommodity", function(loc, duration, quantity, unitPrice)
    pcall(function()
      local name = C_Item.GetItemName(loc)
      if name and unitPrice and unitPrice > 0 then
        db.unitPrices = db.unitPrices or {}
        db.unitPrices[name] = unitPrice
      end
      local id = C_Item.GetItemID(loc)
      saveDep(name, AH.CalculateCommodityDeposit(id, duration, quantity))
    end)
  end)
end
if PostAuction then
  hooksecurefunc("PostAuction", function(_, _, runTime, stackSize, numStacks)
    captureDeposit(runTime, stackSize, numStacks)
  end)
end
if StartAuction then
  hooksecurefunc("StartAuction", function(_, _, runTime, stackSize, numStacks)
    captureDeposit(runTime, stackSize, numStacks)
  end)
end

local lastSold, lastSoldAt = nil, 0
-- split "Wool Cloth x4" / "Wool Cloth (4)" into name and quantity
local function splitQty(text)
  local name, q = text:match("^(.-)%s*[xX](%d+)$")
  if not name then name, q = text:match("^(.-)%s*%((%d+)%)$") end
  if name and name ~= "" then return name, tonumber(q) end
  return text, nil
end

local recent = {} -- { item, source, t } to pair a notification with its chat line
local function onSold(rawItem, source)
  if not rawItem or rawItem == "" then return end
  local item, qty = splitQty(rawItem)
  -- the same sale arrives once as a notification and once as a chat line:
  -- skip only when the OTHER source reported this item a moment ago
  local t = GetTime()
  for i = #recent, 1, -1 do
    local r = recent[i]
    if t - r.t > 3 then table.remove(recent, i)
    elseif r.item == item and r.source ~= source then
      table.remove(recent, i)
      return
    end
  end
  table.insert(recent, { item = item, source = source, t = t })

  local unit = db.unitPrices and db.unitPrices[item]
  local price, exact
  if unit then
    -- stackable goods: price per item x how many sold in THIS sale
    price = unit * (qty or 1)
    exact = false
  else
    local snap = ownerSnapshot[item]
    if not (snap and snap.price and snap.price > 0) then
      snap = db.prices[item] and { price = db.prices[item], exact = false } or nil
    end
    price = snap and snap.price or 0
    exact = (snap and snap.exact) or false
  end
  local deposit = not unit and (postedDeposits[item] or db.deposits[item]) or nil
  local amount = price - floor(price * CUT) + (deposit or 0)
  exact = exact and deposit ~= nil
  local now = time()
  local h = { item = item, qty = qty, amount = amount, exact = exact, soldAt = now, arrives = now + DELAY }
  table.insert(db.pending, { item = item, qty = qty, amount = amount, deposit = deposit,
    exact = exact, soldAt = now, arrives = now + DELAY })
  table.insert(db.history, 1, h)
  while #db.history > 100 do table.remove(db.history) end
  if PostmarkHistoryFrame and PostmarkHistoryFrame:IsShown() then PostmarkHistoryFrame:Refresh() end
  -- AH open: ask for the sold list right away to get the exact amount
  if AH and AH.QueryOwnedAuctions and AuctionHouseFrame and AuctionHouseFrame:IsShown() then
    C_Timer.After(1, function() pcall(AH.QueryOwnedAuctions, {}) end)
  end
  refresh()
end

-- AH sold list (what Auctionator shows as "Incoming Amount"): fix each pending
-- sale with the real amount, one sold auction per pending sale
local function applySoldAuction(name, auctionID, gross, qty)
  db.seenSold = db.seenSold or {}
  if not auctionID or db.seenSold[auctionID] then return end
  local now = time()
  local function fix(list)
    -- first a sale with the same quantity, then one whose quantity is unknown
    for pass = 1, 2 do
      for _, p in ipairs(list) do
        if p.item == name and not p.auctionID and p.arrives > now
          and ((pass == 1 and qty and p.qty == qty) or (pass == 2 and not p.qty)) then
          return p
        end
      end
    end
  end
  local p = fix(db.pending)
  if not p then return end
  db.seenSold[auctionID] = now
  local amount = gross - floor(gross * CUT)
  p.amount, p.exact, p.auctionID, p.qty = amount, true, auctionID, qty or p.qty
  for _, h in ipairs(db.history) do
    if h.item == name and h.soldAt == p.soldAt and not h.auctionID then
      h.amount, h.exact, h.auctionID, h.qty = amount, true, auctionID, qty or h.qty
      break
    end
  end
end

PostmarkApplySold = applySoldAuction

-- read the real money from "Auction successful" mail invoices
local function readInvoices()
  if not (GetInboxNumItems and GetInboxInvoiceInfo) then return end
  db.seenInvoices = db.seenInvoices or {}
  for i = 1, GetInboxNumItems() do
    local ok, invType, itemName, _, bid, _, deposit, consignment = pcall(GetInboxInvoiceInfo, i)
    if ok and invType == "seller" and itemName and bid then
      local _, _, _, _, money, _, daysLeft = GetInboxHeaderInfo(i)
      local key = itemName .. ":" .. tostring(bid) .. ":" .. tostring(daysLeft)
      if not db.seenInvoices[key] then
        local name, q = splitQty(itemName)
        local net = (money and money > 0) and money or (bid + (deposit or 0) - (consignment or 0))
        -- several sales of the same item: pick the arrived one whose amount is closest
        local now, best, bestDiff = time(), nil, nil
        for _, h in ipairs(db.history) do
          if h.item == name and not h.mailed and h.arrives <= now + 120
            and (not q or not h.qty or h.qty == q) then
            local d = math.abs((h.amount or 0) - net)
            if not best or d < bestDiff then best, bestDiff = h, d end
          end
        end
        if best then
          best.amount, best.exact, best.mailed = net, true, true
          db.seenInvoices[key] = true
        end
      end
    end
  end
end

-- ---------- events ----------
for _, ev in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "CHAT_MSG_SYSTEM",
  "UPDATE_PENDING_MAIL", "MAIL_INBOX_UPDATE", "AUCTION_HOUSE_SHOW",
  "AUCTION_OWNED_LIST_UPDATE", "OWNED_AUCTIONS_UPDATED",
  "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", "AUCTION_HOUSE_SHOW_NOTIFICATION" }) do
  pcall(f.RegisterEvent, f, ev)
end

f:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    PostmarkDB = PostmarkDB or {}
    db = PostmarkDB
    db.pending = db.pending or {}
    db.deposits = db.deposits or {}
    db.prices = db.prices or {}
    db.history = db.history or {}
    db.unitPrices = db.unitPrices or {}
    if (db.fix or 0) < 2 then
      -- one-time cleanup of wrong amounts from older versions:
      -- re-check sales still on their way against the AH sold list
      local now = time()
      for _, list in ipairs({ db.pending, db.history }) do
        for _, e in ipairs(list) do
          if e.arrives > now and not e.mailed then e.auctionID = nil; e.exact = false end
        end
      end
      db.seenSold = {}
      -- whole-stack prices saved for stackable goods were wrong; per-item prices are kept
      for name in pairs(db.unitPrices) do db.prices[name] = nil end
      db.fix = 2
    end
    print("|cff88ccffPostmark|r loaded. Type /postmark or /pm (test: /postmark test).")
  elseif not db then return
  elseif event == "PLAYER_ENTERING_WORLD" then
    anchorIcon(); refresh()
  elseif event == "CHAT_MSG_SYSTEM" then
    local item = arg1 and not Secret(arg1) and (arg1:match(soldPattern)
      or arg1:match("[Bb]uyer.-auction of%s+(.-)%.?$")
      or arg1:match("[Aa]uction of%s+(.-)%s+has sold%.?$")
      or arg1:match("[Yy]our auction of%s+(.-)%s+sold%.?$"))
    if item then item = item:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h%[?(.-)%]?|h", "%1") end
    if item then onSold(item, "chat") end
  elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" or event == "AUCTION_HOUSE_SHOW_NOTIFICATION" then
    local soldEnum = Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification.AuctionSold
    if soldEnum and not Secret(arg1) and not Secret(arg2) and arg1 == soldEnum and arg2 then
      local item = tostring(arg2):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h%[?(.-)%]?|h", "%1"):gsub("^%[(.-)%]", "%1")
      onSold(item, "notify")
    end
  elseif event == "AUCTION_HOUSE_SHOW" then
    if AH and AH.QueryOwnedAuctions then pcall(AH.QueryOwnedAuctions, {})
    elseif GetOwnerAuctionItems then pcall(GetOwnerAuctionItems) end
  elseif event == "AUCTION_OWNED_LIST_UPDATE" or event == "OWNED_AUCTIONS_UPDATED" then
    scanOwner()
    for name, s in pairs(ownerSnapshot) do
      if s.price and s.price > 0 then db.prices[name] = s.price end
    end
  elseif event == "MAIL_INBOX_UPDATE" then
    pcall(readInvoices)
    refresh()
  else
    refresh()
  end
end)

C_Timer.NewTicker(1, refresh)


-- ---------- history window ----------
local hf = CreateFrame("Frame", "PostmarkHistoryFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
hf:SetSize(380, 340)
hf:SetPoint("CENTER")
hf:SetFrameStrata("DIALOG")
hf:SetMovable(true)
hf:EnableMouse(true)
hf:RegisterForDrag("LeftButton")
hf:SetScript("OnDragStart", hf.StartMoving)
hf:SetScript("OnDragStop", hf.StopMovingOrSizing)
hf:SetClampedToScreen(true)
if hf.SetBackdrop then
  hf:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
  })
end
hf:Hide()
tinsert(UISpecialFrames, "PostmarkHistoryFrame")

local title = hf:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", 0, -14)
title:SetText("Postmark - AH sales history")

local close = CreateFrame("Button", nil, hf, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

local sf = CreateFrame("ScrollFrame", "PostmarkHistoryScroll", hf, "UIPanelScrollFrameTemplate")
sf:SetPoint("TOPLEFT", 14, -38)
sf:SetPoint("BOTTOMRIGHT", -32, 52)
local content = CreateFrame("Frame", nil, sf)
content:SetSize(330, 1)
sf:SetScrollChild(content)

local totalsText = hf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
totalsText:SetPoint("BOTTOMLEFT", 16, 16)
totalsText:SetJustifyH("LEFT")

local rows = {}
local ROW_H = 30
local function getRow(i)
  if rows[i] then return rows[i] end
  local r = CreateFrame("Frame", nil, content)
  r:SetSize(330, ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  r.name:SetPoint("TOPLEFT", 2, -2)
  r.name:SetWidth(200); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
  r.amount = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  r.amount:SetPoint("TOPRIGHT", -2, -2)
  r.amount:SetJustifyH("RIGHT")
  r.info = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  r.info:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -1)
  r.status = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  r.status:SetPoint("TOPRIGHT", r.amount, "BOTTOMRIGHT", 0, -1)
  rows[i] = r
  return r
end

function hf:Refresh()
  local now = time()
  local today = date("%Y-%m-%d", now)
  local todaySum, allSum, todayEst, allEst = 0, 0, false, false
  for i, h in ipairs(db.history) do
    local r = getRow(i)
    r.name:SetText(h.item)
    r.amount:SetText((h.exact and "" or "~") .. money(h.amount))
    r.info:SetText(date("%d.%m %H:%M", h.soldAt))
    if h.arrives > now then
      r.status:SetText("Pending (" .. timeText(h.arrives - now) .. ")")
      r.status:SetTextColor(1, 0.82, 0)
    else
      r.status:SetText("Arrived")
      r.status:SetTextColor(0.3, 1, 0.3)
    end
    r:Show()
    allSum = allSum + h.amount
    if not h.exact then allEst = true end
    if date("%Y-%m-%d", h.soldAt) == today then
      todaySum = todaySum + h.amount
      if not h.exact then todayEst = true end
    end
  end
  for i = #db.history + 1, #rows do rows[i]:Hide() end
  content:SetHeight(max(#db.history * ROW_H, 1))
  if #db.history == 0 then
    totalsText:SetText("No sales recorded yet.")
  else
    totalsText:SetText(format("Today: %s%s\nAll time (last %d sales): %s%s",
      todayEst and "~" or "", money(todaySum), #db.history, allEst and "~" or "", money(allSum)))
  end
end

hf:SetScript("OnShow", function(self) self:Refresh() end)
local acc = 0
hf:SetScript("OnUpdate", function(self, el)
  acc = acc + el
  if acc >= 1 then acc = 0; self:Refresh() end
end)

function PostmarkToggleHistory()
  if hf:IsShown() then hf:Hide() else hf:Show() end
end

-- ---------- slash ----------
SLASH_POSTMARK1 = "/pm"
SLASH_POSTMARK2 = "/postmark"
SlashCmdList.POSTMARK = function(msg)
  if not db then return end
  msg = (msg or ""):lower()
  if msg == "test" then
    table.insert(db.pending, { item = "Test Item", amount = 12345, exact = true, arrives = time() + 120 })
    anchorIcon(); refresh()
    print("|cff88ccffPostmark|r: test sale added (gone in 2 min). Real mail waiting hides the icon.")
    return
  end
  if msg == "debug" then
    local real = realMailFrame()
    print("|cff88ccffPostmark|r debug: mail frame =", real and (real:GetName() or "unnamed") or "NOT FOUND")
    if real then
      local function dump(fr, depth)
        for _, r in ipairs({ fr:GetRegions() }) do
          if r:GetObjectType() == "Texture" then
            print(depth .. "tex", r:GetDebugName(), "atlas:", tostring(r:GetAtlas()), "file:", tostring(r:GetTexture()), "size:", r:GetSize())
          end
        end
        for _, c in ipairs({ fr:GetChildren() }) do
          print(depth .. "child", c:GetDebugName())
          if #depth < 4 then dump(c, depth .. "  ") end
        end
      end
      dump(real, "  ")
    end
    print("  ghost icon atlas:", tostring(icon:GetAtlas()), "file:", tostring(icon:GetTexture()))
    return
  end
  if msg == "history" or msg == "h" then
    PostmarkToggleHistory()
    return
  end
  if msg == "clear" then
    wipe(db.pending); refresh()
    print("|cff88ccffPostmark|r: cleared pending sales.")
    return
  end
  prune()
  local sum, est = totals()
  print(format("|cff88ccffPostmark|r: %d pending sale(s), %s%s incoming.", #db.pending, est and "~" or "", money(sum)))
  local now = time()
  for _, p in ipairs(db.pending) do
    print(format("  %s: %s%s (%d min)", p.item, p.exact and "" or "~", money(p.amount), ceil((p.arrives - now) / 60)))
  end
  print("  /pm history - sales history, /pm clear - reset pending list")
end
