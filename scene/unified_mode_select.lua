local ModeSelectScene = Scene:extend()

ModeSelectScene.title = "Game Start"

current_mode = 1
current_ruleset = 1
current_folder_selections = {
	mode = {},
	ruleset = {},
}
--- Beware of the rendering code. It's a huge mess by trying to animate all of it by starting up a mode. -Tetrina.

function ModeSelectScene:new(params)
	-- reload custom modules
	initModules()
	if highscores == nil then highscores = {} end
	self.game_mode_folder = game_modes
	self.game_mode_selections = {game_modes}
	self.ruleset_folder = rulesets
	self.ruleset_folder_selections = {rulesets}
	self.menu_state = {}
	if #self.game_mode_folder == 0 or #self.ruleset_folder == 0 then
		self.display_warning = true
		current_mode = 1
		current_ruleset = 1
	else
		for k, v in pairs(current_folder_selections) do
			for k2, v2 in pairs(v) do
				self.menu_state[k] = v2
				if not self:menuGoForward(k, true) then
					break
				end
			end
		end
		self.display_warning = false
		if current_mode > #self.game_mode_folder then
			current_mode = 1
		end
		if current_ruleset > #self.ruleset_folder then
			current_ruleset = 1
		end
	end
	self.menu_state = {
		mode = current_mode,
		ruleset = current_ruleset,
	}
	--#region Highscores variables
	self.auto_sort_delay = 300
	self.auto_sort_clock = 0
	self.menu_slot_positions = {}
	self.interpolated_menu_slot_positions = {}
	--#endregion
	self.transfer_inputs = {}
	self.secret_inputs = {}
	self.secret_sequence = {}
	self.sequencing_start_frames = 0
	self.mode_configs = {}
	self.configuring_start_frames = 0
	self.input_timers = {}
	self.reload_time_remaining = 0
	self.das_x, self.das_y = 0, 0
	self.menu_mode_y = 20
	self.menu_ruleset_x = 20
	self.menu_ruleset_y = 20
	self.auto_mode_offset = 0
	self.auto_ruleset_offset = 0
	self.start_frames, self.starting = 0, false
	self.safety_frames = 2

	-- this is to not make the built-in configuration go aneurysm
	self.selection = 1
	self.menu_DAS = 12
	self.menu_DAS_ticks = { up = 0, down = 0, left = 0, right = 0 }
	self.menu_DAS_accumulant = { left = 0, right = 0 }
	self.prev_inputs = {}

	HighscoresScene.removeEmpty()
	self:refreshHighscores()
	DiscordRPC:update({
		details = "In menus",
		state = "Chosen ??? and ???.",
		largeImageKey = "ingame-000"
	})

	if params then
		self.countdown = params.countdown
		self.start_frames = params.frames or self.start_frames
		if params.no_scroll then
			self.menu_mode_y = current_mode * 20
			self.menu_ruleset_x = current_ruleset * 120
			self.menu_ruleset_y = current_ruleset * 20
		end
	end
end

local menu_DAS_hold = {["up"] = 0, ["down"] = 0, ["left"] = 0, ["right"] = 0}
local menu_DAS_frames = {["up"] = 0, ["down"] = 0, ["left"] = 0, ["right"] = 0}
function ModeSelectScene:menuDASInput(input, input_string, das, arr_mul)
	local result = false
	arr_mul = arr_mul or 1
	local arr = self:getMenuARR(menu_DAS_hold[input_string]) * arr_mul
	if input then
		menu_DAS_frames[input_string] = menu_DAS_frames[input_string] + 1
		menu_DAS_hold[input_string] = menu_DAS_hold[input_string] + 1
		if menu_DAS_frames[input_string] > das or menu_DAS_frames[input_string] == 1 then
			menu_DAS_frames[input_string] = math.max(1, menu_DAS_frames[input_string] - arr)
			result = true
		end
	else
		menu_DAS_frames[input_string] = 0
		menu_DAS_hold[input_string] = 0
	end
	return result
end

function ModeSelectScene:getMenuARR(number)
	if config.tunings.mode_dynamic_arr == 2 then
		return config.menu_arr
	end
	return 32 / (number ^ 0.45)
end

