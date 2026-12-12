-- the original code basically crashes randomly nowadays
-- so we had to rebuild it from scratch

-- no melee for any enemy
local NO_MELEE = true

-- random wobble on the distance used for burst length. 0.15 is what better cops uses
local BURST_JITTER = 0.15

--saiga dozers in the original mod burst fired you and btfod you
-- so we keep that (also it was funny)
local FALLBACK_AUTOFIRE_ROUNDS = {
	is_shotgun_mag = { 1, 5 }
}

-- tweak names that keep vanilla firing, e.g. { shield = true }
local SKIP_TWEAK_NAMES = {}

-- forced-firemode copies of falloff tables, weak keys so it cleans up on tweak data reload
local falloff_cache = setmetatable({}, { __mode = "k" })

-- same table shape, only the firemode chance changes so the game always picks autofire
-- {0, 0, 0, 1} = cumulative chance, 100% on slot 4
local function get_forced_firemode_falloff(falloff)
	local cached = falloff_cache[falloff]

	if cached then
		return cached
	end

	local copy = {}

	for range_index, range_entry in ipairs(falloff) do
		local new_entry = {}

		for key, value in pairs(range_entry) do
			new_entry[key] = value
		end

		new_entry.mode = { 0, 0, 0, 1 }
		copy[range_index] = new_entry
	end

	falloff_cache[falloff] = copy

	return copy
end

-- better cops' formula, slides from the long burst to the short one across the falloff range
local function burst_rounds(self, distance, autofire_rounds)
	local falloff = self._falloff
	local first_range = falloff[1].r or 0
	local last_range = falloff[#falloff].r or first_range
	local range_span = last_range - first_range
	local distance_blend = 0

	if range_span > 0 then
		distance_blend = (distance - first_range) / range_span
	end

	distance_blend = distance_blend - BURST_JITTER + self:_pseudorandom() * BURST_JITTER * 2
	distance_blend = math.min(1, math.max(0, distance_blend))

	local rounds = math.ceil(autofire_rounds[2] + (autofire_rounds[1] - autofire_rounds[2]) * distance_blend)

	return math.max(1, rounds)
end

local function apply_changes(self)
	self._bursts = nil

	if not self._weap_tweak or not self._w_usage_tweak then
		return
	end

	local tweak_name = alive(self._unit) and self._unit:base() and self._unit:base()._tweak_table

	if tweak_name and SKIP_TWEAK_NAMES[tweak_name] then
		return
	end

	-- melee only gets tried when _melee_timeout_t < t, so parking it at infinity turns it off
	if NO_MELEE then
		self._melee_timeout_t = math.huge
	end

	-- only automatic weapons burst, pistols / pumps / snipers keep single shots
	if not self._weap_tweak.auto then
		return
	end

	local autofire_rounds = self._w_usage_tweak.autofire_rounds

	if not autofire_rounds then
		autofire_rounds = FALLBACK_AUTOFIRE_ROUNDS[self._weap_tweak.usage]

		if not autofire_rounds then
			return
		end

		-- proxy so everything else on the usage table still reads through to the real one
		self._w_usage_tweak = setmetatable({ autofire_rounds = autofire_rounds }, { __index = self._w_usage_tweak })
	end

	local falloff = self._w_usage_tweak.FALLOFF

	if not falloff or #falloff == 0 then
		return
	end

	self._automatic_weap = true
	self._falloff = get_forced_firemode_falloff(falloff)
	self._bursts = { autofire_rounds = autofire_rounds }
end

Hooks:PostHook(CopActionShoot, "init", "CopBurstsFaithful_Init", function(self)
	apply_changes(self)
end)

Hooks:PostHook(CopActionShoot, "on_inventory_event", "CopBurstsFaithful_InventoryEvent", function(self)
	apply_changes(self)
end)

Hooks:PreHook(CopActionShoot, "_get_shoot_falloff", "CopBurstsFaithful_Falloff", function(self, target_distance)
	self._burst_distance = target_distance
end)

Hooks:PreHook(CopActionShoot, "update", "CopBurstsFaithful_PreUpdate", function(self)
	self._was_autofiring = self._autofiring
end)

Hooks:PostHook(CopActionShoot, "update", "CopBurstsFaithful_Update", function(self)
	local bursts = self._bursts

	if bursts and not self._was_autofiring and self._autofiring and self._burst_distance then
		local falloff_entry = self:_get_shoot_falloff(self._burst_distance, self._falloff)

		if not (falloff_entry and falloff_entry.autofire_rounds) then
			self._autofiring = burst_rounds(self, self._burst_distance, bursts.autofire_rounds)
		end
	end
end)