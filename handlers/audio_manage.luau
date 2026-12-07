local action = params.action
local root = if params.root then resolve(params.root) else game
local EFFECTS = {"ChorusSoundEffect", "CompressorSoundEffect", "DistortionSoundEffect", "EchoSoundEffect", "EqualizerSoundEffect", "FlangeSoundEffect", "PitchShiftSoundEffect", "ReverbSoundEffect", "TremoloSoundEffect"}
-- The current (graph-based) audio API. These are wired together with Wire instances instead of parented.
local AUDIO_CLASSES = {"AudioPlayer", "AudioEmitter", "AudioListener", "AudioFader", "AudioDeviceOutput", "AudioDeviceInput", "AudioEqualizer", "AudioReverb", "AudioEcho", "AudioCompressor", "AudioDistortion", "AudioChorus", "AudioFlanger", "AudioPitchShifter", "AudioLimiter", "AudioFilter", "AudioGate", "AudioTremolo", "AudioAnalyzer", "AudioChannelMixer", "AudioChannelSplitter"}

local function inList(list, value)
	return table.find(list, value) ~= nil
end

local function numberOf(value)
	local digits = string.match(tostring(value), "%d+")

	if not digits then
		error("not an asset id: " .. tostring(value))
	end

	return digits
end

local function applyProperties(instance, properties, problems)
	for name, value in pairs(properties or {}) do
		local ok, problem = pcall(function()
			instance[name] = decode(value)
		end)

		if not ok then
			table.insert(problems, pathOf(instance) .. "." .. name .. ": " .. tostring(problem))
		end
	end
end

local function targetSounds()
	local found = {}

	if params.paths then
		for _, path in ipairs(params.paths) do
			local instance = resolve(path)

			if not instance:IsA("Sound") then
				error(pathOf(instance) .. " is not a Sound")
			end

			table.insert(found, instance)
		end

		return found
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("Sound") and (not params.nameContains or string.find(string.lower(descendant.Name), string.lower(params.nameContains), 1, true)) then
			table.insert(found, descendant)
		end
	end

	return found
end

-- Sounds and AudioPlayers together, for actions both the old and new API support (list, play, stop).
local function targetAudible()
	local found = {}

	if params.paths then
		for _, path in ipairs(params.paths) do
			local instance = resolve(path)

			if not instance:IsA("Sound") and not instance:IsA("AudioPlayer") then
				error(pathOf(instance) .. " is not a Sound or AudioPlayer")
			end

			table.insert(found, instance)
		end

		return found
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if (descendant:IsA("Sound") or descendant:IsA("AudioPlayer")) and (not params.nameContains or string.find(string.lower(descendant.Name), string.lower(params.nameContains), 1, true)) then
			table.insert(found, descendant)
		end
	end

	return found
end

local function report(message, problems)
	if #problems > 0 then
		message ..= "\nproblems:\n" .. table.concat(problems, "\n")
	end

	return message
end

local function assetUri(value)
	return "rbxassetid://" .. numberOf(value)
end

