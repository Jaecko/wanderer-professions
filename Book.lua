local _, ns = ...
local L = ns.L

-- The book page of the workbench, the page it opens on: your professions as the game's book lists them (main ones,
-- then the secondary ones, then a rogue's Poisons), each with its rank, the next rank at the trainer and the spells
-- you put on a bar (Find Herbs, Smelting, Basic Campfire...). The spells are found as the game's own book finds them
-- (Blizzard_ProfessionsBook, Camelot/Blizzard_ProfessionsBook.lua:43-91): GetProfessionInfo gives, per profession, how
-- many spells it has and where they start in the player's spell book. A click casts one (a secure button, made and
-- changed only out of a fight), a drag takes it to a bar, the hover tells what it does. A click on a profession opens
-- its recipes, a right click or its "..." forgets it. In a fight the page is left exactly as it is; what changed
-- meanwhile is drawn when it ends.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local EMPTY = {}
local ROW_HEIGHT, ROW_GAP, CAPTION = 54, 6, 22
local TOP = 58 -- (under the title and its line)
local SPELL, SPELL_GAP = 38, 6
local MOST_ROWS, MOST_SPELLS = 8, 6
local BAR_WIDTH = 240

local frame
local drawn -- what the buttons were set for: a signature of the professions and spells shown

local function Bank() return Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0 end

-- The spells of each profession: { [skill line] = { { id, name, sub, icon, passive, future } } }, from the game's
-- own numbers (how many, and the place of the first one in the spell book).
local function SpellsByLine()
	local by = {}
	local book = C_SpellBook
	if not (book and book.GetSpellBookItemType and GetProfessions and GetProfessionInfo) then return by end
	local bank = Bank()
	local indexes = { U.Safe(GetProfessions) }
	local future = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell
	local flyout = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Flyout
	for position = 1, 6 do
		local index = indexes[position]
		if index then
			local _, _, _, _, count, offset, line = U.Safe(GetProfessionInfo, index)
			count, offset, line = tonumber(U.Clean(count)), tonumber(U.Clean(offset)), U.Clean(line)
			local list = {}
			for number = 1, (line and count and offset) and count or 0 do
				local slot = offset + number
				local kind, action, spell = U.Safe(book.GetSpellBookItemType, slot, bank)
				kind, action, spell = U.Clean(kind), U.Clean(action), U.Clean(spell)
				local id = tonumber(spell) or tonumber(action)
				if id and kind ~= flyout then
					local name, sub = U.Safe(book.GetSpellBookItemName, slot, bank)
					name = U.Clean(name)
					if not name and C_Spell and C_Spell.GetSpellName then name = U.Clean(U.Safe(C_Spell.GetSpellName, id)) end
					local icon = book.GetSpellBookItemTexture and U.Clean(U.Safe(book.GetSpellBookItemTexture, slot, bank))
					if not icon and C_Spell and C_Spell.GetSpellTexture then icon = U.Clean(U.Safe(C_Spell.GetSpellTexture, id)) end
					local passive = book.IsSpellBookItemPassive and U.Clean(U.Safe(book.IsSpellBookItemPassive, slot, bank)) == true
					sub = U.Clean(sub)
					list[#list + 1] = { id = id, name = name or "?", sub = (type(sub) == "string" and sub ~= "") and sub or nil, icon = icon,
						passive = passive, future = future ~= nil and kind == future }
					if #list >= MOST_SPELLS then break end
				end
			end
			if line then by[line] = list end
		end
	end
	return by
end

