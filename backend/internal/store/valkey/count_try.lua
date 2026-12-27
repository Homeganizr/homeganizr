-- Counts one try under every key, or under none while one of them is paused.
-- The rules are countTry's (service/tries.go); a test compares the two.
--
-- KEYS: the counts, then the index of the counts that can make room.
-- ARGV: now, first pause, longest pause, forget after (microseconds), the
--       highest level, the most keys the index holds; then for each count its
--       threshold, its window (0: none) and 1 when it is in the index.
-- Returns {"paused", microseconds left}, or {"counted", before, after, ...}.
-- A count is "failures:level:since:last:until", with 0 for no time.
local n = #KEYS - 1
local index = KEYS[n + 1]
local now, first, longest, forget = tonumber(ARGV[1]), tonumber(ARGV[2]), tonumber(ARGV[3]), tonumber(ARGV[4])
local maxLevel, room = tonumber(ARGV[5]), tonumber(ARGV[6])

local reply = {'counted'}
for i = 1, n do
  local before = redis.call('GET', KEYS[i]) or ''
  local failures, level, since, last, paused = string.match(before, '^(%d+):(%d+):(%d+):(%d+):(%d+)$')
  failures, level, since = tonumber(failures or 0), tonumber(level or 0), tonumber(since or 0)
  last, paused = tonumber(last or 0), tonumber(paused or 0)
  if paused > now then
    return {'paused', string.format('%.0f', paused - now)}
  end
  if last == 0 or now - last >= forget then
    failures, level, since, paused = 0, 0, 0, 0
  end
  local threshold, window = tonumber(ARGV[4 + 3 * i]), tonumber(ARGV[5 + 3 * i])
  if window > 0 and level == 0 and since > 0 and now - since >= window then
    failures, since = 0, 0
  end
  if since == 0 then since = now end
  failures = failures + 1
  if level > 0 or failures >= threshold then
    paused = now + math.min(first * 2 ^ math.min(level, maxLevel), longest)
    level = math.min(level + 1, maxLevel)
  end
  reply[2 * i] = before
  reply[2 * i + 1] = string.format('%.0f:%.0f:%.0f:%.0f:%.0f', failures, level, since, now, paused)
end

local ttl = math.ceil(forget / 1000)
for i = 1, n do
  redis.call('SET', KEYS[i], reply[2 * i + 1], 'PX', ttl)
  if ARGV[6 + 3 * i] == '1' then
    redis.call('ZADD', index, ARGV[1], KEYS[i])
  end
end
-- Full, the counts touched longest ago make room.
local over = redis.call('ZCARD', index) - room
if over > 0 then
  local oldest = redis.call('ZPOPMIN', index, over)
  for i = 1, #oldest, 2 do redis.call('DEL', oldest[i]) end
end
if redis.call('PTTL', index) < ttl then redis.call('PEXPIRE', index, ttl) end
return reply