function ModeSelectScene:update()
	switchBGM(nil)
	for key, value in pairs(self.input_timers) do
		self.input_timers[key] = value - 1
		if value < 0 then
			self.input_timers[key] = nil
		end
	end
	if self.input_timers["reload"] == 0 then
		unloadModules()
		scene = ModeSelectScene()
		scene.reload_time_remaining = 90
		playSE("ihs")
	end
	if self.input_timers["secret_sequencing"] == 0 then
		self.is_sequencing = true
		self.first_input = true
	end
	if self.input_timers["stop_sequencing"] == 0 then
		self.is_sequencing = false
	end

	if self.reload_time_remaining then self.reload_time_remaining = self.reload_time_remaining - 1 end
	if self.is_sequencing then
		self.sequencing_start_frames = math.min(self.sequencing_start_frames + 1, 20)
	else
		self.sequencing_start_frames = math.max(self.sequencing_start_frames - 1, 0)
	end
	if self.is_configuring then
		self.configuring_start_frames = math.min(self.configuring_start_frames + 1, 20)
	else
		self.configuring_start_frames = math.max(self.configuring_start_frames - 1, 0)
	end
	self.safety_frames = self.safety_frames - 1
	if self.starting then
		self.start_frames = self.start_frames + 1
		if self.start_frames > 60 or config.visualsettings.mode_entry == 1 then
			self:startMode()
		end
		return
	elseif self.start_frames > 0 then
		self.start_frames = math.max(self.start_frames - 1, 0)
		if self.start_frames == 0 then
			self.countdown = false
		end
	end
	if type(self.mode_highscore) == "table" and self.index_count >= 1 then
		self.auto_sort_clock = self.auto_sort_clock + 1
	end
	if self.auto_sort_clock > self.auto_sort_delay then
		self:autoSortHighscores()
		self.auto_sort_clock = 0
	end
	if self.das_up or self.das_down then
		self.das_y = self.das_y + 1
	else
		self.das_y = 0
	end
	if self.das_left or self.das_right then
		self.das_x = self.das_x + 1
	else
		self.das_x = 0
	end
	if self.is_configuring then
		local config_obj = self.game_mode_folder[self.menu_state.mode].config_settings[self.selection]
		local var = self.mode_configs[config_obj.internal_variable_name]
		if type(var) ~= "boolean" then
			self.mode_configs[config_obj.internal_variable_name] = self:menuIncrement({left = self.das_left, right = self.das_right}, var,
			love.keyboard.isScancodeDown("lshift", "rshift") and config_obj.increment_type == "float" and 0.01 or 1, config_obj.increment_type == "integer",
				config_obj.low_limit, config_obj.high_limit)
			self.prev_inputs = {left = self.das_left, right = self.das_right}
			
		end
	end
	if self.auto_mode_offset ~= 0 then
		self:changeMode(self.auto_mode_offset < 0 and -1 or 1)
		if self.auto_mode_offset > 0 then self.auto_mode_offset = self.auto_mode_offset - 1 end
		if self.auto_mode_offset < 0 then self.auto_mode_offset = self.auto_mode_offset + 1 end
	end
	if self.auto_ruleset_offset ~= 0 then
		self:changeRuleset(self.auto_ruleset_offset < 0 and -1 or 1)
		if self.auto_ruleset_offset > 0 then self.auto_ruleset_offset = self.auto_ruleset_offset - 1 end
		if self.auto_ruleset_offset < 0 then self.auto_ruleset_offset = self.auto_ruleset_offset + 1 end
	end
	if self:menuDASInput(self.das_up, "up", config.menu_das, config.menu_arr / 4) then
		self:changeMode(-1)
	end
	if self:menuDASInput(self.das_down, "down", config.menu_das, config.menu_arr / 4) then
		self:changeMode(1)
	end
	if self:menuDASInput(self.das_left, "left", config.menu_das, config.menu_arr / 2) then
		self:changeRuleset(-1)
	end
	if self:menuDASInput(self.das_right, "right", config.menu_das, config.menu_arr / 2) then
		self:changeRuleset(1)
	end
	DiscordRPC:update({
		details = "In menus",
		state = "Chosen ".. ((self.game_mode_folder[self.menu_state.mode] or {name = "no mode"}).name) .." and ".. ((self.ruleset_folder[self.menu_state.ruleset] or {name = "no ruleset"}).name) ..".",
		largeImageKey = "ingame-000"
	})
end


function ModeSelectScene:drawMenuSection(text, value, selection, shown_selection, show_left_arrows, show_right_arrows)
	local config_x = 280 + 480
	if self.configuring_start_frames > 0 then
		config_x = config_x - self.configuring_start_frames * 24
	end
	if show_left_arrows == nil then show_left_arrows = true end
	if show_right_arrows == nil then show_right_arrows = true end
	if value == nil then return end
	love.graphics.setFont(font_3x5_2)
	if self.selection == selection then
		love.graphics.setColor(1, 1, 0, 1)
	end
	love.graphics.printf(text, config_x+5, 85 + 15 * shown_selection, 160, "left")

	love.graphics.setColor(1, 1, 1, 1)
	if show_right_arrows then
		love.graphics.polygon("fill", config_x+165, 89 + 15 * shown_selection, config_x+165, 99 + 15 * shown_selection, config_x+170, 94 + 15 * shown_selection)
	end
	if show_left_arrows then
		love.graphics.polygon("fill", config_x+3, 89 + 15 * shown_selection, config_x+3, 99 + 15 * shown_selection, config_x-2, 94 + 15 * shown_selection)
	end
	love.graphics.printf(value, config_x, 85 + 15 * shown_selection, 160, "right")
end

