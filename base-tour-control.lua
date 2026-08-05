local util = require("util")
local replay_timelapse = require("replay-timelapse")
local base_tour = require("base-tour")


local ease_in = function(t) return util.ease_in(t, 0.3) end
local ease_out = function(t) return util.ease_out(t, 0.3) end
local ease_in_out = function(t) return util.ease_in_out(t, 0.3) end
local z = replay_timelapse.min_zoom_planet


local tours = {
  nauvis = {
    { 0,    0,   zoom = 1,        duration_s = 6, tween = util.sirp },
    { 24,   162, tween = ease_in },
    { 22,   -207 },
    { -132, -167 },
    { -238, 50 },
    { -289, 170 },
    { -486, 463 },
    { -260, 720 },
    { -56,  497 },
    { 113,  707 },
    { 223,  590, zoom = z * 4 },
    { -17,  400 },
    { 82,   301 },
    { 253,  263 },
    { 454,  389 },
    { 712,  337 },
    { 597,  620, tween = ease_out },
    { 385,  545, zoom = z * 1.9 },
  },

  vulcanus = {
    { 0,   0,  zoom = 1,     duration_s = 4,  tween = ease_in },
    { -45, 32 },
    { -62, -42 },
    { 95, -59 },
    { -5,  296 },
    { -48, 96, speed = 20,   tween = ease_out },
    { -61, 39, zoom = z * 2, tween = ease_in_out, duration_s = 6 },
    { -18, -4, zoom = z * 2 },
  },

  fulgora = {
    { 0,   0,    zoom = 1,       tween = ease_in },
    { 169, -169 },
    { 217, -354 },
    { 202, -555, zoom = z * 1.5 },
    { 333, -669, zoom = z * 2 },
    { 335, -588, zoom = z * 2 },
    { 350, -490, zoom = z * 1.5 },
    { 339, -338, zoom = z * 1.5, tween = ease_out },
    { 552, -195, zoom = z * 1.25 },
  },

  gleba = {
    { 0,    0,   zoom = 1,       tween = ease_in },
    { -80,  -2 },
    { -128, -209 },
    { 139,  167 },
    { -108, 226, zoom = z * 2 },
    { -96,  136, },
    { -160, 74,  zoom = z * 2 },
    { -96,  -5,  zoom = z * 1.5, tween = ease_out },
    { -40,  -40, },
  },

  aquilo = {
    { 0,   0,   zoom = 1,        duration_s = 4, tween = ease_in },
    { -90, -62, speed = 20 },
    { 96,  -16, zoom = z * 1.25, speed = 20,     tween = ease_out },
    { 298, -16, },
  },

  ['platform-5'] = {
    { 0, 171, zoom = z * 2, tween = ease_in_out, speed = 10 },
    { 0, -70, zoom = z * 2 },
  },
}


local id = 'nauvis'
base_tour.tour(id, tours[id], { done_cb = function() game.print("Done!") end })
