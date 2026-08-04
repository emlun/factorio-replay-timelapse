-- Linear interpolation between two numbers
-- t: Interpolation parameter in the interval [0, 1]
local function lerp(a, b, t)
  return (1 - t) * a + t * b
end

-- Sinusoidal interpolation between 0 and 1
-- t: Interpolation parameter in the interval [0, 1]
local function sirp(t)
  return (math.sin((t - 0.5) * math.pi) + 1) / 2
end


-- Ease-in interpolation between 0 and 1
-- t: Interpolation parameter in the interval [0, 1]
-- f: Interpolation point where easing ends
local function ease_in(t, f)
  local alpha = 1 / (1 + math.pi/2 * (1/f - 1))

  if t <= f then
      return alpha * (1 - math.cos(t / (f / (math.pi/2))))
  else
    return (1 - alpha) / (1 - f) * (t - f) + alpha;
  end
end


-- Ease-out interpolation between 0 and 1
-- t: Interpolation parameter in the interval [0, 1]
-- f: Interpolation point from end where easing ends
local function ease_out(t, f)
  return 1 - ease_in(1 - t, f)
end


-- Ease-in-out interpolation between 0 and 1
-- t: Interpolation parameter in the interval [0, 1]
-- f: Interpolation point from start and end where easing ends
local function ease_in_out(t, f)
  if t < 0.5 then
    return ease_in(t * 2, f * 2) / 2
  else
    return ease_out((t - 0.5) * 2, f * 2) / 2 + 0.5
  end
end


-- Clamp number within a range
-- t: Number to clamp
-- t_min: Minimum value for t
-- t_max: Maximum value for t
local function clamp(t, t_min, t_max)
  return math.max(t_min, math.min(t_max, t))
end


-- Map the function `f` over the elements of `elems`.
local function map(elems, f)
  local result = {}
  for k, v in pairs(elems) do
    result[k] = f(v, k)
  end
  return result
end


-- Retain the elements of `arr` for which `pred` returns truthy.
local function filter(arr, pred)
  local result = {}
  for k, v in pairs(arr) do
    if pred(v, k) then
      table.insert(result, v)
    end
  end
  return result
end


return {
  clamp = clamp,
  ease_in = ease_in,
  ease_in_out = ease_in_out,
  ease_out = ease_out,
  filter = filter,
  lerp = lerp,
  map = map,
  sirp = sirp,
}
