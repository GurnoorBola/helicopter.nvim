local Servers = require("helicopter.servers")
local Session = require("helicopter.agent").Session
local Utils = require("helicopter.utils")
local Json = require("helicopter.json")
local M = {}

-- Managed Sessions are an abstraction for sessions that provide convenience features such as storing chat history
-- unloading stale session history from memory, handling presistance, etc
-- Prefer managed sessions over raw sessions for most use cases

---@class ManagedSession
---@field name string
---@field cwd string
---@field agent string
---@field session_id string
---@field loaded_history table
---@field history table
---@field action_queue ActionQueue
---@field busy boolean
---@field stale boolean
---@field session_config table[]
---@field package session Session
---@field package update_callbacks UpdateInfo[]
local ManagedSession = {}

---@package
---@param name string
---@param cwd string
---@param callback? Callback
---@return ManagedSession
function ManagedSession:new(name, cwd, callback)
	local new_session_data = {
		name = name,
		cwd = cwd,
		loaded_history = {},
		history = {},
		busy = false,
		action_queue = Utils.ActionQueue:new(),
		stale = false,
		session_config = {},
		update_callbacks = {},
	}
	local server, agent_name = Servers.get_server()
	-- TODO: this needs to change
	new_session_data.agent = agent_name
	local session = server:new_session({
		cwd = cwd,
		mcpServers = {
			-- TODO: configure mcp servers to give new sessions
		},
	}, function(json_response)
		new_session_data.session_config = json_response.configOptions
		new_session_data.session_id = json_response.sessionId
		if callback then
			callback(json_response)
		end
	end)
	new_session_data.session = session

	setmetatable(new_session_data, { __index = self })
	new_session_data.update_callbacks = new_session_data:on_update(function(json_response)
		new_session_data:handle_update(json_response)
	end)
	return new_session_data
end

---@return ManagedSession
function ManagedSession:create_stale(name, cwd, agent, session_id)
	local new_session_data = {
		name = name,
		cwd = cwd,
		agent = agent,
		session_id = session_id,
		loaded_history = {},
		history = {},
		busy = false,
		action_queue = Utils.ActionQueue:new(),
		stale = true,
		session_config = {},
		update_callbacks = {},
	}
	return setmetatable(new_session_data, { __index = self })
end

---@param callback? Callback
---@return ManagedSession
function ManagedSession:load(callback)
	if not self.stale then
		return self
	end
	self.stale = false

	local server = Servers.get_server(self.agent)
	if not server then
		server = Servers.start_server(self.agent)
	end
	local session = server:resume_session({
		cwd = self.cwd,
		mcpServers = {
			-- TODO: configure mcp servers to give new sessions
		},
		sessionId = self.session_id,
	}, function(json_response)
		self.session_config = json_response.configOptions
		if callback then
			callback(json_response)
		end
	end)
	self.session = session

	self.update_callbacks = self:on_update(function(json_response)
		self:handle_update(json_response)
	end)
	return self
end

