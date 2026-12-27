-- Counts one request in every window, or in none when one of them is used up.
-- The rules are requestCounter's (service/requestcounter.go); a test compares
-- the two.
--
-- KEYS: the windows, then the index of those that can make room.
-- ARGV: now (microseconds), the most keys the index holds; then for each
--       window the most requests it takes and its length (microseconds).
-- Returns {"refused", which one, microseconds left}, or {"counted", start, ...}.
-- A window is "start:requests".
local n = #KEYS - 1
local index = KEYS[n + 1]
local now, room = tonumber(ARGV[1]), tonumber(ARGV[2])

local reply, requests, left = {'counted'}, {}, {}
for i = 1, n do
  local most, length = tonumber(ARGV[1 + 2 * i]), tonumber(ARGV[2 + 2 * i])
  local start, count = string.match(redis.call('GET', KEYS[i]) or '', '^(%d+):(%d+)$')
  start, count = tonumber(start or 0), tonumber(count or 0)
  if now >= start + length then
    start, count = now, 0
  end
  left[i] = start + length - now
  if count >= most then
    return {'refused', tostring(i), string.format('%.0f', left[i])}
  end
  requests[i] = count + 1
  reply[i + 1] = string.format('%.0f', start)
end

local longest = 0
for i = 1, n do
  local ttl = math.ceil(left[i] / 1000)
  longest = math.max(longest, ttl)
  redis.call('SET', KEYS[i], reply[i + 1] .. ':' .. requests[i], 'PX', ttl)
  redis.call('ZADD', index, ARGV[1], KEYS[i])
end
-- Full, the windows touched longest ago make room. A short window that has
-- expired keeps its place in the index until then.
local over = redis.call('ZCARD', index) - room
if over > 0 then
  local oldest = redis.call('ZPOPMIN', index, over)
  for i = 1, #oldest, 2 do redis.call('DEL', oldest[i]) end
end
if redis.call('PTTL', index) < longest then redis.call('PEXPIRE', index, longest) end
return reply
