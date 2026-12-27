-- Modtown Madness 2: where the hidden packages and the first-aid kits are
-- (pickups.lua). { x, y, z, "where" }: y is the ground there. Each was seen
-- in the game and walked to from a road with the real keys (test scenario
-- pickups to=way_1-20, aid_1-7).
--
-- NEVER reorder or remove a package, and only add at a list's end: the
-- career file remembers found ones by their place in the list.

return {
  sf = {
    packages = {
      { -381.0, 69.82, -447.5, "Coit Tower's terrace" },
      { -1598.5, 9.85, -607.0, "Palace of Fine Arts, behind the columns" },
      { -1232.5, 11.02, -598.0, "Fort Mason's lawn" },
      { -491.0, 0.00, -840.0, "end of the wharf's boardwalk" },
      { -1192.0, 50.98, 522.0, "behind City Hall" },
      { -603.0, 19.97, -3.5, "the Pyramid's lobby" },
      { -1065.0, 95.65, 101.5, "Grace Cathedral's steps" },
      { -491.0, 23.04, 599.5, "alley by the art museum" },
      { -592.0, 23.39, 736.5, "the gardens' fountain" },
      { -505.0, 22.64, 890.5, "the car park's ramp" },
      { 28.5, 0.00, 29.0, "behind the Ferry Building" },
      { -1070.5, 69.00, -294.0, "Lombard Street's steps" },
      { -575.5, 24.04, 664.5, "glass corner over the street" },
      { -57.0, -0.02, -373.0, "between the pier sheds" },
      { -882.0, 0.00, -780.5, "the western pier" },
      { -1796.0, 4.41, -937.5, "Fort Point's courtyard" },
      { -2001.5, 40.35, 193.0, "gap between the houses" },
      { 120.0, 0.24, 189.5, "the sea wall" },
      { -747.0, 40.40, 337.0, "Union Square" },
      { -187.0, 5.15, -42.0, "the sculpture's pool" },
    },
    firstaid = {
      { -739.4, 38.17, 0.8 },
      { -1138.0, 40.89, 1061.6 },
      { -1785.5, 26.42, -832.0 },
      { -167.3, 0.00, -633.2 },
      { -362.4, 8.00, 0.3 },
      { -172.5, 33.24, 708.6 },
      { -1237.0, 51.26, 420.0 },
    },
  },
  london = {
    packages = {
      { -571.5, 5.00, -643.0, "Marble Arch" },
      { -770.0, 0.00, -130.0, "behind the Albert Hall" },
      { -709.5, 0.01, 101.0, "behind the big museum" },
      { 68.5, 0.08, 679.0, "behind the Tate" },
      { 237.5, 0.00, 296.5, "Westminster Abbey's cloister" },
      { 362.0, 0.00, 290.5, "Parliament's yard" },
      { 174.5, 0.03, -253.0, "Admiralty Arch" },
      { 258.5, 0.00, -424.5, "Trafalgar Square's fountain" },
      { 221.5, 5.00, -476.0, "the National Gallery's corner" },
      { -160.0, 5.00, -552.0, "Piccadilly's back court" },
      { 987.0, 5.00, -681.0, "the Royal Exchange's steps" },
      { -1048.0, 0.00, -370.0, "Kensington Palace's yard" },
      { -728.5, 4.50, -205.5, "the Albert Memorial" },
      { -365.0, 0.00, -175.0, "Constitution Arch" },
      { -61.0, 2.50, -70.0, "Queen Victoria's memorial" },
      { 712.5, 5.00, -628.0, "behind St Paul's" },
      { -783.0, -1.16, -362.5, "the lake's shore" },
      { 688.5, 0.00, 305.5, "the south bank's lawn" },
      { 353.0, 5.00, -504.0, "the long alley" },
      { 1188.0, 0.00, -345.0, "inside the Tower's walls" },
    },
    firstaid = {
      { 78.6, 0.00, -47.4 },
      { 553.5, 5.00, -553.5 },
      { -775.7, 0.00, 207.0 },
      { 94.8, 0.00, 251.3 },
      { 334.9, 5.00, -449.0 },
      { 879.5, 0.00, 118.0 },
    },
  },
}
