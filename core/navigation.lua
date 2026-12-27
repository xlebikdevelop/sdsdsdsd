-- core/navigation.lua
-- Per-tab Back / Forward history stack.

local navigation = {}
navigation.__index = navigation

function navigation.new(initialUrl)
    local self = setmetatable({
        stack = {},
        index = 0,
    }, navigation)
    if initialUrl then
        self:push(initialUrl)
    end
    return self
end

function navigation:push(url)
    -- Drop forward entries when navigating to a new URL
    for i = #self.stack, self.index + 1, -1 do
        table.remove(self.stack, i)
    end
    if self.stack[self.index] == url then return end
    self.stack[#self.stack + 1] = url
    self.index = #self.stack
end

function navigation:canBack()
    return self.index > 1
end

function navigation:canForward()
    return self.index < #self.stack
end

function navigation:back()
    if not self:canBack() then return nil end
    self.index = self.index - 1
    return self.stack[self.index]
end

function navigation:forward()
    if not self:canForward() then return nil end
    self.index = self.index + 1
    return self.stack[self.index]
end

function navigation:current()
    return self.stack[self.index]
end

return navigation
