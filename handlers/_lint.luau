-- Shared by script_validate only (listed in HANDLER_INCLUDES), so it is not sent with other calls.
-- modernizationWarnings flags legacy Roblox APIs so code can be brought up to date; the checks are
-- line-based heuristics (like _scan), so they can fire inside a comment or string, which is why they
-- are reported as warnings, never as errors. parseSyntaxError pulls the line out of a loadstring error.

local BODY_MOVERS = {"BodyVelocity", "BodyGyro", "BodyPosition", "BodyForce", "BodyThrust", "BodyAngularVelocity"}

local function hasAnyPlain(line, names)
	for _, name in ipairs(names) do
		if string.find(line, name, 1, true) then
			return true
		end
	end

	return false
end

-- A bare global call such as wait(...) / spawn(...), not a method (:Wait), field (.wait) or task.wait.
local function bareCall(line, name)
	return string.find(line, "^%s*" .. name .. "%s*%(") ~= nil or string.find(line, "[^%w_%.:]" .. name .. "%s*%(") ~= nil
end

local LINT_RULES = {
	{severity = "high", label = "wait() is deprecated", suggestion = "task.wait()", test = function(line)
		return bareCall(line, "wait")
	end},
	{severity = "high", label = "spawn() is deprecated", suggestion = "task.spawn()", test = function(line)
		return bareCall(line, "spawn")
	end},
	{severity = "high", label = "delay() is deprecated", suggestion = "task.delay()", test = function(line)
		return bareCall(line, "delay")
	end},
	{severity = "high", label = "legacy Body mover", suggestion = "a constraint (LinearVelocity / AngularVelocity / AlignPosition / AlignOrientation / VectorForce)", test = function(line)
		return hasAnyPlain(line, BODY_MOVERS)
	end},
	{severity = "high", label = "FilteringEnabled", suggestion = "remove it; server-authoritative replication is always on now", pattern = "FilteringEnabled"},
	{severity = "medium", label = "Instance:Remove()", suggestion = ":Destroy()", pattern = ":Remove%s*%(%s*%)"},
	{severity = "medium", label = "Humanoid:LoadAnimation is deprecated", suggestion = "Humanoid.Animator:LoadAnimation()", pattern = ":LoadAnimation%s*%("},
	{severity = "medium", label = "lowercase :connect is deprecated", suggestion = ":Connect()", pattern = "[:%.]connect%s*%("},
	{severity = "medium", label = "tick() is deprecated", suggestion = "os.clock() for timing, or DateTime for wall-clock", test = function(line)
		return bareCall(line, "tick")
	end},
	{severity = "low", label = "Instance.new with a parent argument", suggestion = "set Parent last, after properties, so the instance replicates once", pattern = "Instance%.new%s*%(%s*[\"'][%w_]+[\"']%s*,"},
	{severity = "low", label = "game.Workspace", suggestion = "the workspace global", pattern = "game%.Workspace%f[^%w_]"},
}

local LINT_SEVERITY_ORDER = {high = 1, medium = 2, low = 3}

local function modernizationWarnings(source)
	local lines = string.split(source, "\n")
	local out = {}

	for number, line in ipairs(lines) do
		for _, rule in ipairs(LINT_RULES) do
			local hit = if rule.test then rule.test(line) else string.find(line, rule.pattern) ~= nil

			if hit then
				table.insert(out, {
					severity = rule.severity,
					label = rule.label,
					suggestion = rule.suggestion,
					line = number,
					text = string.sub(string.gsub(line, "^%s+", ""), 1, 120),
				})
			end
		end
	end

	table.sort(out, function(a, b)
		if a.line ~= b.line then
			return a.line < b.line
		end

		return LINT_SEVERITY_ORDER[a.severity] < LINT_SEVERITY_ORDER[b.severity]
	end)

	return out
end

-- loadstring(source, "=validate") reports errors as "validate:<line>: <message>".
local function parseSyntaxError(message)
	local line, rest = string.match(message, "^validate:(%d+):%s*(.*)$")

	if line then
		return tonumber(line), rest
	end

	line, rest = string.match(message, ":(%d+):%s*(.*)$")

	return (line and tonumber(line) or nil), (rest or message)
end
