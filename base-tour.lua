local util = require("util")
local replay_timelapse = require("replay-timelapse")

local default_zoom = replay_timelapse.min_zoom_planet

local camera_zeta = 0.8
local camera_omega0 = 2 * math.pi / (1 * 60)


local function point_to_camera(point, zoom)
  return {
    position = { x = point[1], y = point[2] },
    zoom = zoom or point[3],
    desired_zoom = zoom or point[3],
  }
end


local function spring_update(x, v, x0, zeta, omega0)
  local a = util.sub_point(
    util.mul_point(v, -2 * zeta * omega0),
    util.mul_point(util.sub_point(x0, x), -math.pow(omega0, 2))
  )
  x = util.add_point(x, v)
  v = util.add_point(v, a)
  return x, v
end


local function tour(surface_index, points, options)
  local pan_speed_tile_per_s = options.default_speed_tile_per_s or 30
  local pan_speed_tile_per_tick = pan_speed_tile_per_s / 60
  local framerate = options.framerate or 60

  local bez_segments = util.bezier_spline(points)

  local durations = util.map(
    util.filter(points, function(p, i) return i > 1 end),
    function(p, i)
      if points[i].duration_s then
        return points[i].duration_s * framerate
      else
        local speed = pan_speed_tile_per_tick
        if points[i].speed then
          speed = points[i].speed / 60
        end
        return util.dist(p, points[i]) / speed
      end
    end
  )

  local camera_pos = points[1]
  local camera_vel = { 0, 0 }

  replay_timelapse.tour(
    surface_index,
    function(t)
      local i = 1
      while i <= #durations and t >= durations[i] do
        t = t - durations[i]
        i = i + 1
      end
      if i < #points then
        local segment_t = t / durations[i]
        if points[i].tween then
          segment_t = points[i].tween(segment_t)
        end
        local zoom = util.lerp(points[i].zoom or default_zoom, points[i + 1].zoom or default_zoom, util.sirp(segment_t))
        local target_pos = util.bezier_eval(bez_segments, i, segment_t)
        camera_pos, camera_vel = spring_update(camera_pos, camera_vel, target_pos, camera_zeta, camera_omega0)
        return point_to_camera(camera_pos, zoom)
      end
    end,
    options
  )
end

return { tour = tour }
