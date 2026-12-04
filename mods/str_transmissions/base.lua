local transmissions = str_transmissions

str_audio.sfx.register("transmission_ping", {sound = "str_transmissions_ping"})

local mod_storage = core.get_mod_storage()
transmissions.mod_storage = mod_storage
local cache = {}
local listeners = {}
local share_known, fill, known_words, auto_decode
local receive_listeners, relic_listeners = {}, {}

local function key(name)
	return "transmissions:" .. name
end

local function data(name)
	if not cache[name] then
		local raw = mod_storage:get_string(key(name))
		local loaded = raw ~= "" and core.parse_json(raw)
		local d = type(loaded) == "table" and loaded or {}
		d.items = d.items or {}
		-- Story progress: sequence entries done, relic count at the last story signal (nil before the first),
		-- signal waiting for its delay (pending), reply chosen per point (option index), points whose answer
		-- step has passed, late answers waiting, pending watches, signals due after `pending` (send_soon),
		-- and signals due at a real time (later: {at = os.time(), id =})
		d.step = d.step or 0
		d.replies, d.answered = d.replies or {}, d.answered or {}
		d.queue, d.watch = d.queue or {}, d.watch or {}
		d.soon = d.soon or {}
		d.later = d.later or {}
		cache[name] = d
		-- Logs from before words were shared: spread their decoded words once
		local changed = false
		if not d.shared then
			d.shared = true
			changed = share_known(d)
		end
		-- Also decodes `auto` signals received before they were auto
		changed = auto_decode(d) or changed
		if changed then
			mod_storage:set_string(key(name), core.write_json(d))
		end
	end
	return cache[name]
end

-- Runs the change listeners; also called by cities.lua
function transmissions.notify_change(name)
	local player = core.get_player_by_name(name)
	if player then
		for _, fn in ipairs(listeners) do
			fn(player)
		end
	end
end

local function save(name)
	mod_storage:set_string(key(name), core.write_json(data(name)))
	transmissions.notify_change(name)
end

