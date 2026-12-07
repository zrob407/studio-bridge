local root = if params.root then resolve(params.root) else game
local sampleSize = params.samples or 8

local sounds = {}
local players = {}
local emitters = {}
local listeners = {}
local outputs = 0

for _, descendant in ipairs(root:GetDescendants()) do
	if descendant:IsA("Sound") then
		table.insert(sounds, descendant)
	elseif descendant:IsA("AudioPlayer") then
		table.insert(players, descendant)
	elseif descendant:IsA("AudioEmitter") then
		table.insert(emitters, descendant)
	elseif descendant:IsA("AudioListener") then
		table.insert(listeners, descendant)
	elseif descendant:IsA("AudioDeviceOutput") then
		outputs += 1
	end
end

if #sounds == 0 and #players == 0 and #emitters == 0 and #listeners == 0 then
	return "no Sound or audio-graph instances under " .. pathOf(root)
end

local lines = {}

local function section(label, list)
	if #list == 0 then
		return
	end

	table.insert(lines, #list .. " " .. label)

	for index = 1, math.min(#list, sampleSize) do
		table.insert(lines, "  " .. pathOf(list[index]))
	end
end

local function wiresOn(instance, pin)
	local ok, wires = pcall(function()
		return instance:GetConnectedWires(pin)
	end)

	return if ok then #wires else 0
end

if #sounds > 0 then
	local missing = {}
	local silent = {}
	local loud = {}
	local playing = {}
	local byId = {}

	for _, sound in ipairs(sounds) do
		if sound.SoundId == "" then
			table.insert(missing, sound)
		else
			byId[sound.SoundId] = byId[sound.SoundId] or {}
			table.insert(byId[sound.SoundId], sound)
		end

		if sound.Volume == 0 then
			table.insert(silent, sound)
		elseif sound.Volume > 5 then
			table.insert(loud, sound)
		end

		if sound.Playing then
			table.insert(playing, sound)
		end
	end

	table.insert(lines, "== legacy Sound: " .. #sounds .. " under " .. pathOf(root))
	section("with no SoundId", missing)
	section("with volume 0", silent)
	section("with volume above 5", loud)
	section("set to Playing", playing)

	local repeated = {}

	for id, list in pairs(byId) do
		if #list > 1 then
			table.insert(repeated, {id = id, list = list})
		end
	end

	table.sort(repeated, function(a, b)
		return #a.list > #b.list
	end)

	if #repeated > 0 then
		table.insert(lines, #repeated .. " SoundIds used more than once")

		for index = 1, math.min(#repeated, sampleSize) do
			table.insert(lines, "  " .. repeated[index].id .. " x" .. #repeated[index].list)
		end
	end
end

if #players > 0 or #emitters > 0 or #listeners > 0 then
	local noAsset = {}
	local unwired = {}
	local byAsset = {}

	for _, player in ipairs(players) do
		if player.Asset == "" then
			table.insert(noAsset, player)
		else
			byAsset[player.Asset] = byAsset[player.Asset] or {}
			table.insert(byAsset[player.Asset], player)
		end

		if wiresOn(player, "Output") == 0 then
			table.insert(unwired, player)
		end
	end

	local emittersNoInput = {}

	for _, emitter in ipairs(emitters) do
		if wiresOn(emitter, "Input") == 0 then
			table.insert(emittersNoInput, emitter)
		end
	end

	local listenersNoOutput = {}

	for _, listener in ipairs(listeners) do
		if wiresOn(listener, "Output") == 0 then
			table.insert(listenersNoOutput, listener)
		end
	end

	table.insert(lines, string.format("== audio graph: %d AudioPlayer, %d AudioEmitter, %d AudioListener, %d AudioDeviceOutput under %s", #players, #emitters, #listeners, outputs, pathOf(root)))
	section("AudioPlayer with no Asset", noAsset)
	section("AudioPlayer whose Output is not wired (will be inaudible)", unwired)
	section("AudioEmitter with nothing wired to its Input", emittersNoInput)
	section("AudioListener whose Output is not wired", listenersNoOutput)

	if #players > 0 and outputs == 0 and #emitters == 0 then
		table.insert(lines, "note: there are AudioPlayers but no AudioEmitter or AudioDeviceOutput anywhere, so nothing routes to a listener or speaker")
	end

	local repeated = {}

	for id, list in pairs(byAsset) do
		if #list > 1 then
			table.insert(repeated, {id = id, list = list})
		end
	end

	table.sort(repeated, function(a, b)
		return #a.list > #b.list
	end)

	if #repeated > 0 then
		table.insert(lines, #repeated .. " Assets used by more than one AudioPlayer")

		for index = 1, math.min(#repeated, sampleSize) do
			table.insert(lines, "  " .. repeated[index].id .. " x" .. #repeated[index].list)
		end
	end
end

return table.concat(lines, "\n")