function ModeSelectScene:drawConfigMenu()
	if not self:getHighscoreConditions() then return end
	local menu_sections_per_page = 12
	local config_settings = self.game_mode_folder[self.menu_state.mode].config_settings
	for i, config_obj in ipairs(config_settings) do
		i = i - 1
		if math.floor(i / menu_sections_per_page) == math.floor((self.selection - 1) / menu_sections_per_page) then
			local var = self.mode_configs[config_obj.internal_variable_name]
			local show_left_arrows, show_right_arrows = not config_obj.low_limit or var > config_obj.low_limit, not config_obj.high_limit or var < config_obj.high_limit
			local out_value = var
			if type(config_obj.format) == "function" then
				out_value = config_obj.format(var)
			elseif type(config_obj.format) == "string" then
				out_value = config_obj.format:format(var)
			elseif type(var) == "boolean" then
				out_value = var and "ON" or "OFF"
				show_left_arrows, show_right_arrows = true, true
			end
			if config_obj.arrows == false then
				show_left_arrows, show_right_arrows = false, false
			end
			self:drawMenuSection(config_obj.setting_title, out_value, i + 1, i % menu_sections_per_page + 1,
			show_left_arrows, show_right_arrows)
		end
	end
	if #config_settings > menu_sections_per_page then
		love.graphics.printf(
			string.format("Page %d/%d", math.floor((self.selection - 1) / menu_sections_per_page) + 1,
				math.floor((#config_settings - 1) / menu_sections_per_page) + 1), 60, 85, 160, "right")
	end
	-- if config_settings[self.selection] and config_settings[self.selection].description ~= nil then
	-- 	self:drawMenuDescription(config_settings[self.selection].description)
	-- 	love.graphics.printf("Description", 5, 400, 160, "left")
	-- end
end

function ModeSelectScene:drawListElement(x, y, module, highlight, alpha, limit, alignment)
	local b = 1
	if module.is_directory then
		b = 0.4
	end
	local r = module.is_tag and 0 or 1
	if highlight < 0.5 then
		r = 1-highlight
		b = highlight
	end
	love.graphics.setColor(r, 1, b, alpha)
	drawWrappingText(module.name,
	x, y, limit, alignment)
end


function ModeSelectScene:render()
	love.graphics.setColor(1, 1, 1, 1)
	drawBackground(0)

	local offset_from_starting = math.max(0, math.sinh(self.start_frames / 6))

	love.graphics.setFont(font_8x11)
	local b = cursorHighlight(0, 40, 50, 30)
	love.graphics.setColor(1, 1, b, 1)
	love.graphics.printf(chars.big_left, 0, 40 - offset_from_starting, 50, "center")
	love.graphics.setColor(1, 1, 1, 0.1)
	if config.visualsettings.mode_select_type == 1 and not self.is_configuring then
		love.graphics.print(chars.big_up .. chars.big_down, 40 - offset_from_starting, 40, 0, 4)
		love.graphics.print(chars.big_left .. chars.big_right, 360 + offset_from_starting, 40, 0, 4)
	end
	love.graphics.setColor(1, 1, 1, 1)
	love.graphics.setFont(font_3x5_2)
	love.graphics.draw(misc_graphics["select_mode"], 50, 44 - offset_from_starting, 0)

	if self.display_warning then
		love.graphics.setFont(font_3x5_3)
		love.graphics.printf(
			"You have no modes or rulesets.",
			80, 200, 480, "center"
		)
		love.graphics.setFont(font_3x5_2)
		love.graphics.printf(
			"Come back to this menu after getting more modes or rulesets. " ..
			"Press any button to return to the main menu.",
			80, 250, 480, "center"
		)
		return
	end

	local mode_selected, ruleset_selected = self.menu_state.mode, self.menu_state.ruleset

	self.menu_mode_y = interpolateNumber(self.menu_mode_y, mode_selected * 20)
	self.menu_ruleset_y = interpolateNumber(self.menu_ruleset_y, ruleset_selected * 20)
	self.menu_ruleset_x = interpolateNumber(self.menu_ruleset_x, ruleset_selected * 120)

	if not self.starting then
		love.graphics.setColor(1, 1, 1, 0.5)
		love.graphics.rectangle("fill", 20, 219 + (mode_selected * 20) - self.menu_mode_y, 240, 22)
		if not self.is_configuring then
			if config.visualsettings.mode_select_type == 1 then
				love.graphics.rectangle("fill", 340, 219 + (ruleset_selected * 20) - self.menu_ruleset_y, 240, 22)
			else
				love.graphics.rectangle("fill", 260 + (ruleset_selected * 120) - self.menu_ruleset_x, 399, 120, 22)
			end
		end
	end
	love.graphics.setColor(1, 1, 1, 1)


	local info_x = 280
	if self.configuring_start_frames > 0 then
		info_x = info_x + self.configuring_start_frames * 24
	end
	if self.start_frames > 15 then
		info_x = info_x + math.sinh((self.start_frames - 15) / 4)
	end
	if 	self.game_mode_folder[self.menu_state.mode]
	and not self.game_mode_folder[self.menu_state.mode].is_directory then
		if self.is_configuring then
			love.graphics.printf(
				"Description: "..(self.game_mode_folder[self.menu_state.mode].config_settings[self.selection].description or "Missing."),
				280, 40 - offset_from_starting, 360, "left")
		else
			love.graphics.printf(
				"Mode Desc.: "..(self.game_mode_folder[mode_selected].description or "Missing."),
				280, 40 - offset_from_starting, 360, "left")
		end
		love.graphics.printf("Playtime on record: " .. getPlaytimeString(player.playtimes[self.game_mode_folder[self.menu_state.mode].hash] or 0), 10, 430 + offset_from_starting, 360, "left")
		love.graphics.printf("Attempts on record: " .. (player.run_counts[self.game_mode_folder[self.menu_state.mode].hash] or 0), 10, 450 + offset_from_starting, 360, "left")
	end
	if      self.ruleset_folder[ruleset_selected]
	and not self.ruleset_folder[ruleset_selected].is_directory then
			love.graphics.printf(
				"Ruleset Desc.: "..(self.ruleset_folder[ruleset_selected].description or "Missing."),
				info_x, (config.visualsettings.mode_select_type == 1 and 370 or 330), 360, "left")
	end
	self:drawConfigMenu()
	if type(self.mode_highscore) == "table" and config.visualsettings.mode_select_type == 2 then
		love.graphics.printf("num", info_x, 100, 100)
		for name, idx in pairs(self.highscore_index) do
			local column_x = self.highscore_column_positions[idx]
			local column_w = self.highscore_column_widths[name]
			love.graphics.setColor(1, 1, 1, 1)
			love.graphics.printf(tostring(name), info_x + column_x, 100, column_w, "left")
			love.graphics.line(info_x - 5 + column_x, 100, info_x - 5 + column_x, 320)
		end
		for key, slot in pairs(self.mode_highscore) do
			self.interpolated_menu_slot_positions[key] = interpolateNumber(self.interpolated_menu_slot_positions[key], self.menu_slot_positions[key])
			local slot_y = self.interpolated_menu_slot_positions[key]
			if slot_y < 220 then
				local text_alpha = fadeoutAtEdges(-100 + slot_y, 100, 20)
				love.graphics.setColor(1, 1, 1, text_alpha)
				love.graphics.printf(tostring(key), info_x, 100 + slot_y, 30, "left")
				for name, value in pairs(slot) do
					local idx = self.highscore_index[name]
					local formatted_string = toFormattedValue(value)
					local column_x = self.highscore_column_positions[idx]
					drawWrappingText(tostring(formatted_string), info_x + column_x, 100 + slot_y, self.highscore_column_widths[name], "left")
				end
			end
		end
		if type(self.key_id) == "number" then
			love.graphics.printf(self.key_sort_string, info_x - 10 + self.highscore_column_positions[self.key_id], 100, 90)
		end
	end

	love.graphics.setColor(1, 1, 1, 1)
	love.graphics.setFont(font_3x5_2)
	local mode_path_name = ""
	if #self.game_mode_selections > 1 then
		for index, value in ipairs(self.game_mode_selections) do
			mode_path_name = mode_path_name..(value.name or "modes").." > "
		end
		love.graphics.printf(
			self.game_mode_folder.is_tag and
			"Tag: ".. self.game_mode_folder.name or
			"Path: "..mode_path_name:sub(1, -3),
			 40 - offset_from_starting, 180 - self.menu_mode_y, 200, "left")
	end
	local ruleset_path_name = ""
	if #self.ruleset_folder_selections > 1 then
		for index, value in ipairs(self.ruleset_folder_selections) do
			ruleset_path_name = ruleset_path_name..(value.name or "rulesets").." > "
		end
		local x, y = 360 - self.menu_ruleset_x, 420 + offset_from_starting
		if config.visualsettings.mode_select_type == 1 then
			x, y = 360 + offset_from_starting, 180 - self.menu_ruleset_y
		end
		love.graphics.printf(
			self.ruleset_folder.is_tag and
			"Tag: ".. self.ruleset_folder.name or
			"Path: "..ruleset_path_name:sub(1, -3),
			 x, y, 60 + font_3x5_2:getWidth(ruleset_path_name), "left")
	end
	love.graphics.setFont(font_3x5_2)
	if #self.game_mode_folder == 0 then
		love.graphics.printf("No modes in this folder!", 40, 240 - self.menu_mode_y, 260, "left")
	end
	love.graphics.setFont(font_3x5_2)
	love.graphics.setColor(1, 1, 1, 1)
	if #self.ruleset_folder == 0 then
		local x, y = 380 - self.menu_ruleset_x, 440 + offset_from_starting
		if config.visualsettings.mode_select_type == 1 then
			x, y = 420 + offset_from_starting, 240 - self.menu_ruleset_y
		end
		love.graphics.printf("Empty folder!", x, y, 120, "center")
	end
	for idx, mode in ipairs(self.game_mode_folder) do
		local x = 40
		local y = (220 - self.menu_mode_y) + 20 * idx
		if idx == self.menu_state.mode and (self.starting or self.countdown) then
			local lerp_t = math.min(math.max(0, (self.start_frames -30)) / 30, 1)
			self:drawListElement(math.lerp(40, 0, lerp_t ^ 3), 
						math.lerp(y, 460, lerp_t ^ 3), mode, (self.start_frames % 10 > 4 and self.starting) and 0 or 1, 1, 200, "left")
		elseif (idx >= self.menu_mode_y / 20 - 8 and idx <= self.menu_mode_y / 20 + 8) then
			x = x - math.max(0, math.sinh(self.start_frames / 6 - (y - 100) / 96))
			self:drawListElement(x, y, mode, cursorHighlight(0, y, 260, 20), fadeoutAtEdges(-y + 220, 140, 20), 200, "left")
		end
	end
	local font = love.graphics.getFont()
	for idx, ruleset in ipairs(self.ruleset_folder) do
		local can_display = false
		local x = 260 - self.menu_ruleset_x + 120 * idx
		local y = 400
		local limit = 120
		local x_start_offset = (limit - font:getWidth(ruleset.name)) / 2
		local alpha = fadeoutAtEdges(
				-self.menu_ruleset_x + 120 * idx,
				240,
				120)
		local alignment = "center"
		if config.visualsettings.mode_select_type == 1 then
			can_display = (idx >= self.menu_ruleset_y / 20 - 7 and idx <= self.menu_ruleset_y / 20 + 7)
			x = (idx == self.menu_state.ruleset and (self.starting or self.countdown)) and 360 or info_x + 80
			y = (220 - self.menu_ruleset_y) + 20 * idx
			limit = 200
			alpha = fadeoutAtEdges(-y + 220, 120, 20)
			alignment = "left"
			x_start_offset = 0
		else
			can_display = (idx >= self.menu_ruleset_x / 120 - 3 and idx <= self.menu_ruleset_x / 120 + 3)
		end
		if idx == self.menu_state.ruleset and (self.starting or self.countdown) then
			local x_final_offset = font:getWidth(self.game_mode_folder[self.menu_state.mode].name .. " - ")
			local lerp_t = math.min(math.max(0, (self.start_frames - 30)) / 30, 1)
			if self.game_mode_folder[self.menu_state.mode]
			and self.game_mode_folder[self.menu_state.mode].ruleset_override then
				lerp_t = 0
			end
			self:drawListElement(math.lerp(x + x_start_offset, x_final_offset, lerp_t ^ 3), 
						math.lerp(y, 460, lerp_t ^ 3), ruleset, 1, 1, 200, "left")
		elseif config.visualsettings.mode_select_type == 1 and (idx >= self.menu_ruleset_y / 20 - 8 and idx <= self.menu_ruleset_y / 20 + 8) then
			x = x + math.max(0, math.sinh(self.start_frames / 6 - (y - 100) / 96))
		elseif config.visualsettings.mode_select_type == 2 and (idx >= self.menu_ruleset_x / 120 - 3 and idx <= self.menu_ruleset_x / 120 + 3) then
			y = y + math.max(0, math.sinh(self.start_frames / 6 - (x - 40) / 128))
		end
		if can_display and not (idx == self.menu_state.ruleset and (self.starting or self.countdown)) then
			self:drawListElement(x, y, ruleset, cursorHighlight(x, y, limit, 20), alpha, limit, alignment)
		end
	end
	if self.game_mode_folder[self.menu_state.mode]
	and self.game_mode_folder[self.menu_state.mode].ruleset_override then
		love.graphics.setColor(0, 0, 0, 0.75)
		if config.visualsettings.mode_select_type == 1 then
			love.graphics.rectangle("fill", 330, 100, 240, 260, 5, 5)
			love.graphics.setColor(1, 1, 1, 1)
			love.graphics.printf("This mode overrides the chosen ruleset!", 340, 240, 220, "center")
		else
			love.graphics.rectangle("fill", 0, 390, 640, 40)
			love.graphics.setColor(1, 1, 1, 1)
			love.graphics.printf("This mode overrides the chosen ruleset!", 0, 400, 640, "center")
		end
	end
	local sequencing_start_frames = self.sequencing_start_frames
	if sequencing_start_frames > 0 then
		love.graphics.setColor(1, 1, 1, 1)
		love.graphics.printf("Secret sequence: " .. self:getSequenceShorthand(), 10, -95 + sequencing_start_frames * 5, 620, "left")
	end
	local text_table = {}
	table.insert(text_table, (self.input_timers["reload"] or 60) < 40 and "Keep holding to reload..." or
	                         self.reload_time_remaining > 0 and "Reloaded modules!" or "G1: Reload Modules")
	table.insert(text_table, (self.input_timers["secret_sequencing"] or 60) < 40 and "Keep holding to sequence..." or "G2: Input Secret Sequence")
	if self:getHighscoreConditions() and #self.game_mode_folder[self.menu_state.mode].config_settings > 0 then
		table.insert(text_table, "G3: Configure mode")
	end
	love.graphics.setColor(1, 1, 1, 1)
		love.graphics.printf(table.concat(text_table, " - "), 0, 10 - sequencing_start_frames * 5 - offset_from_starting, 640, "center")
	if self.input_timers["stop_sequencing"] then
		love.graphics.setColor(1, 1, 1, 1 - self.input_timers["stop_sequencing"] / 40)
		love.graphics.printf("Continue holding to stop sequencing...", 0, 10, 640, "center")
	end
end

local INPUT_SHORTHANDS = {
	left = chars.small_left,
	right = chars.small_right,
	up = chars.small_up,
	down = chars.small_down,
	rotate_left = "L1",
	rotate_left2 = "L2",
	rotate_right = "R1",
	rotate_right2 = "R2",
	rotate_180 = "180",
	hold = "H",
	generic_1 = "G1",
	generic_2 = "G2",
	generic_3 = "G3",
	generic_4 = "G4",
}
function ModeSelectScene:getSequenceShorthand()
	local shorthands = {}
	for index, value in ipairs(self.secret_sequence) do
		if INPUT_SHORTHANDS[value] then
			table.insert(shorthands, INPUT_SHORTHANDS[value])
		else
			table.insert(shorthands, value)
		end
	end
	return table.concat(shorthands, " ")
end

function ModeSelectScene:injectSecretSequenceOnMatch(mode)
	if type(mode.sequences) == "table" then
		for name, sequence in pairs(mode.sequences) do
			if type(sequence) == "table" then
				local matches_required = #sequence
				local matches_found = 0
				for k2, v2 in pairs(self.secret_sequence) do
					if sequence[matches_found+1] == v2 then
						matches_found = matches_found + 1
					elseif matches_found < matches_required then
						matches_found = sequence[1] == v2 and 1 or 0
					end
				end
				if matches_found >= matches_required then
					self.secret_inputs[name] = true
				end
			end
		end
	end
end

function ModeSelectScene:indirectStartMode()
	if self.ruleset_folder[self.menu_state.ruleset].is_directory then
		playSE("main_decide")
		self:menuGoForward("ruleset")
		self:refreshHighscores()
		return
	elseif self.game_mode_folder[self.menu_state.mode].is_directory then
		playSE("main_decide")
		self:menuGoForward("mode")
		self:refreshHighscores()
		return
	end
	self.is_configuring = false
	playSE("mode_decide")
	if config.visualsettings.mode_entry == 1 then
		self:startMode()
	else
		self.starting = true
	end
end
--Direct way of starting a mode.
function ModeSelectScene:startMode()
	-- Clears up the replay list
	initReplayList()

	current_mode = self.menu_state.mode
	current_ruleset = self.menu_state.ruleset
	config.current_mode = current_mode
	config.current_ruleset = current_ruleset
	config.current_folder_selections = current_folder_selections
	saveConfig()
	local mode = self.game_mode_folder[self.menu_state.mode]
	self:injectSecretSequenceOnMatch(mode)
	local metadata = {
		secret_inputs = self.secret_inputs,
		mode_configs = self.mode_configs
	}
	if not mode.use_extended_metadata then
		for key, value in pairs(self.secret_inputs) do
			if not metadata[key] then
				metadata[key] = value
			end
		end
	end
	scene = GameScene(
		mode,
		self.ruleset_folder[self.menu_state.ruleset],
		metadata
	)
	for key, value in pairs(self.transfer_inputs) do
		scene:onInputPress({input = key})
	end
end

function ModeSelectScene:menuGoBack(menu_type)
	local selection = table.remove(current_folder_selections[menu_type], #current_folder_selections[menu_type])
	self.menu_state[menu_type] = selection
	if menu_type == "mode" and #self.game_mode_selections > 1 then
		self.menu_mode_y = selection * 20 - 20
		self.game_mode_selections[#self.game_mode_selections] = nil
		self.game_mode_folder = self.game_mode_selections[#self.game_mode_selections]
	elseif menu_type == "ruleset" and #self.ruleset_folder_selections > 1 then
		self.menu_ruleset_x = selection * 120 - 120
		self.ruleset_folder_selections[#self.ruleset_folder_selections] = nil
		self.ruleset_folder = self.ruleset_folder_selections[#self.ruleset_folder_selections]
	end
	if not self:getHighscoreConditions() then
		self.mode_highscore = nil
	end
end

function ModeSelectScene:menuGoForward(menu_type, is_load)
	if not is_load then
		table.insert(current_folder_selections[menu_type], self.menu_state[menu_type])
	end
	if menu_type == "mode" and type(self.game_mode_folder[self.menu_state.mode]) == "table" then
		self.menu_mode_y = -20
		self.game_mode_folder = self.game_mode_folder[self.menu_state.mode]
		self.game_mode_selections[#self.game_mode_selections+1] = self.game_mode_folder
		self.menu_state.mode = 1
		return true
	elseif menu_type == "ruleset" and type(self.ruleset_folder[self.menu_state.ruleset]) == "table" then
		self.menu_ruleset_x = -20
		self.ruleset_folder = self.ruleset_folder[self.menu_state.ruleset]
		self.ruleset_folder_selections[#self.ruleset_folder_selections+1] = self.ruleset_folder
		self.menu_state.ruleset = 1
		return true
	end
end

function ModeSelectScene:exitScene()
	current_mode = self.menu_state.mode
	current_ruleset = self.menu_state.ruleset
	config.current_mode = current_mode
	config.current_ruleset = current_ruleset
	config.current_folder_selections = current_folder_selections
	scene = TitleScene()
end

local SYSTEM_INPUTS = {
	menu_decide = true,
	menu_back = true,
	menu_left = true,
	menu_right = true,
	menu_up = true,
	menu_down = true,
	mode_exit = true,
	retry = true,
	pause = true,
	frame_step = true,
}

function ModeSelectScene:onInputPress(e)
	if self.safety_frames > 0 or e.type == "textinput" then
		return
	end
	if (e.input or e.scancode) and (self.display_warning or #self.game_mode_folder == 0 or #self.ruleset_folder == 0) then
		if self.display_warning then
			scene = TitleScene()
		elseif #self.game_mode_folder == 0 then
			self:menuGoBack("mode")
		else
			self:menuGoBack("ruleset")
		end
	elseif self.is_sequencing and e.type ~= "wheel" then
		self.input_timers["stop_sequencing"] = 60
	elseif e.input == "menu_back" then
		local has_started = self.starting
		if self.starting then
			self.starting = false
			self.countdown = true
			self.secret_inputs = {}
			return
		end
		playSE("menu_cancel")
		if self.is_configuring then
			self.is_configuring = false
			return
		end
		if #self.game_mode_selections > 1 then
			self:menuGoBack("mode")
			return
		end
		if #self.ruleset_folder_selections > 1 then
			self:menuGoBack("ruleset")
			return
		end
		if not has_started then
			self:exitScene()
		end
	elseif e.type == "mouse" then
		if e.y < 80 then
			if e.x > 0 and e.y > 40 and e.x < 50 then
				playSE("menu_cancel")
				if #self.game_mode_selections > 1 then
					self:menuGoBack("mode")
					return
				end
				if #self.ruleset_folder_selections > 1 then
					self:menuGoBack("ruleset")
					return
				end
				self:exitScene()
			end
			return
		end
		if #self.game_mode_folder == 0 then
			self:menuGoBack("mode")
			return
		end
		if #self.ruleset_folder == 0 then
			self:menuGoBack("ruleset")
			return
		end
		if e.y < 400 then
			if e.x < 260 then
				self.auto_mode_offset = math.floor((e.y - 220)/20)
				if self.auto_mode_offset == 0 then
					if self.game_mode_folder[self.menu_state.mode].is_directory then
						playSE("main_decide")
						self:menuGoForward("mode")
						self:refreshHighscores()
						return
					end
					self:indirectStartMode()
				end
			elseif config.visualsettings.mode_select_type == 1 and e.x > 320 then
				self.auto_ruleset_offset = math.floor((e.y - 220)/20)
				if self.auto_ruleset_offset == 0 and self.ruleset_folder[self.menu_state.ruleset].is_directory then
					playSE("main_decide")
					self:menuGoForward("ruleset")
					self:refreshHighscores()
				end
			end
		elseif config.visualsettings.mode_select_type == 2 then
			self.auto_ruleset_offset = math.floor((e.x - 260)/120)
			if self.auto_ruleset_offset == 0 and self.ruleset_folder[self.menu_state.ruleset].is_directory then
				playSE("main_decide")
				self:menuGoForward("ruleset")
				self:refreshHighscores()
			end
		end
	elseif self.starting then
		if e.input and not SYSTEM_INPUTS[e.input] then
			self.transfer_inputs[e.input] = true
		end
	elseif e.type == "wheel" and not self.is_sequencing then
		if #self.ruleset_folder == 0 or #self.game_mode_folder == 0 then
			return
		end
		if e.x ~= 0 then
			self:changeRuleset(-e.x)
		end
		if e.y ~= 0 then
			self:changeMode(-e.y)
		end
	elseif e.input == "menu_decide" then
		self:indirectStartMode()
	elseif e.input == "menu_up" then
		self.das_up = true
		self.das_down = nil
	elseif e.input == "menu_down" then
		self.das_down = true
		self.das_up = nil
	elseif e.input == "menu_left" then
		self.das_left = true
		self.das_right = nil
	elseif e.input == "menu_right" then
		self.das_right = true
		self.das_left = nil
	elseif e.input then
		self.secret_inputs[e.input] = true
	end
	if not self.is_sequencing then
		if e.input == "generic_1" then
			self.input_timers["reload"] = 60
		elseif e.input == "generic_2" then
			self.input_timers["secret_sequencing"] = 60
		elseif e.input == "generic_3" then
			if self:getHighscoreConditions() and #self.game_mode_folder[self.menu_state.mode].config_settings > 0 then
				self.is_configuring = not self.is_configuring
			end
		end
	end
end

function ModeSelectScene:onInputRelease(e)
	if self.is_sequencing then
		self.input_timers["stop_sequencing"] = nil
		if not self.first_input and not SYSTEM_INPUTS[e.input] then
			table.insert(self.secret_sequence, e.input)
		end
		self.first_input = false
	elseif e.input == "generic_1" then
		self.input_timers["reload"] = nil
	elseif e.input == "generic_2" then
		self.input_timers["secret_sequencing"] = nil
	end
	if self.starting then
		if e.input and not SYSTEM_INPUTS[e.input] then
			self.transfer_inputs[e.input] = false
		end
	elseif e.input == "menu_up" then
		self.das_up = nil
	elseif e.input == "menu_down" then
		self.das_down = nil
	elseif e.input == "menu_left" then
		self.das_left = nil
	elseif e.input == "menu_right" then
		self.das_right = nil
	elseif e.input then
		self.secret_inputs[e.input] = false
	end
end

function ModeSelectScene:getHighscoreConditions()
	if #self.game_mode_folder == 0 or #self.ruleset_folder == 0 then
		return false
	end
	if self.game_mode_folder[self.menu_state.mode].hash == nil then
		return false
	end
	if not (self.game_mode_folder[self.menu_state.mode].ruleset_override or self.ruleset_folder[self.menu_state.ruleset].hash) then
		return false
	end
	return true
end

function ModeSelectScene:configIncrementWithDAS(input, input_string, is_integer)
	if (input) then
		self.menu_DAS_ticks[input_string] = self.menu_DAS_ticks[input_string] + 1
	else
		self.menu_DAS_ticks[input_string] = 0
		self.menu_DAS_accumulant[input_string] = 0
	end
	if (self.prev_inputs[input_string] == false or
		(self.menu_DAS_ticks[input_string] >= self.menu_DAS) or
		self.menu_DAS_ticks[input_string] == 1) and input then
		if self.menu_DAS_ticks[input_string] == 1 then
			playSE("cursor")
			return 1
		end
		local increment = math.max(((self.menu_DAS_ticks[input_string] + 15 - self.menu_DAS) ^ 1.2) / 360,
		                           love.keyboard.isScancodeDown("lctrl", "rctrl") and 0 or 1/4)
		if not is_integer then
			if (self.menu_DAS_ticks[input_string] - self.menu_DAS) % 3 == 0 then
				playSE("cursor")
			end
			return increment
		else
			self.menu_DAS_accumulant[input_string] = self.menu_DAS_accumulant[input_string] + increment
			if (increment < 1/3 and self.menu_DAS_accumulant[input_string] > 1) or
			   (self.menu_DAS_ticks[input_string] - self.menu_DAS) % 3 == 0 and increment >= 1/3 then
				playSE("cursor")
			end
			if self.menu_DAS_accumulant[input_string] > 1 then
				local increment_return = math.floor(self.menu_DAS_accumulant[input_string])
				self.menu_DAS_accumulant[input_string] = self.menu_DAS_accumulant[input_string] % 1
				return increment_return
			end
		end
	end
	return 0
end

function ModeSelectScene:menuIncrement(inputs, current_value, increase_by, is_integer, low_limit, high_limit)
	current_value = current_value + self:configIncrementWithDAS(inputs["right"], "right", is_integer) * increase_by
	current_value = current_value - self:configIncrementWithDAS(inputs["left"], "left", is_integer) * increase_by
	if low_limit == nil then low_limit = -math.huge end
	if high_limit == nil then high_limit = math.huge end
	if current_value > high_limit then
		return high_limit
	end
	if current_value < low_limit then return low_limit end
	return current_value
end

function ModeSelectScene:refreshModeConfigs(wipe_menu_config)
	local mode_hash = self.game_mode_folder[self.menu_state.mode].hash
	for key, value in pairs(self.game_mode_folder[self.menu_state.mode].config_settings) do
		--hard to read and understand
		value.setting_title = value.setting_title or value[1]
		value.internal_variable_name = value.internal_variable_name or value[2]
		value.description = value.description or value[3]
		value.low_limit = value.low_limit or value[4]
		value.high_limit = value.high_limit or value[5]
		if value.arrows == nil then value.arrows = value[6] end
		if value.increment_type == nil then
			value.increment_type = "integer"
		end
		if config.mode_config then
			if config.mode_config[mode_hash] then
				if config.mode_config[mode_hash][value.internal_variable_name] ~= nil then
					self.mode_configs[value.internal_variable_name] = config.mode_config[mode_hash][value.internal_variable_name]
				end
			end
		end
		if type(value.default) == "boolean" and type(self.mode_configs[value.internal_variable_name]) ~= "boolean" then
			self.mode_configs[value.internal_variable_name] = value.default
		end
		if self.mode_configs[value.internal_variable_name] == nil or wipe_menu_config then
			self.mode_configs[value.internal_variable_name] = value.default ~= nil and value.default or 1
		end
	end
end


function ModeSelectScene:refreshHighscores()
	self.auto_sort_clock = 0
	if not self:getHighscoreConditions() then
		self.mode_highscore = nil
		return
	end
	self:refreshModeConfigs()
	local hash = self.game_mode_folder[self.menu_state.mode].hash .. "-"
	if self.game_mode_folder[self.menu_state.mode].ruleset_override then
		hash = hash .. tostring(self.game_mode_folder[self.menu_state.mode].ruleset_override)
	else
		hash = hash .. self.ruleset_folder[self.menu_state.ruleset].hash
	end
	local prev_highscores = self.mode_highscore
	-- yes that : looks a bit stupid, and doesn't look like it should work, but it somehow does
	self.mode_highscore, self.unformatted_highscore = HighscoresScene:getHighscoreTable(hash, true)
	if #self.mode_highscore == 0 then
		self.mode_highscore = nil -- legacy code moment
		return
	end
	self.highscore_index, self.index_count = HighscoresScene.getHighscoreIndexing(self.mode_highscore)
	self.id_to_key = {}
	for k, v in next, self.highscore_index do
		self.id_to_key[v] = k
	end
	self.highscore_column_widths = HighscoresScene.getHighscoreColumnWidths(self.mode_highscore, font_3x5_2)
	self.highscore_column_positions = HighscoresScene.getHighscoreColumnPositions(self.highscore_column_widths, self.highscore_index, 40)
	if self.mode_highscore ~= prev_highscores then
		self.key_id = 1
		self.sort_type = ""
		self.key_sort_string = ""
		for key, slot in pairs(self.mode_highscore) do
			self.menu_slot_positions[key] = key * 20
			self.interpolated_menu_slot_positions[key] = 0
		end
	end
end

function ModeSelectScene:autoSortHighscores()
	if self.sort_type == "" then
		self.key_id = self.index_count
	end
	if self.key_id + 1 > self.index_count then
		self.sort_type = self.sort_type == "<" and ">" or self.sort_type == ">" and "" or "<"
		self.key_sort_string = self.sort_type == "<" and "v" or self.sort_type == ">" and "^" or ""
	end
	self.key_id = Mod1(self.key_id + 1, self.index_count)
	self:sortHighscoresByKey(self.id_to_key[self.key_id])
end

function ModeSelectScene:sortHighscoresByKey(key)
	local table_content = {}
	for k, v in pairs(self.unformatted_highscore) do
		table_content[k] = {id = k, value = v}
	end
	local function padnum(d) return ("%03d%s"):format(#d, d) end
	if self.sort_type ~= "" then
		table.sort(table_content, function (a, b)
			if self.sort_type == ">" then
				return tostring(a.value[key]):gsub("%d+",padnum) < tostring(b.value[key]):gsub("%d+",padnum)
			else
				return tostring(a.value[key]):gsub("%d+",padnum) > tostring(b.value[key]):gsub("%d+",padnum)
			end
		end)
	end
	for k, v in pairs(table_content) do
		self.menu_slot_positions[v.id] = k * 20
	end
end

function ModeSelectScene:changeMode(rel)
	local len = #self.game_mode_folder
	if len == 0 then return end
	playSE("cursor")
	if self.is_configuring then
		local maxSelection = #self.game_mode_folder[self.menu_state.mode].config_settings
		self.selection = Mod1(self.selection + rel, maxSelection)
		return
	end
	self.menu_state.mode = Mod1(self.menu_state.mode + rel, len)
	self:refreshHighscores()
	self.secret_sequence = {}
end

function ModeSelectScene:changeRuleset(rel)
	local len = #self.ruleset_folder
	if len == 0 then return end
	if self.is_configuring then
		local config_obj = self.game_mode_folder[self.menu_state.mode].config_settings[self.selection]
		local var = self.mode_configs[config_obj.internal_variable_name]
		if type(var) == "boolean" then
			self.mode_configs[config_obj.internal_variable_name] = not self.mode_configs[config_obj.internal_variable_name]
			playSE("cursor")
		end
		return
	end
	playSE("cursor_lr")
	self.menu_state.ruleset = Mod1(self.menu_state.ruleset + rel, len)
	self:refreshHighscores()
end

return ModeSelectScene