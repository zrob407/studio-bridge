-- Checks Luau syntax without running the code, and (unless warnings=false) flags legacy APIs to modernize.
-- One script: pass path or source. A whole subtree: pass root, and every script under it is checked.

local function warningLines(source)
	if params.warnings == false then
		return {}
	end

	return modernizationWarnings(source)
end

if params.root then
	local root = resolve(params.root)
	local scripts = {}

	if root:IsA("LuaSourceContainer") then
		table.insert(scripts, root)
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("LuaSourceContainer") then
			table.insert(scripts, descendant)
		end
	end

	local maxScripts = params.max_scripts or 200
	local errorLines = {}
	local warnBlocks = {}
	local okCount = 0
	local errorCount = 0
	local warningCount = 0
	local checked = 0

	for _, script in ipairs(scripts) do
		if checked >= maxScripts then
			break
		end

		checked += 1
		local source = readSource(script)
		local problem = syntaxError(source)

		if problem then
			errorCount += 1
			local line, message = parseSyntaxError(problem)
			table.insert(errorLines, string.format("  %s:%s %s", pathOf(script), tostring(line or "?"), message))
		else
			okCount += 1
		end

		local warnings = warningLines(source)

		if #warnings > 0 then
			warningCount += #warnings
			local entries = {pathOf(script)}

			for _, warning in ipairs(warnings) do
				table.insert(entries, string.format("  %s line %d: %s -> %s", string.upper(warning.severity), warning.line, warning.label, warning.suggestion))
			end

			table.insert(warnBlocks, table.concat(entries, "\n"))
		end
	end

	local out = {string.format("validated %d script(s) under %s: %d ok, %d with syntax errors, %d modernization warning(s)", checked, pathOf(root), okCount, errorCount, warningCount)}

	if #errorLines > 0 then
		table.insert(out, "\nsyntax errors:")

		for _, entry in ipairs(errorLines) do
			table.insert(out, entry)
		end
	end

	if #warnBlocks > 0 then
		table.insert(out, "\nmodernization warnings:")

		for _, block in ipairs(warnBlocks) do
			table.insert(out, block)
		end
	end

	if #scripts > maxScripts then
		table.insert(out, string.format("\n[stopped at max_scripts=%d; %d more not checked]", maxScripts, #scripts - maxScripts))
	end

	return table.concat(out, "\n")
end

local source = params.source
local header = "source"

if source == nil then
	local script = requireScript(params.path)
	source = readSource(script)
	header = pathOf(script)
end

local lines = string.split(source, "\n")
local out = {}
local problem = syntaxError(source)

if problem then
	local line, message = parseSyntaxError(problem)

	table.insert(out, header .. ": SYNTAX ERROR" .. (if line then " at line " .. line else ""))
	table.insert(out, "  " .. message)

	if line and lines[line] then
		table.insert(out, string.format("  %d | %s", line, lines[line]))
	end
else
	table.insert(out, string.format("%s: syntax ok (%d lines)", header, #lines))
end

local warnings = warningLines(source)

if #warnings > 0 then
	table.insert(out, string.format("%d modernization warning(s):", #warnings))

	for _, warning in ipairs(warnings) do
		table.insert(out, string.format("  %s line %d: %s -> %s | %s", string.upper(warning.severity), warning.line, warning.label, warning.suggestion, warning.text))
	end
end

return table.concat(out, "\n")
