-- Modtown Madness 2: where mission 7's cases can lie (missions2.lua). Not the
-- hidden packages' own places (pickupspots.lua) but 5-12 m back towards the
-- road on the way walked to each: at = the ground there, road = where that
-- way leaves the road, walk = its length in m.
--
-- Worked out by the test mission2 to=spots, each walked to with the real keys
-- by mission2 to=cases_1-18. (Left out: the western pier in sf and the lake's
-- shore in London, a railing on the way.) The order doesn't matter to anything.

return {
  sf = {
    { at = { -372.0, 69.82, -445.5 }, road = { -344.0, 69.14, -411.5 }, walk = 62, name = "Coit Tower's terrace" },
    { at = { -1591.5, 9.85, -603.0 }, road = { -1608.5, 16.76, -578.0 }, walk = 42, name = "Palace of Fine Arts, behind the columns" },
    { at = { -1243.5, 11.02, -598.0 }, road = { -1254.5, 11.03, -598.0 }, walk = 11, name = "Fort Mason's lawn" },
    { at = { -489.0, 0.00, -831.0 }, road = { -489.0, 0.00, -780.0 }, walk = 51, name = "end of the wharf's boardwalk" },
    { at = { -1181.0, 51.08, 522.0 }, road = { -1161.0, 51.23, 522.0 }, walk = 20, name = "behind City Hall" },
    { at = { -603.0, 19.97, -14.5 }, road = { -604.0, 19.98, -34.5 }, walk = 21, name = "the Pyramid's lobby" },
    { at = { -1069.0, 97.12, 100.5 }, road = { -1073.0, 99.47, 94.5 }, walk = 10, name = "Grace Cathedral's steps" },
    { at = { -502.0, 23.03, 599.5 }, road = { -539.0, 22.88, 609.5 }, walk = 47, name = "alley by the art museum" },
    { at = { -603.0, 23.42, 736.5 }, road = { -660.0, 23.55, 736.5 }, walk = 57, name = "the gardens' fountain" },
    { at = { -516.0, 23.58, 890.5 }, road = { -533.0, 24.42, 936.5 }, walk = 63, name = "the car park's ramp" },
    { at = { 27.5, 0.00, 39.0 }, road = { 27.5, 0.00, 71.0 }, walk = 32, name = "behind the Ferry Building" },
    { at = { -564.5, 24.04, 664.5 }, road = { -518.5, 23.02, 664.5 }, walk = 46, name = "glass corner over the street" },
    { at = { -58.0, -0.02, -377.0 }, road = { -58.0, -0.02, -386.0 }, walk = 9, name = "between the pier sheds" },
    { at = { -2001.5, 40.81, 182.0 }, road = { -2001.5, 41.26, 170.0 }, walk = 12, name = "gap between the houses" },
    { at = { 109.0, 2.34, 189.5 }, road = { 87.0, 3.20, 189.5 }, walk = 22, name = "the sea wall" },
    { at = { -758.0, 41.08, 337.0 }, road = { -775.0, 42.74, 326.0 }, walk = 28, name = "Union Square" },
    { at = { -176.0, 5.15, -42.0 }, road = { -156.0, 5.40, -28.0 }, walk = 34, name = "the sculpture's pool" },
  },
  london = {
    { at = { -567.5, 5.00, -644.0 }, road = { -567.5, 5.00, -655.0 }, walk = 11, name = "Marble Arch" },
    { at = { -770.0, 0.00, -141.0 }, road = { -770.0, -0.15, -159.0 }, walk = 18, name = "behind the Albert Hall" },
    { at = { -715.5, 0.01, 106.0 }, road = { -720.5, -0.15, 128.0 }, walk = 27, name = "behind the big museum" },
    { at = { 68.5, 0.07, 690.0 }, road = { 68.5, -0.15, 714.0 }, walk = 24, name = "behind the Tate" },
    { at = { 248.5, 0.00, 296.5 }, road = { 260.5, 0.00, 325.5 }, walk = 41, name = "Westminster Abbey's cloister" },
    { at = { 351.0, 0.00, 290.5 }, road = { 313.0, -0.15, 292.5 }, walk = 40, name = "Parliament's yard" },
    { at = { 268.5, 0.00, -425.5 }, road = { 278.5, 0.00, -419.5 }, walk = 16, name = "Trafalgar Square's fountain" },
    { at = { 224.5, 5.00, -469.0 }, road = { 224.5, 4.85, -460.0 }, walk = 9, name = "the National Gallery's corner" },
    { at = { -160.0, 5.00, -562.0 }, road = { -160.0, 4.85, -571.0 }, walk = 9, name = "Piccadilly's back court" },
    { at = { 987.0, 5.00, -690.0 }, road = { 987.0, 4.85, -699.0 }, walk = 9, name = "the Royal Exchange's steps" },
    { at = { -1054.0, 0.00, -375.0 }, road = { -1054.0, -0.09, -407.0 }, walk = 32, name = "Kensington Palace's yard" },
    { at = { -725.5, 2.71, -213.5 }, road = { -725.5, 0.00, -226.5 }, walk = 13, name = "the Albert Memorial" },
    { at = { -365.0, 0.00, -181.0 }, road = { -365.0, 0.00, -190.0 }, walk = 9, name = "Constitution Arch" },
    { at = { -66.0, 2.38, -64.0 }, road = { -88.0, 0.61, -64.0 }, walk = 22, name = "Queen Victoria's memorial" },
    { at = { 708.5, 5.00, -635.0 }, road = { 708.5, 4.93, -662.0 }, walk = 27, name = "behind St Paul's" },
    { at = { 699.5, 0.00, 305.5 }, road = { 725.5, 0.00, 305.5 }, walk = 26, name = "the south bank's lawn" },
    { at = { 364.0, 5.00, -504.0 }, road = { 375.0, 5.00, -504.0 }, walk = 11, name = "the long alley" },
  },
}