if action == "list" then
	local instances = targetAudible()

	if #instances == 0 then
		return "no sounds or audio players found"
	end

	local limit = params.limit or 100
	local lines = {}

	for index = 1, math.min(#instances, limit) do
		local instance = instances[index]

		if instance:IsA("Sound") then
			table.insert(lines, string.format(
				"%s | Sound id %s vol %.2f speed %.2f%s rolloff %s %g-%g%s",
				pathOf(instance),
				if instance.SoundId == "" then "(none)" else (string.match(instance.SoundId, "%d+") or instance.SoundId),
				instance.Volume,
				instance.PlaybackSpeed,
				if instance.Looped then " looped" else "",
				instance.RollOffMode.Name,
				instance.RollOffMinDistance,
				instance.RollOffMaxDistance,
				if instance.SoundGroup then " group " .. instance.SoundGroup.Name else ""
			))
		else
			local wired = #instance:GetConnectedWires("Output") > 0

			table.insert(lines, string.format(
				"%s | AudioPlayer id %s vol %.2f speed %.2f%s%s%s",
				pathOf(instance),
				if instance.Asset == "" then "(none)" else (string.match(instance.Asset, "%d+") or instance.Asset),
				instance.Volume,
				instance.PlaybackSpeed,
				if instance.Looping then " looped" else "",
				if instance.IsPlaying then " playing" else "",
				if wired then "" else " [output not wired, inaudible]"
			))
		end
	end

	if #instances > limit then
		table.insert(lines, (#instances - limit) .. " more not shown")
	end

	return table.concat(lines, "\n")
elseif action == "create" then
	local parent = resolve(params.parent)
	local class = params.class or "Sound"
	local problems = {}

	if class ~= "Sound" and not inList(AUDIO_CLASSES, class) then
		error("class must be Sound or one of: " .. table.concat(AUDIO_CLASSES, ", "))
	end

	local instance = Instance.new(class)
	instance.Name = params.name or class

	if (class == "Sound" or class == "AudioPlayer") and params.soundId then
		if class == "Sound" then
			instance.SoundId = assetUri(params.soundId)
		else
			instance.Asset = assetUri(params.soundId)
		end
	end

	if params.volume ~= nil and (class == "Sound" or class == "AudioPlayer" or class == "AudioFader") then
		instance.Volume = params.volume
	end

	if class == "Sound" and params.soundGroup then
		instance.SoundGroup = resolve(params.soundGroup)
	end

	instance.Parent = parent
	applyProperties(instance, params.properties, problems)

	return report("created " .. pathOf(instance), problems)
elseif action == "wire" then
	local source = resolve(params.source)
	local target = resolve(params.target)
	local wire = Instance.new("Wire")
	local problems = {}

	wire.Name = params.name or "Wire"
	wire.SourceInstance = source
	wire.SourceName = params.source_pin or "Output"
	wire.TargetInstance = target
	wire.TargetName = params.target_pin or "Input"
	wire.Parent = if params.parent then resolve(params.parent) else source
	applyProperties(wire, params.properties, problems)

	return report(string.format("wired %s[%s] -> %s[%s] (%s)", pathOf(source), wire.SourceName, pathOf(target), wire.TargetName, if wire.Connected then "connected" else "not connected yet"), problems)
elseif action == "graph" then
	local parent = resolve(params.parent)

	if not params.soundId then
		error("graph needs a soundId")
	end

	local mode = params.mode or "2d"

	if mode ~= "2d" and mode ~= "3d" then
		error("mode must be 2d or 3d")
	end

	local created = {}

	local player = Instance.new("AudioPlayer")
	player.Name = (params.name or "Audio") .. "Player"
	player.Asset = assetUri(params.soundId)

	if params.looped then
		player.Looping = true
	end

	player.Parent = parent
	table.insert(created, player)

	local fader = Instance.new("AudioFader")
	fader.Name = (params.name or "Audio") .. "Fader"
	fader.Volume = params.volume or 0.5
	fader.Parent = parent
	table.insert(created, fader)

	local function connect(from, to)
		local wire = Instance.new("Wire")
		wire.SourceInstance = from
		wire.SourceName = "Output"
		wire.TargetInstance = to
		wire.TargetName = "Input"
		wire.Parent = from
		table.insert(created, wire)
	end

	connect(player, fader)

	local sink
	if mode == "3d" then
		sink = Instance.new("AudioEmitter")
		sink.Name = (params.name or "Audio") .. "Emitter"

		if params.emitter then
			local at = resolve(params.emitter)
			sink.Parent = at
			sink.PositionInstance = at
		else
			sink.Parent = parent
		end
	else
		sink = Instance.new("AudioDeviceOutput")
		sink.Name = (params.name or "Audio") .. "Output"
		sink.Parent = parent
	end

	table.insert(created, sink)
	connect(fader, sink)

	local lines = {string.format("built a %s audio graph (asset %s):", mode, numberOf(params.soundId))}

	for _, instance in ipairs(created) do
		table.insert(lines, "  " .. instance.ClassName .. " " .. pathOf(instance))
	end

	table.insert(lines, "play it at runtime with: " .. pathOf(player) .. ":Play()")

	return table.concat(lines, "\n")
elseif action == "set" then
	local sounds = targetSounds()
	local problems = {}
	local scale = params.volumeScale

	if #sounds == 0 then
		error("no sounds matched")
	end

	for _, sound in ipairs(sounds) do
		applyProperties(sound, params.properties, problems)

		if scale then
			sound.Volume = math.clamp(sound.Volume * scale, 0, 10)
		end

		if params.soundGroup then
			sound.SoundGroup = resolve(params.soundGroup)
		end
	end

	return report("updated " .. #sounds .. " sound(s)", problems)
elseif action == "group" then
	local parent = if params.parent then resolve(params.parent) else game:GetService("SoundService")
	local group = Instance.new("SoundGroup")
	local problems = {}

	group.Name = params.name or "SoundGroup"
	group.Parent = parent
	applyProperties(group, params.properties, problems)

	local assigned = 0

	if params.paths or params.nameContains then
		for _, sound in ipairs(targetSounds()) do
			sound.SoundGroup = group
			assigned += 1
		end
	end

	return report("created " .. pathOf(group) .. " and assigned " .. assigned .. " sound(s)", problems)
elseif action == "effect" then
	local effectClass = params.effect

	if not table.find(EFFECTS, effectClass) then
		error("effect must be one of " .. table.concat(EFFECTS, ", "))
	end

	local host = resolve(params.path)

	if not host:IsA("Sound") and not host:IsA("SoundGroup") then
		error(pathOf(host) .. " is not a Sound or SoundGroup")
	end

	local effect = Instance.new(effectClass)
	local problems = {}

	effect.Parent = host
	applyProperties(effect, params.properties, problems)

	return report("added " .. effectClass .. " to " .. pathOf(host), problems)
elseif action == "remap" then
	if type(params.map) ~= "table" or next(params.map) == nil then
		error("map is required, for example {\"123\": \"456\"}")
	end

	local replacements = {}

	for old, new in pairs(params.map) do
		replacements[numberOf(old)] = numberOf(new)
	end

	local changed = 0

	for _, sound in ipairs(targetSounds()) do
		local current = string.match(sound.SoundId, "%d+")
		local replacement = current and replacements[current]

		if replacement then
			changed += 1

			if not params.dryRun then
				sound.SoundId = "rbxassetid://" .. replacement
			end
		end
	end

	return (if params.dryRun then "would change " else "changed ") .. changed .. " sound(s)"
elseif action == "play" or action == "stop" then
	local instances = targetAudible()

	if #instances == 0 then
		error("no sounds or audio players matched")
	end

	for _, instance in ipairs(instances) do
		if action == "play" then
			instance:Play()
		else
			instance:Stop()
		end
	end

	if action == "play" and params.seconds then
		task.delay(params.seconds, function()
			for _, instance in ipairs(instances) do
				if instance.Parent then
					instance:Stop()
				end
			end
		end)
	end

	return action .. " on " .. #instances .. " item(s)" .. (if action == "play" and params.seconds then ", stopping after " .. params.seconds .. "s" else "")
elseif action == "pause" or action == "resume" then
	local sounds = targetSounds()

	if #sounds == 0 then
		error("no sounds matched (pause and resume apply to Sound only; AudioPlayer supports play and stop)")
	end

	for _, sound in ipairs(sounds) do
		if action == "pause" then
			sound:Pause()
		else
			sound:Resume()
		end
	end

	return action .. " on " .. #sounds .. " sound(s)"
end

error("action must be list, create, wire, graph, set, group, effect, remap, play, pause, resume or stop")