---@package
---@param session_update JsonObject
function ManagedSession:handle_update(session_update)
	-- TODO: coalesce message chunks and other updates
	-- clean up formatting instead of insering SessionUpdate directly

	table.insert(self.history, session_update)
	-- print(self.history[#self.history].sessionUpdate)
end

---@class UpdateInfo
---@field update_type UpdateType
---@field id number

---@param update_type UpdateType
---@param callback Callback
---@return UpdateInfo
function ManagedSession:on_update_type(update_type, callback)
	if self.stale then
		self:load()
	end
	local id = self.session:on_session_update(update_type, callback)
	local update_info = { update_type = update_type, id = id }
	return update_info
end

---@param callback Callback
---@return UpdateInfo[]
function ManagedSession:on_update(callback)
	if self.stale then
		self:load()
	end
	local update_info_list = {}
	for _, update_type in pairs(Session.UpdateType) do
		local update_info = self:on_update_type(update_type, callback)
		table.insert(update_info_list, update_info)
	end
	return update_info_list
end

---@param update_info UpdateInfo
function ManagedSession:del_update_callback(update_info)
	if self.stale then
		return
	end
	return self.session:del_update_callback(update_info.update_type, update_info.id)
end

---@param update_info_list UpdateInfo[]
function ManagedSession:del_update_callbacks(update_info_list)
	for _, update_info in ipairs(update_info_list) do
		self:del_update_callback(update_info)
	end
end

---@param id string
---@param value boolean|string
---@param callback? Callback
function ManagedSession:set_config_option(id, value, callback)
	if self.stale then
		self:load()
	end
	self.session:set_config_option(id, value, function(json_response)
		self.session_config = json_response.configOptions
		if callback then
			callback(json_response)
		end
	end)
end

function ManagedSession:cancel()
	self.session:cancel()
end

-- TODO:

---@class ResourceLink
---@field name string
---@field uri string

---@class Prompt
---@field text? string
---@field resource_link? ResourceLink

---@param prompts Prompt[]
---@param callback? Callback
---@param on_send? Callable
---@return ManagedSession
function ManagedSession:prompt(prompts, callback, on_send)
	if self.stale then
		self:load()
	end
	local action = {}
	action.content_blocks = {}
	for _, prompt in ipairs(prompts) do
		local cb = {}
		if prompt.text then
			cb.type = "text"
			cb.text = prompt.text
		elseif prompt.resource_link then
			cb.type = "resource_link"
			cb.name = prompt.resource_link.name
			cb.uri = prompt.resource_link.uri
		else
			error("session_manager: cannot send prompt; unrecoginzed prompt type")
		end
		table.insert(action.content_blocks, cb)
	end
	setmetatable(action, {
		__call = function()
			if on_send then
				on_send()
			end
			self.session:prompt(action.content_blocks, function(json_response)
				if callback then
					callback(json_response)
				end
				self.action_queue:epilogue()
			end)
		end,
	})

	self.action_queue:enqueue(action)

	return self
end

---@return JsonObject[]
function ManagedSession:get_queue()
	local res = {}
	for functor in self.action_queue:iter() do
		table.insert(res, functor.content_blocks)
	end
	return res
end

---@class Project
---@field name string
---@field root_dir string
---@field session_map table<string, ManagedSession>
---@field active_session ManagedSession|nil
local Project = {}

-- TODO: load all stale sessions to the session manager from the file
-- Project name cannot be "default" or contain / or |

---@param name string
---@param root_dir string
---@return Project
function Project:new(name, root_dir)
	local new_project = {
		name = name,
		root_dir = root_dir,
		session_map = {},
		active_session = nil,
	}

	return setmetatable(new_project, { __index = self })
end

---@param name string
---@param cwd string
---@param callback? Callback
---@return ManagedSession
function Project:new_session(name, cwd, callback)
	local session_data = ManagedSession:new(name, cwd, callback)
	self.session_map[name] = session_data
	return session_data
end

---@param name string
---@param cwd string
---@param agent_cmd string
---@param session_id string
---@return ManagedSession
function Project:add_stale_session(name, cwd, agent_cmd, session_id)
	local stale_session = ManagedSession:create_stale(name, cwd, agent_cmd, session_id)
	self.session_map[name] = stale_session
	return stale_session
end

---@return ManagedSession|nil
function Project:get_active_session()
	return self.active_session
end

---@param name string
function Project:set_active_session(name)
	local managed_session = self:get_managed_session(name)
	self.active_session = managed_session
	return self.active_session
end

---@param name string
---@return boolean
function Project:managed_session_exists(name)
	if self.session_map[name] then
		return true
	end
	return false
end

---@param name string
---@return ManagedSession
function Project:get_managed_session(name)
	if not self.session_map[name] then
		error("session_manager: session " .. name .. " not found")
	end
	return self.session_map[name]
end

function Project:del_managed_session(name)
	local managed_session = self:get_managed_session(name)
	managed_session:del_update_callbacks(managed_session.update_callbacks)
	self.session_map[name] = nil
end

function Project:cleanup()
	for name, _ in pairs(self.session_map) do
		self:del_managed_session(name)
	end
	self.active_session = nil
end

---@type Project
local active_project

local HELICOPTER_BASE_DIR = "~/.helicopter"
local PROJECT_SESSION_DIR = "sessions"
local PROJECT_DATA_FILE = "project_data.json"
local SESSION_DATA_FILE = "session_data.json"
local MAPPING_FILE = "mapping.json"
local DEFAULT_PROJECT = "default"

---@return string?
local function search_mapping(dir)
	local base = vim.fs.normalize(HELICOPTER_BASE_DIR)
	local mapping = io.open(vim.fs.joinpath(base, MAPPING_FILE), "r")
	if not mapping then
		return
	end
	for line in mapping:lines() do
		local entry = Json.decode(line)
		local project_dir, project_name = entry[1], entry[2]
		if project_dir == dir then
			return project_name
		end
	end
	mapping:close()
end

---@param name string
---@return Project
function M.create_project(name)
	local base = vim.fs.normalize(HELICOPTER_BASE_DIR)
	local project_path = vim.fs.joinpath(base, name)
	if vim.fn.isdirectory(project_path) == 1 then
		error("Project: failed to create project; project with that name already exists")
	end
	local cwd = os.getenv("PWD") or io.popen("cd"):read()
	if search_mapping(cwd) then
		error("Project: failed to create project; project for that directory already exists")
	end
	-- create helicopter directory if it doesnt exist
	vim.fs.mkdir(base, { parents = true })

	vim.fs.mkdir(project_path, { parents = true })
	local project_data_file = io.open(vim.fs.joinpath(project_path, PROJECT_DATA_FILE), "w")
	if not project_data_file then
		vim.fs.rm(vim.uv.fs_realpath(project_path) or project_path, { recursive = true })
		error("Project: failed to create project; failed to write project data file")
	end
	local project_data = {
		root = cwd,
	}
	project_data_file:write(Json.encode(project_data))
	project_data_file:close()

	-- TODO: this needs to be changed to a json object so removal of project is easier

	local mapping = io.open(vim.fs.joinpath(base, MAPPING_FILE), "a")
	if not mapping then
		vim.fs.rm(vim.uv.fs_realpath(project_path) or project_path, { recursive = true })
		error("Project: failed to create project; failed to append mapping")
	end
	mapping:write(Json.encode({ cwd, name }) .. "\n")
	mapping:close()

	return Project:new(name, cwd)
end

---@param name? string
---@return Project
function M.load_project(name)
	-- TODO: fix this to update the project metadata and use the root of the project for the project object

	local project_name = name
	local base = vim.fs.normalize(HELICOPTER_BASE_DIR)
	local project_path = vim.fs.joinpath(base, project_name)
	local cwd = os.getenv("PWD") or io.popen("cd"):read()
	if not project_name then
		project_name = search_mapping(cwd) or DEFAULT_PROJECT
	end
	if active_project then
		active_project:cleanup()
	end

	active_project = Project:new(project_name, cwd)
	-- for every directoy in the project with that name
	-- add all stale sessions to the session map
	local project_session_dir = vim.fs.joinpath(project_path, project_name, PROJECT_SESSION_DIR)
	for session_name, type in vim.fs.dir(project_session_dir) do
		if type == "directory" then
			local session_data_file =
				io.open(vim.fs.joinpath(project_session_dir, session_name, SESSION_DATA_FILE), "r")
			if not session_data_file then
				error("Project: failed to load project; failed to open session metadata")
			end
			local session_data_encoded = session_data_file:read()
			if not session_data_encoded then
				session_data_file:close()
				error("Project: failed to load project; failed to read session metadata")
			end
			-- WARN: there could be a case where the fields are wrong in the metadata but that is not checked here
			local session_data = Json.decode(session_data_encoded)

			active_project.session_map[session_name] = ManagedSession:create_stale(
				session_data.name,
				session_data.cwd,
				session_data.agent,
				session_data.session_id
			)
			session_data_file:close()
		end
	end

	return active_project
end

function M.save_session(session_name)
	-- make a directory for the session based on the session name
	local managed_session = active_project:get_managed_session(session_name)
	local base = vim.fs.normalize(HELICOPTER_BASE_DIR)
	local project_sessions = vim.fs.joinpath(base, active_project.name, PROJECT_SESSION_DIR)
	local session_dir = vim.fs.joinpath(project_sessions, session_name)
	vim.fs.mkdir(session_dir, { parents = true })

	local data_filepath = vim.fs.joinpath(session_dir, SESSION_DATA_FILE)
	-- make a data file that stores all metadata
	local data = io.open(data_filepath, "w")
	if not data then
		error("Project: failed to save session; failed to create data file")
	end

	local to_save = {
		name = managed_session.name,
		agent = managed_session.agent,
		cwd = managed_session.cwd,
		session_id = managed_session.session_id,
	}

	data:write(Json.encode(to_save))

	data:close()
	-- later, save message history to history file
end

---Creates a new managed session
---@param name string
---@param cwd string
---@param callback? Callback
---@return ManagedSession
function M.new_session(name, cwd, callback)
	return active_project:new_session(name, cwd, callback)
end

---@return ManagedSession|nil
function M.get_active_session()
	return active_project:get_active_session()
end

---@param name string
function M.set_active_session(name)
	return active_project:set_active_session(name)
end

---@param name string
---@return boolean
function M.managed_session_exists(name)
	return active_project:managed_session_exists(name)
end

---@param name string
---@return ManagedSession
function M.get_managed_session(name)
	return active_project:get_managed_session(name)
end

function M.del_managed_session(name)
	return active_project:del_managed_session(name)
end

function M.cleanup()
	return active_project:cleanup()
end

local dummy_id = 0
-- TODO: handle session commands for the current server
function M.session(opts)
	local command = opts.fargs[2]
	if command == "new" then
		local name, cwd = opts.fargs[3], opts.fargs[4]
		if not name then
			name = "default_session#" .. dummy_id
			dummy_id = dummy_id + 1
		end
		if not cwd then
			cwd = os.getenv("PWD") or io.popen("cd"):read()
		end
		M.new_session(name, cwd, function()
			print("created session: " .. name)
		end)
		M.set_active_session(name)
		return
	end
	local active_session = M.get_active_session()
	if command == "list" then
		for name, session in pairs(active_project.session_map) do
			if session == active_session then
				print("* " .. name)
			elseif session.stale then
				print("~ " .. name)
			else
				print("  " .. name)
			end
		end
		return
	end
	if command == "set" then
		local name = opts.fargs[3]
		if not M.managed_session_exists(name) then
			print("invalid session name")
		else
			M.set_active_session(name)
			print("set active session: " .. name)
		end
		return
	end
	if command == "active" then
		if not active_session then
			print("no active session")
		else
			print("active session: " .. active_session.name)
		end
		return
	end
	if not active_session then
		print("no active session")
		return
	end
	if command == "save" then
		local name = opts.fargs[3]
		if name then
			M.save_session(name)
		else
			name = active_session.name
			M.save_session(name)
		end
		print("session " .. name .. " saved to project " .. active_project.name)
	end
	--- TODO: this command parsing is pretty trash but it works for now so whatever
	if command == "queue" then
		local subcommand = opts.fargs[3]
		if subcommand == "pause" then
			active_session.action_queue:pause()
		elseif subcommand == "resume" then
			active_session.action_queue:resume()
		elseif subcommand == "remove" then
			local index = tonumber(opts.fargs[4])
			if not index then
				print("invalid arguments to delete")
				return
			end
			active_session.action_queue:remove(index)
		elseif subcommand == "move" then
			local index = tonumber(opts.fargs[4])
			local target = tonumber(opts.fargs[5])
			if not index or not target then
				print("invalid arguments to move")
				return
			end
			active_session.action_queue:move(index, target)
		else
			-- Print all prompts
			print("queue: ")
			local index = 0
			for action in active_session.action_queue:iter() do
				for _, prompt in ipairs(action.content_blocks) do
					if prompt.type == "text" then
						print(tostring(index) .. ": " .. prompt.text)
						index = index + 1
					end
				end
			end
		end
		return
	end
	if command == "cancel" then
		-- stops agent turn
		active_session:cancel()
	end
end

function M.project(opts)
	local command = opts.fargs[2]
	if command == "create" then
		local name = opts.fargs[3]
		M.create_project(name)
	else
		print("Current Project: " .. active_project.name)
	end
end

return M
