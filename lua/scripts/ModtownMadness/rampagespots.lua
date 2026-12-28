-- Modtown Madness 2: where the rampages start (rampage.lua). at = the middle
-- of a lane, dir = the way your car faces there; goal, time (s) and pay ($,
-- the first time) of each. id names the best score in the career file: never
-- give one to another place.

return {
  sf = {
    { id = "sf_s1", kind = "skittles", at = { -1479.2, 34.3, 587.7 }, dir = 180, goal = 8, time = 45, pay = 500 },
    { id = "sf_s2", kind = "skittles", at = { -304.9, 17.8, 551.8 }, dir = -145, goal = 8, time = 45, pay = 500 },
    { id = "sf_d1", kind = "demolition", at = { -1600.9, 36.0, 386.2 }, dir = 91, goal = 6, time = 60, pay = 750 },
    { id = "sf_d2", kind = "demolition", at = { -105.9, 11.2, 226.0 }, dir = -145, goal = 5, time = 60, pay = 750 },
  },
  london = {
    { id = "ld_s1", kind = "skittles", at = { -371.0, 0.0, -304.4 }, dir = -153, goal = 12, time = 45, pay = 500 },
    { id = "ld_s2", kind = "skittles", at = { 149.1, 0.0, 324.2 }, dir = 41, goal = 10, time = 45, pay = 500 },
    { id = "ld_d1", kind = "demolition", at = { -488.0, 5.0, -672.3 }, dir = 20, goal = 6, time = 60, pay = 750 },
    { id = "ld_d2", kind = "demolition", at = { -104.7, 0.0, -74.3 }, dir = 30, goal = 6, time = 60, pay = 750 },
  },
}
