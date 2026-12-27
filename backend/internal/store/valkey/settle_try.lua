-- Takes one counted try back from its counts, or clears them. The rules are
-- giveBackTry's (service/tries.go); a test compares the two.
--
-- KEYS: the counts, then the index.
-- ARGV: for each count "clear" or "back", the count before and after the try.
local n = #KEYS - 1
local index = KEYS[n + 1]

local function drop(key)
  redis.call('DEL', key)
  redis.call('ZREM', index, key)
end

for i = 1, n do
  local what, before, after = ARGV[3 * i - 2], ARGV[3 * i - 1], ARGV[3 * i]
  local count = redis.call('GET', KEYS[i])
  if count and what == 'clear' then
    drop(KEYS[i])
  elseif count and count == after then
    -- Nothing changed since: back to what it was, and to when it would have
    -- expired.
    local ttl = 0
    if before ~= '' then
      local was = tonumber(string.match(before, '^%d+:%d+:%d+:(%d+)'))
      local is = tonumber(string.match(after, '^%d+:%d+:%d+:(%d+)'))
      ttl = redis.call('PTTL', KEYS[i]) - math.floor((is - was) / 1000)
    end
    if ttl > 0 then
      redis.call('SET', KEYS[i], before, 'PX', ttl)
    else
      drop(KEYS[i])
    end
  elseif count then
    -- Others were counted in between: one less, unless the count started again.
    local failures, level, since, rest = string.match(count, '^(%d+):(%d+):(%d+):(.*)$')
    if since == string.match(after, '^%d+:%d+:(%d+)') then
      failures = math.max(0, tonumber(failures) - 1)
      redis.call('SET', KEYS[i], string.format('%.0f:%s:%s:%s', failures, level, since, rest), 'KEEPTTL')
    end
  end
end
return 1
