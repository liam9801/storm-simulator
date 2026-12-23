// Per-frame weather state published by the simulation.

global uniform float storm_time;          // seconds
global uniform vec4 storm_wind;           // xy unit direction, z speed m/s, w gustiness
global uniform vec4 storm_wind_travel;    // xy distance the gust field has moved, m
global uniform vec4 storm_wet;            // x wetness, y rain 0..1, z puddles, w hail
global uniform vec4 storm_rain_travel;    // xyz distance the rain has fallen, m
global uniform vec4 storm_rain_velocity;  // xyz m/s
global uniform vec4 storm_ambient;        // rgb ambient radiance, w darkness
global uniform vec4 storm_sun;            // rgb direct light at the ground
global uniform vec4 storm_sun_dir;        // xyz towards the light
global uniform vec4 storm_flash;          // xyz towards the flash, w energy
global uniform vec4 storm_haze;           // rgb haze colour, w extinction 1/m
global uniform vec4 storm_viewer;         // xyz camera position
