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


-- Compute the sum of the elements of `arr`.
local function sum(arr)
  local result = arr[1]
  for i = 2, #arr do
    result = result + arr[i]
  end
  return result
end


-- Compute the Euclidean norm of vector v.
local function norm2(v)
  return math.sqrt(sum(map(v, function (x) return math.pow(x, 2) end)))
end


-- Add 2-tuples p1 and p2.
local function add_point(a, b)
  return { a[1] + b[1], a[2] + b[2] }
end


-- Subtract 2-tuple p2 from p1.
local function sub_point(a, b)
  return { a[1] - b[1], a[2] - b[2] }
end


-- Multiply 2-tuple a by k.
local function mul_point(a, k)
  return { a[1] * k, a[2] * k }
end


-- Scale vector v to a unit vector.
local function normalize(v)
  return mul_point(v, 1 / norm2(v))
end


-- Compute the Euclidean distance between 2-tuples p1 and p2.
local function dist(p1, p2)
  return norm2(sub_point(p1, p2))
end


-- Linear interpolation between 2-tuples a and b with interpolation parameter t.
local function lerp_point(a, b, t)
  return { lerp(a[1], b[1], t), lerp(a[2], b[2], t) }
end


-- Construct a smooth Bézier spline intersecting the given points.
-- points: array of 2-tuple coordinates
-- f (default 0.2): Roundness factor in interval (0, 1)
-- Returns: array of control point triples { p0, p1, p2 },
--   where p1 is the intersected point and p0, p2 are smoothing control points on either side.
--   Either or both of p0 and p2 may be nil.
local function bezier_spline(points, f)
  f = f or 0.2

  local segments = { { nil, points[1], nil } }
  for i = 2, (#points - 1) do
    local p0 = points[i - 1]
    local p1 = points[i]
    local p2 = points[i + 1]

    local d0 = sub_point(p0, p1)
    local d2 = sub_point(p2, p1)
    local r = (norm2(d0) + norm2(d2)) / 2

    local e0 = normalize(d0)
    local e2 = normalize(d2)
    local e3 = normalize(sub_point(e0, e2))
    local d = mul_point(e3, r * f)

    segments[#segments + 1] = { add_point(p1, d), p1, sub_point(p1, d) }
  end
  segments[#segments + 1] = { nil, points[#points], nil }
  return segments
end


-- Recursively compute a Bézier interpolation between an array of points.
-- points: array of control point coordinate 2-tuples
-- t: Interpolation parameter in the interval [0, 1]
-- Returns: The interpolation at t between (points[1], points[2]), ..., (points[#points-1], points[#points]),
-- applied recursively until only a single value remains.
local function bezier_lerp_point(points, t)
  if #points == 1 then
    return points[1]
  else
    local result = {}
    for i = 1, #points - 1 do
      result[#result+1] = lerp_point(points[i], points[i + 1], t)
    end
    return bezier_lerp_point(result, t)
  end
end


-- Evaluate the Bézier spline at position t in segment i.
-- segments: Bézier spline segments output from bezier_spline function
-- i: Index of segment to interpolate in
-- t: Interpolation parameter in the interval [0, 1], applied within segment i
local function bezier_eval(segments, i, t)
  local p1, p2, q0, q1 = segments[i][2], segments[i][3], segments[i + 1][1], segments[i + 1][2]
  return bezier_lerp_point(filter({ p1, p2, q0, q1 }, function (a) return a ~= nil end), t)
end


return {
  add_point = add_point,
  bezier_eval = bezier_eval,
  bezier_spline = bezier_spline,
  clamp = clamp,
  dist = dist,
  ease_in = ease_in,
  ease_in_out = ease_in_out,
  ease_out = ease_out,
  filter = filter,
  lerp = lerp,
  lerp_point = lerp_point,
  map = map,
  mul_point = mul_point,
  norm2 = norm2,
  normalize = normalize,
  sirp = sirp,
  sub_point = sub_point,
  sum = sum,
}
