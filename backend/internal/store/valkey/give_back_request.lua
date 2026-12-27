-- Takes one request back from each window it was counted in, unless that window
-- is over and another has started.
--
-- KEYS: the windows, then the index. ARGV: when each window started.
local n = #KEYS - 1
for i = 1, n do
  local start, count = string.match(redis.call('GET', KEYS[i]) or '', '^(%d+):(%d+)$')
  if start == ARGV[i] then
    if tonumber(count) <= 1 then
      redis.call('DEL', KEYS[i])
      redis.call('ZREM', KEYS[n + 1], KEYS[i])
    else
      redis.call('SET', KEYS[i], start .. ':' .. (tonumber(count) - 1), 'KEEPTTL')
    end
  end
end
return 1
