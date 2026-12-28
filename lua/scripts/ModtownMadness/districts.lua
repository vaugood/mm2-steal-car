-- Modtown Madness 2: the parts of town chatter.lua names as you enter them
-- (the gta-street branch): { x, z, radius in m, name }, inside several the
-- one whose middle is nearest for its size. Each was looked at in the game
-- (scenario `street to=districts`): the landmark that gives it its name
-- stands there.
return {
  sf = {
    { -381, -447, 210, "Telegraph Hill" },
    { -1598, -607, 260, "Palace of Fine Arts" },
    { -491, -840, 250, "Fisherman's Wharf" },
    { -1192, 522, 230, "Civic Center" },
    { -603, -3, 200, "Financial District" },
    { -1065, 101, 200, "Nob Hill" },
    { 28, 29, 230, "The Embarcadero" },
    { -1070, -294, 180, "Russian Hill" },
    { -1796, -937, 260, "The Golden Gate" },
    { -747, 337, 170, "Union Square" },
  },
  london = {
    { -571, -643, 180, "Marble Arch" },
    { -770, -130, 200, "Kensington" },
    { 68, 679, 220, "Millbank" },
    { 310, 293, 200, "Westminster" },
    { 258, -424, 170, "Trafalgar Square" },
    { -160, -552, 170, "Piccadilly" },
    { 960, -670, 170, "The City" },
    { -61, -70, 200, "Buckingham Palace" },
    { 688, 305, 220, "South Bank" },
    { 1188, -345, 220, "Tower Hill" },
  },
}
