local M = {}

local Agent = require("helicopter.agent")

---@type table<string, Server>
M._servers = {}

---@param cmd string
---@return Server
function M.start_server(cmd)
	local server = Agent.Server:new(cmd)
	server:start()
	---@private
	M._active = server
	---@private
	M._servers[cmd] = server
	return server
end

--- stops server started with specified command
--- stops active server if unspecified
---@param cmd? string
function M.stop_server(cmd)
	if not cmd then
		if not M._active then
			return
		end
		local active_cmd = M._active:get_cmd()
		local server = M._servers[active_cmd]
		server:stop()
		M._active = nil
		return
	end
	local server = M._servers[cmd]
	if server then
		server:stop()
		M._servers[cmd] = nil
	end
end

---@param cmd? string
---@return Server
function M.get_server(cmd)
	if cmd then
		return M._servers[cmd]
	end
	if not M._active then
		error("Error: Failed to get server; no server started")
	end
	return M._active
end

return M