-- What the page shows: { { known, spells, group } } in the game's order, by group (main, second, class).
function ns.BookEntries()
	local by = SpellsByLine()
	local groups = { main = {}, second = {}, class = {} }
	for _, known in ipairs(ns.Trades()) do
		local group = known.primary and "main" or (known.noRank and "class" or "second")
		local list = groups[group]
		list[#list + 1] = { known = known, spells = by[known.line] or EMPTY, group = group }
	end
	local all = {}
	for _, group in ipairs({ "main", "second", "class" }) do
		for _, entry in ipairs(groups[group]) do
			if #all < MOST_ROWS then all[#all + 1] = entry end
		end
	end
	return all
end

local function Signature(entries)
	local parts = {}
	for _, entry in ipairs(entries) do
		parts[#parts + 1] = tostring(entry.known.line) .. ":" .. entry.group
		for _, spell in ipairs(entry.spells) do
			parts[#parts + 1] = spell.id .. (spell.passive and "p" or "") .. (spell.future and "f" or "")
		end
	end
	return table.concat(parts, ",")
end

-- Words ------------------------------------------------------------------------------------------------------

local function Hint(known)
	local rank = ns.NextRank(known)
	if not rank then return "" end
	if rank.ready then return Skin.Colorize(L.NEXT_RANK_READY:format(rank.name), "gold") end
	return L.NEXT_RANK:format(rank.name, rank.skill, rank.level)
end

local function RowWords(row)
	local entry = row.entry
	if not entry then return nil end
	local known = entry.known
	local lines = { L.SKILL:format(known.rank, known.most) }
	local hint = Hint(known)
	if hint ~= "" then lines[#lines + 1] = hint end
	lines[#lines + 1] = L.BOOK_ROW_TIP
	if ns.CanForget(known) then lines[#lines + 1] = L.BOOK_ROW_MORE end
	return table.concat(lines, "\n")
end

-- A spell's tip, by the kit's own card: its rank, what it does, what a click and a drag do (or why they do not).
local function SpellWords(button)
	local spell = button.spell
	if not spell then return nil end
	local lines = {}
	if spell.sub then lines[#lines + 1] = spell.sub end
	local text
	if C_Spell and C_Spell.GetSpellDescription then
		if C_Spell.RequestLoadSpellData then U.Safe(C_Spell.RequestLoadSpellData, spell.id) end
		text = U.Clean(U.Safe(C_Spell.GetSpellDescription, spell.id))
	end
	if type(text) == "string" and text ~= "" then lines[#lines + 1] = text end
	if spell.passive then
		lines[#lines + 1] = Skin.Colorize(L.BOOK_SPELL_PASSIVE, "muted")
	elseif spell.future then
		lines[#lines + 1] = Skin.Colorize(L.BOOK_SPELL_FUTURE, "muted")
	else
		local cooldown = C_Spell and C_Spell.GetSpellCooldown and U.Clean(U.Safe(C_Spell.GetSpellCooldown, spell.id))
		local start, length = type(cooldown) == "table" and tonumber(U.Clean(cooldown.startTime)), type(cooldown) == "table" and tonumber(U.Clean(cooldown.duration))
		local left = start and length and length > 1.5 and start + length - GetTime() or nil
		if left and left > 0 then lines[#lines + 1] = Skin.Colorize(L.BOOK_SPELL_COOLDOWN:format(ns.WaitWords(left)), "warn") end
		lines[#lines + 1] = L.BOOK_SPELL_CAST
	end
	return table.concat(lines, "\n")
end

-- The pieces ---------------------------------------------------------------------------------------------------

local function PickUp(id)
	if C_Spell and C_Spell.PickupSpell then return C_Spell.PickupSpell(id) end
	if _G.PickupSpell then return _G.PickupSpell(id) end
end

-- One spell's button: the game's own secure button, so a click (the mouse's, or the controller's, which clicks it by
-- name) casts it as a bar's button would. Made out of a fight only. Its attributes are set out of a fight only.
local function NewSpellButton(row, rowNumber, number)
	local ok, button = pcall(CreateFrame, "Button", "WandererProfessionsBook" .. rowNumber .. "Spell" .. number, row, "SecureActionButtonTemplate")
	if not ok or not button then return nil end
	button:SetSize(SPELL, SPELL)
	button:SetFrameLevel(row:GetFrameLevel() + 3)
	button:RegisterForClicks("LeftButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetAttribute("useOnKeyDown", false)
	button.icon = Skin.Icon(button, SPELL)
	button.icon:SetAllPoints()
	button:SetScript("OnEnter", function(self)
		if self.spell then Skin.ShowHelp(self, SpellWords, "ANCHOR_RIGHT", self.spell.name) end
	end)
	button:SetScript("OnLeave", function(self) Skin.HideHelp(self) end)
	button:SetScript("OnDragStart", function(self)
		local spell = self.spell
		if InCombatLockdown() or not spell or spell.passive or spell.future then return end
		PickUp(spell.id)
	end)
	return button
end

local function NewRow(number)
	local row = CreateFrame("Button", nil, frame)
	row:SetHeight(ROW_HEIGHT)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	-- (the game look: no ground of Wanderer's, the game's own hover picture under the mouse)
	local game = rawget(Skin, "GameWindows") ~= nil and Skin.GameWindows()
	local rest = game and 0 or 0.03
	row.ground:SetColorTexture(1, 1, 1, rest)
	row.icon = Skin.RoundPortrait(row, 36)
	row.icon:SetPoint("LEFT", 10, 0)
	row.name = Skin.Text(row, "GameTooltipText", "gold")
	row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 60, -8)
	row.rank = Skin.Text(row, "GameTooltipText", "text")
	row.rank:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
	row.bar = Skin.ProgressLine(row, 4)
	row.bar:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -6)
	row.bar:SetWidth(BAR_WIDTH)
	row.hint = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.hint:SetPoint("TOPLEFT", row.bar, "BOTTOMLEFT", 0, -3)
	row.hint:SetWordWrap(false)
	row.hint:SetWidth(BAR_WIDTH + 90)
	row.hint:SetJustifyH("LEFT")
	row.buttons = {}
	-- (the row's "...": forgetting a main profession, shown under the mouse and the controller's choice)
	if Skin.RowMore and Skin.ActionCard then
		row.more = Skin.RowMore(row, function() ns.ForgetCard(row.more, row.entry and row.entry.known) end, nil, nil,
			{ tip = L.PROFESSION_MORE, tipPad = L.PROFESSION_MORE_PAD })
		-- (only a main profession can be forgotten: no "..." on the others)
		row.more:HookScript("OnShow", function(self)
			if not (row.entry and ns.CanForget(row.entry.known)) then self:Hide() end
		end)
	end
	row:SetScript("OnEnter", function(self)
		if game then Skin.HoverTint(self.ground) else self.ground:SetColorTexture(1, 1, 1, 0.03 + (Skin.HOVER or 0.05)) end
		Skin.ShowHelp(self, RowWords, "ANCHOR_RIGHT", self.entry and self.entry.known.name)
	end)
	row:SetScript("OnLeave", function(self)
		self.ground:SetColorTexture(1, 1, 1, rest)
		Skin.HideHelp(self)
	end)
	row:SetScript("OnClick", function(self, mouse)
		local known = self.entry and self.entry.known
		if not known then return end
		if mouse == "RightButton" then return ns.ForgetCard(self, known, true) end
		if known.line then
			Skin.Play("click")
			ns.PickProfession(known.line)
		end
	end)
	row.number = number
	return row
end

local function Build(parent)
	local page = { rows = {}, captions = {} }
	page.frame = CreateFrame("Frame", nil, parent)
	frame = page.frame
	page.title = Skin.Text(frame, "GameTooltipHeaderText", "gold")
	page.title:SetPoint("TOPLEFT", 0, -2)
	page.sub = Skin.Text(frame, "GameTooltipText", "soft")
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -4)
	page.sub:SetWidth(620)
	page.sub:SetJustifyH("LEFT")
	page.empty = Skin.Text(frame, "GameTooltipText", "muted")
	page.empty:SetPoint("TOP", 0, -TOP - 60)
	page.empty:SetWidth(520)
	return page
end

local page

local function Caption(number, text)
	local caption = page.captions[number]
	if not caption then
		caption = Skin.Caps(frame, text, "kicker")
		page.captions[number] = caption
	end
	-- (as the kit's caps write it: small capitals, but in the game look the words as they are)
	caption:SetText(Skin.GameWindows() and text or U.Upper(text))
	return caption
end

-- The rows and their buttons, from the entries: out of a fight only.
local function Layout(entries)
	local y, captions, last = TOP, 0, nil
	local titles = { main = L.BOOK_MAIN, second = L.BOOK_SECONDARY, class = L.BOOK_CLASS }
	for number, entry in ipairs(entries) do
		if entry.group ~= last then
			last = entry.group
			captions = captions + 1
			local caption = Caption(captions, titles[last])
			caption:ClearAllPoints()
			caption:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -y - 4)
			caption:Show()
			y = y + CAPTION
		end
		local row = page.rows[number] or NewRow(number)
		page.rows[number] = row
		row.entry = entry
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
		row:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -y)
		y = y + ROW_HEIGHT + ROW_GAP
		-- (the controller's top button: forgetting, on the professions that can be)
		row.padRight = ns.CanForget(entry.known) or nil
		local count = #entry.spells
		for slot = 1, math.max(count, #row.buttons) do
			local spell = entry.spells[slot]
			local button = row.buttons[slot]
			if spell and not button then
				button = NewSpellButton(row, number, slot)
				row.buttons[slot] = button
			end
			if button then
				button.spell = spell
				button:SetShown(spell ~= nil)
				if spell then
					button:ClearAllPoints()
					button:SetPoint("RIGHT", row, "RIGHT", -(Skin.ROW_MORE or 26) - 8 - (count - slot) * (SPELL + SPELL_GAP), 0)
					button.icon:Set(spell.icon, nil)
					button.icon.texture:SetDesaturated(spell.passive or spell.future or false)
					-- (a passive or a spell not yet learned only has its tip: no cast, no drag)
					if spell.passive or spell.future then
						button:SetAttribute("type", nil)
						button:SetAttribute("spell", nil)
					else
						button:SetAttribute("type", "spell")
						button:SetAttribute("spell", spell.id)
					end
				end
			end
		end
	end
	for number = #entries + 1, #page.rows do
		page.rows[number].entry = nil
		page.rows[number]:Hide()
	end
	for number = captions + 1, #page.captions do page.captions[number]:Hide() end
end

-- What changes in a fight or not: the ranks and the hints (plain texts, never a secure frame).
local function Fill(entries)
	for number, entry in ipairs(entries) do
		local row = page.rows[number]
		local known = entry.known
		row:Show()
		row.entry = entry
		row.icon:SetTexture(known.icon)
		row.name:SetText(known.name)
		row.rank:SetText(known.most > 0 and L.SKILL:format(known.rank, known.most) or "")
		row.bar:SetShown(known.most > 0)
		if known.most > 0 then row.bar:Set(math.min(known.rank / known.most, 1)) end
		row.hint:SetText(Hint(known))
	end
end

-- Drawn by Pages.lua with its own page: shown when "book" is the page, hidden else.
function ns.DrawBook(parent, left, top, right, bottom, shown)
	if not shown then
		if page then page.frame:Hide() end
		return
	end
	if not page then
		page = Build(parent)
		page.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", left, -top)
		page.frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -right, bottom)
		page.title:SetText(L.PAGE_BOOK)
		page.sub:SetText(L.BOOK_SUB)
	end
	page.frame:Show()
	local entries = ns.BookEntries()
	local signature = Signature(entries)
	if InCombatLockdown() then
		-- (a fight: nothing moves, nothing is set; what changed is drawn as it ends)
		if not drawn then page.empty:SetText(L.IN_FIGHT) page.empty:Show() end
		if signature ~= drawn then U.AfterFight("professionsBook", function() ns.Changed() end) end
		return
	end
	page.empty:SetShown(#entries == 0)
	page.empty:SetText(#entries == 0 and L.BOOK_EMPTY or "")
	if signature ~= drawn or not page.laidOut then
		Layout(entries)
		drawn, page.laidOut = signature, true
	end
	Fill(entries)
end

ns.BookPage = function() return page end -- (tests)
