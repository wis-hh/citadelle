-- Looks for a newer Citadelle on GitHub. Every release (beta or not) with a build attached is a candidate, and the newest
-- by version is compared with the version this build was made as (_P.vers, set by the build script from the version typed
-- at the prompt, see Pipeline/Frame.luau). Runs before the menu exists, so it uses nothing but the executor's own http.
local HttpService = game:GetService("HttpService")

local Repository = "wis-hh/Citadelle"
local BuildFiles = { ["Beta.luau"] = true, ["Release.luau"] = true }

local Updates = {}

-- "v1.2.3" or "v1.2.3-beta.4" as { 1, 2, 3, 4 }. The last number is the prerelease number, and a version with no
-- prerelease part ranks above every prerelease of the same numbers (1.2.3 is newer than 1.2.3-beta.9).
function Updates.Parse(Tag)
	local Major, Minor, Patch, Rest = string.match(tostring(Tag), "^v?(%d+)%.(%d+)%.(%d+)(.*)$")

	if not Major then
		return nil
	end

	local Prerelease = math.huge
	if Rest ~= "" then
		Prerelease = tonumber(string.match(Rest, "(%d+)%s*$")) or 0
	end

	return { tonumber(Major), tonumber(Minor), tonumber(Patch), Prerelease }
end

-- 1 when A is newer than B, -1 when older, 0 when the same
function Updates.Compare(A, B)
	for Index = 1, 4 do
		if A[Index] ~= B[Index] then
			return A[Index] > B[Index] and 1 or -1
		end
	end

	return 0
end

local function Get(Url)
	local Ok, Body = pcall(function()
		return game:HttpGet(Url)
	end)

	if Ok and type(Body) == "string" and Body ~= "" then
		return Body
	end

	local Request = if typeof(request) == "function" then request elseif typeof(http_request) == "function" then http_request else nil
	if Request then
		local Sent, Response = pcall(Request, { Url = Url, Method = "GET" })

		if Sent and type(Response) == "table" and Response.StatusCode == 200 and type(Response.Body) == "string" then
			return Response.Body
		end
	end

	return nil
end

-- Returns { Status, Current, Latest, Loadstring }.
-- Status is "Skipped" (a development build, or a build with no version), "Failed" (GitHub could not be read),
-- "UpToDate" or "Available". Latest is { Tag, Beta, Url } for the newest release found, whichever the status.
function Updates.Check()
	local Current = _P and _P.vers
	local Result = { Status = "Skipped", Current = Current }
	local Version = Updates.Parse(Current)

	-- v0.0.0 is a local build: every release would count as newer
	if not Version or _P.cfg == "Debug" or Current == "v0.0.0" then
		return Result
	end

	Result.Status = "Failed"

	local Body = Get(`https://api.github.com/repos/{Repository}/releases?per_page=30`)
	local Ok, Releases = pcall(function()
		return HttpService:JSONDecode(Body or "")
	end)

	if not Ok or type(Releases) ~= "table" then
		return Result
	end

	local Latest, LatestVersion

	for _, Release in Releases do
		local Parsed = type(Release) == "table" and not Release.draft and Updates.Parse(Release.tag_name)

		if Parsed and type(Release.assets) == "table" then
			for _, Asset in Release.assets do
				if BuildFiles[Asset.name] and (not LatestVersion or Updates.Compare(Parsed, LatestVersion) > 0) then
					Latest = { Tag = Release.tag_name, Beta = Release.prerelease == true, Url = Asset.browser_download_url }
					LatestVersion = Parsed
				end
			end
		end
	end

	if not Latest then
		return Result
	end

	Result.Latest = Latest
	Result.Loadstring = `loadstring(game:HttpGet("{Latest.Url}"))()`
	Result.Status = Updates.Compare(LatestVersion, Version) > 0 and "Available" or "UpToDate"

	return Result
end

-- The line shown once the menu is up
function Updates.Summary(Result)
	if not Result then
		return "Could not check for updates."
	elseif Result.Status == "Available" then
		return `Update available: {Result.Latest.Tag}{Result.Latest.Beta and " (beta)" or ""}, you are on {Result.Current}.`
	elseif Result.Status == "UpToDate" then
		return `{Result.Current} is the latest version.`
	elseif Result.Status == "Failed" then
		return "Could not check for updates."
	end

	return nil
end

return Updates
