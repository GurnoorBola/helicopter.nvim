local M = {}

local Agent = require("helicopter.agent")

M._servers = {}

---@param cmd string[]
---@return Server
function M.start_server(cmd)
	local server = Agent.Server:new(cmd)
	local id = server:start()
	---@private
	M._active = server
	---@private
	M._servers[id] = server
	return server
end

--- stops server with specified id
--- stops active server if unspecified
---@param id? number
function M.stop_server(id)
	local server = M.get_server(id)
	local server_id = server:get_id()
	server:stop()

	if not id then
		M._active = nil
	end
	if server_id then
		M._servers[server_id] = nil
	end
end

---@param id? number
---@return Server
function M.get_server(id)
	if id then
		return M._servers[id]
	end
	if not M._active then
		error("Error: Failed to get server; no server started")
	end
	return M._active
end

return M
