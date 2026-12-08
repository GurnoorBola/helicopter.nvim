local M = {}

---@class Functor
---@overload fun(...: any):any

---@alias Callable function | Functor

---@class QueueNode
---@field public next QueueNode
---@field public prev QueueNode
---@field public val any
local QueueNode = {}

---@param next QueueNode|nil
---@param prev QueueNode|nil
---@param val any
---@return QueueNode
function QueueNode:new(val, next, prev)
	local new_queue_node = {
		val = val,
		next = next,
		prev = prev,
	}
	return setmetatable(new_queue_node, { __index = self })
end

---@class Queue
---@field private _head QueueNode
---@field private _tail QueueNode
---@field private _size integer
M.queue = {}

---@return Queue
function M.queue:new()
	local head_sentinel = QueueNode:new(nil, nil, nil)
	local tail_sentinel = QueueNode:new(nil, nil, nil)
	head_sentinel.next = tail_sentinel
	tail_sentinel.prev = head_sentinel

	local new_queue = {
		_head = head_sentinel,
		_tail = tail_sentinel,
		_size = 0,
	}
	return setmetatable(new_queue, { __index = self, __tostring = M.queue.tostring })
end

---@return string
function M.queue:tostring()
	local res = "["
	local iterator = self._head.next
	if not self:empty() then
		res = res .. tostring(iterator.val)
		iterator = iterator.next
	end
	while iterator ~= self._tail do
		res = res .. ", " .. tostring(iterator.val)
		iterator = iterator.next
	end
	res = res .. "]\n"
	return res
end

---@param reverse? boolean
---@return any[]
function M.queue:data(reverse)
	local data = {}

	if reverse then
		local iterator = self._tail.prev
		while iterator ~= self._head do
			table.insert(data, iterator.val)
			iterator = iterator.prev
		end
	else
		local iterator = self._head.next
		while iterator ~= self._tail do
			table.insert(data, iterator.val)
			iterator = iterator.next
		end
	end
	return data
end

---@return number
function M.queue:size()
	return self._size
end

---@return boolean
function M.queue:empty()
	return self:size() == 0
end

---@return self
function M.queue:clear()
	local head_sentinel = QueueNode:new(nil, nil, nil)
	local tail_sentinel = QueueNode:new(nil, nil, nil)
	head_sentinel.next = tail_sentinel
	tail_sentinel.prev = head_sentinel
	self._head = head_sentinel
	self._tail = tail_sentinel
	self._size = 0

	return self
end

---@param val any
function M.queue:push(val)
	local old_tail = self._tail.prev
	local to_insert = QueueNode:new(val, self._tail, old_tail)
	old_tail.next = to_insert
	self._tail.prev = to_insert

	self._size = self._size + 1
end

---@return any
function M.queue:peek()
	if not self:empty() then
		return self._head.next.val
	end
end

---@param index? integer
---@return any
function M.queue:pop(index)
	local target = index and index or 0
	if target < 0 or target >= self._size then
		error("Queue: failed to pop; invalid index")
	end

	local iterator = self._head.next

	for _ = 1, target do
		iterator = iterator.next
	end

	local previous = iterator.prev
	local next = iterator.next

	previous.next = next
	next.prev = previous

	self._size = self._size - 1

	return iterator.val
end

-- WARN: this "queue" is hardly a queue anymore... probably should change name
function M.queue:move(index, target)
	if index < 0 or index >= self._size then
		error("Queue: failed to move; invalid index")
	end
	if target < 0 or target > self._size then
		error("Queue: failed to move; invalid target")
	end
	if index == target then
		return
	end

	local to_move = self._head.next
	for _ = 1, index do
		to_move = to_move.next
	end

	local target_node = self._head.next
	for _ = 1, target do
		target_node = target_node.next
	end

	-- remove to_move
	to_move.prev.next = to_move.next
	to_move.next.prev = to_move.prev

	-- place to_move before target
	to_move.next = target_node
	to_move.prev = target_node.prev
	target_node.prev.next = to_move
	target_node.prev = to_move
end

---@return function
function M.queue:iter()
	local curr = self._head.next
	return function()
		if curr ~= self._tail then
			local value = curr.val
			curr = curr.next
			return value
		end
	end
end

---@class ActionQueue
---@field private _queue Queue
---@field private _paused boolean
---@field private _busy boolean
M.ActionQueue = {}

function M.ActionQueue:new()
	local new_action_queue = {
		_queue = M.queue:new(),
		_paused = false,
		_busy = false,
	}
	return setmetatable(new_action_queue, { __index = self })
end

--- This function completes the currently running action and kicks off the next action in the queue if it exists
---@return self
function M.ActionQueue:epilogue()
	if not self._paused and not self._queue:empty() then
		local next = self._queue:pop()
		next()
	else
		self._busy = false
	end
	return self
end

--- Action must be callable it does not matter if it is a functor or a function
---@param action Callable
---@return self
function M.ActionQueue:enqueue(action)
	local to_exec = {
		action = action,
	}
	setmetatable(to_exec, {
		__call = function()
			to_exec.action()
		end,
	})

	if not self._paused and not self._busy then
		self._busy = true
		to_exec()
	else
		self._queue:push(to_exec)
	end
	return self
end

---@return self
function M.ActionQueue:pause()
	self._paused = true
	return self
end

---@return self
function M.ActionQueue:resume()
	self._paused = false
	if not self._busy and not self._queue:empty() then
		local to_exec = self._queue:pop()
		to_exec()
	end
	return self
end

---@param index integer
---@return self
function M.ActionQueue:remove(index)
	local user_paused = self._paused
	if not user_paused then
		self:pause()
	end
	self._queue:pop(index)
	if not user_paused then
		self:resume()
	end
	return self
end

--- Move element at index to before the target index
---@param index integer
---@param target integer
---@return self
function M.ActionQueue:move(index, target)
	local user_paused = self._paused
	if not user_paused then
		self:pause()
	end
	self._queue:move(index, target)
	if not user_paused then
		self:resume()
	end
	return self
end

function M.ActionQueue:clear()
	self._queue:clear()
end

-- Only should be used if the action queue is paused
function M.ActionQueue:iter()
	local iterator = self._queue:iter()
	return function()
		local value = iterator()
		if value then
			return value.action
		end
	end
end

function M.flatten_str_arr(arr)
	local res = ""
	for _, line in ipairs(arr) do
		res = res .. line .. "\n"
	end
	return res
end

function M.print_arr(arr)
	for _, v in ipairs(arr) do
		print(v .. "\n")
	end
end

function M.get_lines(start_ln, end_ln)
	if start_ln > end_ln then
		start_ln, end_ln = end_ln, start_ln
	end

	return vim.api.nvim_buf_get_lines(0, start_ln - 1, end_ln, true)
end

---@param path string
---@return string
function M.resolve_path(path)
	local first_char = path:sub(1, 1)
	if first_char == "~" then
		local home = os.getenv("HOME")
		return home .. path:sub(2)
	elseif first_char ~= "/" then
		local cwd = os.getenv("PWD")
		return cwd .. "/" .. path
	else
		return path
	end
end

-- TODO: change this to display a floating box for input
function M.prompt_input()
	return vim.fn.input("> ")
end

return M