-- fn(player) runs after a player's transmissions change
function transmissions.register_on_change(fn)
	listeners[#listeners + 1] = fn
end

-- fn(name, id) runs after a message from messages.lua is received
function transmissions.register_on_receive(fn)
	receive_listeners[#receive_listeners + 1] = fn
end

-- fn(name, kind, amount) runs after a strange object is counted (see count_relic)
function transmissions.register_on_relic(fn)
	relic_listeners[#relic_listeners + 1] = fn
end

function transmissions.is_unlocked(player)
	return data(player:get_player_name()).unlocked == true
end

-- Makes the Transmissions tab appear; receiving a transmission does this too
function transmissions.unlock(name)
	local d = data(name)
	if not d.unlocked then
		d.unlocked = true
		save(name)
	end
end

-- Oldest first. A received signal is {text = glyph string, analysis =, id =, time =, found = words decoded};
-- a reply the machine sent is {sent = label, time =}.
function transmissions.get(name)
	return table.copy(data(name).items)
end

-- text is a space-separated glyph string (see messages.lua); id is optional and marks a book message as received
function transmissions.add(name, text, analysis, id)
	local d = data(name)
	d.unlocked = true
	local item = {text = text, analysis = analysis, id = id, time = os.time()}
	d.items[#d.items + 1] = item
	fill(item, known_words(d))
	auto_decode(d)
	save(name)
	local player = core.get_player_by_name(name)
	if player then
		str_audio.sfx.play("transmission_ping", {player = player})
		str_utils.show_popup(name, "Unexpected Transmission Received", 4)
	end
end

local book = {}
local messages = dofile(transmissions.modpath .. "/messages.lua")
for _, message in ipairs(messages) do
	book[message.id] = message
end

function transmissions.has_received(name, id)
	for _, item in ipairs(data(name).items) do
		if item.id == id then
			return true
		end
	end
	return false
end

-- Sends a message from messages.lua; returns false if the id is unknown or was already received
function transmissions.send(name, id)
	local message = book[id]
	if not message or transmissions.has_received(name, id) then
		return false
	end
	local text = message.text or transmissions.cipher.to_string(transmissions.cipher.noise(message.noise))
	transmissions.add(name, text, message.analysis, id)
	for _, fn in ipairs(receive_listeners) do
		fn(name, id)
	end
	return true
end

-- Hypertext markup drawing a stored glyph string as images, size pixels square
function transmissions.markup(text, size)
	local out = {}
	for n in text:gmatch("%d+") do
		out[#out + 1] = ("<img name=str_transmissions_glyph_%s.png width=%d height=%d>"):format(n, size, size)
	end
	return table.concat(out)
end

-- Decoding: each plain word is only stored as sha1("strata|<id>|<word index>|<word>"), see tools/cipher.py

-- Same cleaning as tools/cipher.py: lowercase, only a-z, 0-9 and single spaces
local function clean(text)
	return (text:lower():gsub("%s+", " "):gsub("[^a-z0-9 ]", ""))
end

local function signal_words(item)
	local message = item and item.id and book[item.id]
	return message and message.words
end

-- Words of log entry index as decoded so far ("" for each word not found yet); nil if it has no words
function transmissions.revealed(name, index)
	local item = data(name).items[index]
	local words = signal_words(item)
	if not words then
		return nil
	end
	local out = {}
	for i = 1, #words do
		out[i] = item.found and item.found[i] or ""
	end
	return out
end

function transmissions.is_decoded(name, index)
	local revealed = transmissions.revealed(name, index)
	if not revealed then
		return false
	end
	for _, word in ipairs(revealed) do
		if word == "" then
			return false
		end
	end
	return true
end

-- Caps the sha1 work of one attempt
local MAX_DECODE_WORDS = 100

-- Reveals each missing word of item found in the words list; returns the newly found words
function fill(item, words)
	local hashes = signal_words(item)
	local new = {}
	if not hashes or #words == 0 then
		return new
	end
	local found = {}
	for i = 1, #hashes do
		found[i] = item.found and item.found[i] or ""
		if found[i] == "" then
			for _, word in ipairs(words) do
				if core.sha1(("strata|%s|%d|%s"):format(item.id, i, word)) == hashes[i] then
					found[i] = word
					new[#new + 1] = word
					break
				end
			end
		end
	end
	if #new > 0 then
		item.found = found
	end
	return new
end

-- Every word decoded in any signal of the log
function known_words(d)
	local set, list = {}, {}
	for _, item in ipairs(d.items) do
		for _, word in ipairs(item.found or {}) do
			if word ~= "" and not set[word] then
				set[word] = true
				list[#list + 1] = word
			end
		end
	end
	return list
end

-- Fills every signal from the words decoded anywhere; returns true if any word was new
function share_known(d)
	local words, changed = known_words(d), false
	for _, item in ipairs(d.items) do
		changed = #fill(item, words) > 0 or changed
	end
	return changed
end

-- Reveals every word of log entry index that matches a word of text, then in every other signal;
-- returns how many were new in that entry
function transmissions.decode(name, index, text)
	local d = data(name)
	local item = d.items[index]
	if not signal_words(item) then
		return 0
	end
	local words, seen = {}, {}
	for word in clean(text):gmatch("%S+") do
		if #words >= MAX_DECODE_WORDS then
			break
		end
		if not seen[word] then
			seen[word] = true
			words[#words + 1] = word
		end
	end
	local new = fill(item, words)
	if #new > 0 then
		for i, other in ipairs(d.items) do
			if i ~= index then
				fill(other, new)
			end
		end
		auto_decode(d)
		save(name)
	end
	return #new
end

-- Glyph table unlocked by the plain text of messages.unlock.by (same scheme as tools/cipher.py)
local CHARS = "abcdefghijklmnopqrstuvwxyz0123456789 "

local function unlock_glyphs(plain)
	local stream, block = {}, 1
	while #stream < #CHARS do
		local raw = core.sha1(("strata|cipher|%d|%s"):format(block, plain), true)
		for i = 1, #raw do
			stream[#stream + 1] = raw:byte(i)
		end
		block = block + 1
	end
	local out = {}
	for glyph, n in ipairs(transmissions.cipher.from_string(messages.unlock.glyphs)) do
		local c = (n - stream[glyph]) % #CHARS
		out[glyph] = CHARS:sub(c + 1, c + 1)
	end
	return out
end

local function fully_found(item)
	local words = signal_words(item)
	if not words then
		return false
	end
	for i = 1, #words do
		if not item.found or (item.found[i] or "") == "" then
			return false
		end
	end
	return true
end

-- Once the unlock signal is decoded, fills every signal in the log; returns true if any word was new
function auto_decode(d)
	local glyphs
	for _, item in ipairs(d.items) do
		if item.id == messages.unlock.by and fully_found(item) then
			glyphs = unlock_glyphs(table.concat(item.found, " "))
		end
	end
	if not glyphs then
		return false
	end
	local changed = false
	for _, item in ipairs(d.items) do
		local entry = item.id and book[item.id]
		if entry and entry.words and not fully_found(item) then
			local plain = {}
			for i, n in ipairs(transmissions.cipher.from_string(item.text)) do
				plain[i] = glyphs[n] or ""
			end
			local words = {}
			for word in table.concat(plain):gmatch("%S+") do
				words[#words + 1] = word
			end
			changed = #fill(item, words) > 0 or changed
		end
	end
	if changed then
		share_known(d)
	end
	return changed
end

-- Story: signals arrive one per relic step, in story.lua order, and replies pick the answers

local story = dofile(transmissions.modpath .. "/story.lua")
transmissions.story = story
local points = {}
local watch_of, later_of = {}, {}
for _, point in ipairs(story.replies) do
	points[point.id] = point
	for _, option in ipairs(point.options) do
		watch_of[option.answer] = option.watch
		later_of[option.answer] = option.later
	end
end

-- Strange object counters per player, kept in mod storage so world resets do not clear them
local relic_cache = {}

local function relic_data(name)
	if not relic_cache[name] then
		local raw = mod_storage:get_string("relics:" .. name)
		local loaded = raw ~= "" and core.parse_json(raw)
		relic_cache[name] = type(loaded) == "table" and loaded or {}
	end
	return relic_cache[name]
end

local function relics_found(name)
	local r = relic_data(name)
	return (r.dug or 0) + (r.destroyed or 0)
end

-- Debug: clears the log, story progress, relic counters and cities owed
function transmissions.reset(name)
	cache[name], relic_cache[name] = nil, nil
	mod_storage:set_string(key(name), "")
	mod_storage:set_string("relics:" .. name, "")
	transmissions.cities.reset(name)
	save(name)
end

local function has_hold(name)
	local player = core.get_player_by_name(name)
	return player ~= nil and str_story.get_departure_hold(player)
end

-- Relics before the first signal, rolled once per player on join
local thresholds = {}

local function roll_threshold(player)
	local meta = player:get_meta()
	if meta:get_int("str_transmissions:dlpt") == 0 then
		meta:set_int("str_transmissions:dlpt", math.random(story.first[1], story.first[2]))
	end
	thresholds[player:get_player_name()] = meta:get_int("str_transmissions:dlpt")
end

core.register_on_joinplayer(roll_threshold)

-- A new run: everything reset clears, and the first signal comes after a newly rolled number of relics
function transmissions.reset_run(player)
	transmissions.reset(player:get_player_name())
	player:get_meta():set_int("str_transmissions:dlpt", 0)
	roll_threshold(player)
end

-- Log index of the newest signal that opened a reply point, or nil
local function opened_at(name, point)
	local items = data(name).items
	for i = #items, 1, -1 do
		if items[i].id and table.indexof(point.after, items[i].id) > 0 then
			return i
		end
	end
end

-- Next message id for a relic step, advancing the story; nil when the story has run out
local function next_message(name, d)
	if #d.queue > 0 then
		return table.remove(d.queue, 1)
	end
	while d.step < #story.sequence do
		d.step = d.step + 1
		local entry = story.sequence[d.step]
		local id = entry.id
		if entry.answer then
			local point = points[entry.answer]
			local option = point.options[d.replies[point.id]]
			d.answered[point.id] = true
			id = option and option.answer or point.silent
		elseif entry.fate then
			local r = relic_data(name)
			id = (r.destroyed or 0) > (r.dug or 0) and entry.fate.destroyed or entry.fate.dug
		elseif entry.hold then
			id = has_hold(name) and entry.hold.yes or entry.hold.no
		end
		if not transmissions.has_received(name, id) then
			return id
		end
	end
end

-- Seconds between the relic that triggers a signal and its arrival
local DELAY_MIN, DELAY_MAX = 5, 10

local schedule

local function deliver_pending(name)
	local d = data(name)
	local id = d.pending
	if not id then
		return
	end
	d.pending = table.remove(d.soon, 1)
	local watch = watch_of[id]
	if watch then
		d.watch[#d.watch + 1] = {at = relics_found(name) + watch.relics, id = watch.id}
	end
	local later = later_of[id]
	if later then
		d.later[#d.later + 1] = {at = os.time() + later.seconds, id = later.id}
	end
	if not transmissions.send(name, id) then
		save(name)
	end
	if d.pending then
		schedule(name)
	end
end

-- Kept in storage while waiting, so a signal cut off by a shutdown arrives on the next join
function schedule(name)
	core.after(math.random(DELAY_MIN, DELAY_MAX), deliver_pending, name)
end

-- Sends id after the usual short delay, behind any signal already waiting
function transmissions.send_soon(name, id)
	local d = data(name)
	if d.pending then
		d.soon[#d.soon + 1] = id
		save(name)
		return
	end
	d.pending = id
	save(name)
	schedule(name)
end

local function is_timed(d)
	for _, item in ipairs(d.items) do
		if item.id and table.indexof(story.timed.from, item.id) > 0 then
			return true
		end
	end
	return false
end

local function last_signal_time(d)
	local last = 0
	for _, item in ipairs(d.items) do
		if item.id and item.time and item.time > last then
			last = item.time
		end
	end
	return last
end

-- Seconds after the last signal before the next timed step is due; nil when the story has run out
local function timed_wait(name, d)
	if #d.queue > 0 then
		return story.timed.seconds
	end
	for step = d.step + 1, #story.sequence do
		local entry = story.sequence[step]
		if not entry.answer then
			return story.timed.seconds
		end
		local point = points[entry.answer]
		local option = point.options[d.replies[point.id]]
		if not option then
			return story.timed.silent
		elseif not transmissions.has_received(name, option.answer) then
			-- A reply sent before its point became instant
			return 0
		end
	end
end

local function check_triggers(name)
	local threshold = thresholds[name]
	if not threshold then
		return
	end
	local d = data(name)
	local found = relics_found(name)
	for i = #d.watch, 1, -1 do
		if found >= d.watch[i].at then
			d.queue[#d.queue + 1] = table.remove(d.watch, i).id
		end
	end
	if is_timed(d) then
		return
	end
	-- Logs from before story pacing have no count yet: start the next step from here
	if not d.last and #d.items > 0 then
		d.last = found
		save(name)
	end
	if not d.pending and found >= (d.last and d.last + story.step or threshold) then
		local id = next_message(name, d)
		if id then
			d.last, d.pending = found, id
			save(name)
			schedule(name)
		end
	end
end

-- Seconds between checks for timed steps and `later` signals that are due
local LATER_CHECK = 5
local later_timer = 0

local function underground(player)
	local pos = str_mode.get(player) == "vehicle" and str_machine.get_pos(player)
	return pos and pos.y < str_utils.constants.surface_y
end

local function timed_step(name, d, now)
	local wait = not d.pending and is_timed(d) and timed_wait(name, d)
	if not wait or now < last_signal_time(d) + wait then
		return
	end
	d.pending = next_message(name, d)
	save(name)
	if d.pending then
		schedule(name)
	end
end

core.register_globalstep(function(dtime)
	later_timer = later_timer + dtime
	if later_timer < LATER_CHECK then
		return
	end
	later_timer = 0
	local now = os.time()
	for _, player in ipairs(core.get_connected_players()) do
		local name = player:get_player_name()
		local d = underground(player) and data(name)
		if d then
			timed_step(name, d, now)
		end
		for i = d and #d.later or 0, 1, -1 do
			if now >= d.later[i].at then
				transmissions.send_soon(name, table.remove(d.later, i).id)
			end
		end
	end
end)

core.register_on_joinplayer(function(player)
	local name = player:get_player_name()
	if data(name).pending then
		schedule(name)
	end
end)

local function open_point(name, index)
	local d = data(name)
	for _, point in ipairs(story.replies) do
		if not d.replies[point.id] and opened_at(name, point) == index then
			return point
		end
	end
end

-- Whether an option can be sent, and if not why: "decode", "hold" or "gone"
local function option_state(name, index, option)
	if option.decode and not transmissions.is_decoded(name, index) then
		return false, "decode"
	elseif option.hold and not has_hold(name) then
		return false, "hold"
	elseif option.gone and not transmissions.cities.is_gone(name) then
		return false, "gone"
	end
	return true
end

-- Reply options for log entry index, or nil if it has no open reply point: {{label =, enabled =, reason =}, ...}
function transmissions.reply_options(name, index)
	local point = open_point(name, index)
	if not point then
		return nil
	end
	local out = {}
	for i, option in ipairs(point.options) do
		local enabled, reason = option_state(name, index, option)
		out[i] = {label = option.label, enabled = enabled, reason = reason}
	end
	return out
end

-- Company notices, one per reply sent, mailed once the player is back at the surface; the last sets the hold
local NOTICES = {"corp_signal_1", "corp_signal_2", "corp_signal_3"}
-- Last machine depth per player (0 or less is at or above the pad)
local machine_depth = {}

local function send_notices(player)
	local name = player:get_player_name()
	if str_mode.get(player) ~= "foot" and (machine_depth[name] or 1) > 0 then
		return
	end
	local count = 0
	for _ in pairs(data(name).replies) do
		count = count + 1
	end
	for i = 1, math.min(count, #NOTICES) do
		str_mail.send_story(name, NOTICES[i])
	end
	if count >= #NOTICES and not str_story.get_departure_hold(player) then
		str_story.set_departure_hold(player)
	end
end

str_machine.register_on_depth_change(function(player, depth)
	machine_depth[player:get_player_name()] = depth
	send_notices(player)
end)

str_mode.register_on_change(send_notices)

-- Sends option n of the reply point opened by log entry index; returns false if it is not available
function transmissions.reply(name, index, n)
	local point = open_point(name, index)
	local option = point and point.options[n]
	if not option or not option_state(name, index, option) then
		return false
	end
	local d = data(name)
	d.replies[point.id] = n
	if not point.instant and d.answered[point.id] then
		d.queue[#d.queue + 1] = option.answer
	end
	d.items[#d.items + 1] = {sent = option.label, time = os.time()}
	save(name)
	if point.instant then
		transmissions.send_soon(name, option.answer)
	end
	local player = core.get_player_by_name(name)
	if player then
		send_notices(player)
	end
	return true
end

-- kind is "dug", "discarded", "sold", "destroyed" or "placed"; does nothing unless item_name is a strange object
function transmissions.count_relic(name, item_name, kind, amount)
	local def = item_name and str_materials.get(item_name)
	if not def or def.kind ~= "relic" then
		return
	end
	local d = relic_data(name)
	d[kind] = (d[kind] or 0) + (amount or 1)
	mod_storage:set_string("relics:" .. name, core.write_json(d))
	for _, fn in ipairs(relic_listeners) do
		fn(name, kind, amount or 1)
	end
	check_triggers(name)
end

function transmissions.relic_count(name, kind)
	return relic_data(name)[kind] or 0
end

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	cache[name] = nil
	relic_cache[name] = nil
	thresholds[name], machine_depth[name] = nil, nil
end)

str_machine.register_on_dig(function(player, pos, node_name, method)
	local def = core.registered_nodes[node_name]
	transmissions.count_relic(player:get_player_name(), def and def.str_material,
		method == "blast" and "destroyed" or "dug")
end)
